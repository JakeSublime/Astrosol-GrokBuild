extends Node3D
## Blocky surface mesh around the player. No collision and no voxel fill.
## Each sample is a flat 1 m top, a vertical wall at every height step, and a
## skirt on the outer rim of the generate disk. Samples run on a private
## thread, not WorkerThreadPool. add_task on that pool runs a whole 1 m cell
## on the caller when every worker is busy. The frame only attaches meshes.
## Missing cells are sampled nearest the player first. One sample at a time,
## on the private thread. A cell past lod_max_chunks is freed.
## New cells are scheduled inside lod_generate_chunks. Inside lod_max_chunks,
## a missing cell whose surface block was already generated is sampled too.
## That check is a dictionary lookup when the player has moved a chunk.
## A cell that was never generated waits for the 12-chunk disk.
## The start gate is a square of lod_preload_chunks on a side, centered on
## the spawn chunk. It is not the generate disk.
## Every column that is built is sampled from the walkable surface up through
## sky_top_y. A solid in that span is a dust top. Air adds no triangles.
## The draw pass only shows or hides a built cell. It does not call
## is_area_meshed. The cell is inside the viewer box when its 16 m square
## overlaps the box the camera is using now. The half-extent is
## VoxelViewer.view_distance on X and Z, and that times
## view_distance_vertical_ratio on Y. Outside that box the LOD shows from the
## box test alone. Inside it, the LOD hides only when an earlier ask recorded
## that every generated surface block is meshed. That ask is one column, on a
## later frame while the sample thread is idle, and it does not run on the
## frame the viewer's 16 m chunk changes. A skipped block does not count. None
## generated stays not up. On that chunk change, a column on the trailing side
## of the box shows its LOD in the same pass even if the live mesh is still
## recorded up. Standing still, mesh up inside the box hides the LOD, and
## outside the box shows it. One column is not drawn both ways while the body
## holds still. Past lod_max_chunks the cell is freed. A neighbor is live when
## this pass hid its LOD, and that edge keeps a seam wall. Ice tops use the
## ice tint.

const CHUNK_M := 16
## Every new column is 1 m. There is no 2 m band.
const STEP_FINE := 1
## One surface sample at a time, on its own thread. Voxel meshing uses
## WorkerThreadPool, and add_task on that pool runs the sample on the gameplay
## frame when every worker is busy.
const TASK_CAP := 1
const ATTACH_BURST := 8
const FALLBACK_PRELOAD := 5
const FALLBACK_GENERATE := 12
const FALLBACK_SHADOW := 24
const FALLBACK_MAX := 32
## Sky cap margin above column depth, hills, and the tallest rim. Same 2 m the fill uses.
const SKY_MARGIN := 2
## Regolith tint from MaterialDB / the block faces in terrain_setup.gd.
const DUST := Color(0.55, 0.52, 0.48)
## Flat ice sheet. Same sRGB blue as the live ice cube. Walls stay dust.
const ICE := Color(0.70, 0.85, 0.95)
const _BLOCK_FACE_SHADER := preload("res://scripts/world/block_face.gdshader")
const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")

signal preload_ready

var _generator: Object
var _terrain: Node3D
var _spawn := Vector2.ZERO
var _mailbox := Mailbox.new()
var _material: StandardMaterial3D
var _queue: Array = []
var _plans := {}
var _built := {}
var _preload_chunks := FALLBACK_PRELOAD
var _generate_chunks := FALLBACK_GENERATE
var _shadow_chunks := FALLBACK_SHADOW
var _max_chunks := FALLBACK_MAX
var _stream_focus := Vector2.ZERO
var _have_stream := false
var _player: Node3D
var _viewer: VoxelViewer
var _view_box := AABB()
var _have_view_box := false
## Viewer XZ in terrain space, and the 16 m chunk that position falls in.
var _viewer_xz := Vector2.ZERO
var _have_viewer_chunk := false
var _viewer_cx := 0
var _viewer_cz := 0
## Chunk step this frame, in 16 m blocks. Zero when the viewer chunk held.
var _step_x := 0
var _step_z := 0
var _chunk_changed := false
## Last column the idle ask checked, so a column that is not up yet does not
## take every later frame while another column inside the box is still unknown.
var _ask_key := Vector3i.ZERO
var _have_ask_key := false
var _armed := false
var _gate_open := false
var _preload_done := false
var _preload_sent := false
var _start_total := 0
var _start_attached := 0
## Focus used while sorting the sample queue. The nearer cell comes first.
var _sort_focus := Vector2.ZERO
## Caller id taken on the gameplay thread. Inline pool work is detected against this.
var _main_thread_id := 0
## Private sample thread. The frame never waits on it while a cell is running.
var _sample_thread: Thread


class Mailbox:
	extends RefCounted
	var mtx := Mutex.new()
	var results: Array = []
	## Strong refs for jobs on the pool. A Callable does not keep a RefCounted alive.
	var tasks: Array = []
	var inflight := 0
	var abandoned := false


## One edge of skirt or seam triangles. Packed arrays stay on this object so
## appends are not lost on a copied temporary.
class _Side:
	extends RefCounted
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var indices := PackedInt32Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()

	func clear() -> void:
		verts = PackedVector3Array()
		norms = PackedVector3Array()
		indices = PackedInt32Array()
		colors = PackedColorArray()
		uvs = PackedVector2Array()

	func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, tint: Color) -> void:
		var i := verts.size()
		verts.append(a)
		verts.append(b)
		verts.append(c)
		verts.append(d)
		norms.append(normal)
		norms.append(normal)
		norms.append(normal)
		norms.append(normal)
		colors.append(tint)
		colors.append(tint)
		colors.append(tint)
		colors.append(tint)
		uvs.append(Vector2(0.0, 0.0))
		uvs.append(Vector2(0.0, 1.0))
		uvs.append(Vector2(1.0, 0.0))
		uvs.append(Vector2(1.0, 1.0))
		# Clockwise along the stored normal. That winding is the front face.
		indices.append(i)
		indices.append(i + 2)
		indices.append(i + 1)
		indices.append(i + 1)
		indices.append(i + 2)
		indices.append(i + 3)

	func pack() -> Dictionary:
		return {
			"vertices": verts,
			"normals": norms,
			"indices": indices,
			"colors": colors,
			"uvs": uvs,
		}


class SurfaceJob:
	extends RefCounted
	## Hem sits this far under the lowest column in the cell.
	const SKIRT_PAST := 1
	## Same tints as the outer script. An inner class cannot see those consts.
	const _DUST := Color(0.55, 0.52, 0.48)
	const _ICE := Color(0.70, 0.85, 0.95)
	var mailbox: Mailbox
	var generator: Object
	var x := 0
	var z := 0
	var size := 16
	var step := 1
	var center := Vector2.ZERO
	var start := false
	## Captured on the gameplay thread. Compared with the caller when the pool
	## runs this job inline, because get_main_thread_id does not match that caller.
	var main_thread_id := 0
	## The dictionary handed to _start_job. A main-thread bounce puts it back.
	var source: Dictionary = {}
	var emit_px := true
	var emit_mx := false
	var emit_pz := true
	var emit_mz := false
	var snap_px := 1
	var snap_mx := 1
	var snap_pz := 1
	var snap_mz := 1
	var conform_px := false
	var conform_mx := false
	var conform_pz := false
	var conform_mz := false
	## Outer rim of the generate disk. The curtain hangs below the height-step wall.
	var skirt_px := false
	var skirt_mx := false
	var skirt_pz := false
	var skirt_mz := false
	var _verts := PackedVector3Array()
	var _norms := PackedVector3Array()
	var _indices := PackedInt32Array()
	var _cols := PackedColorArray()
	var _uvs := PackedVector2Array()
	## Skirt curtains, one side each: +X, -X, +Z, -Z. Kept off the surface mesh
	## so a later neighbor can drop just that side.
	var _px := _Side.new()
	var _mx := _Side.new()
	var _pz := _Side.new()
	var _mz := _Side.new()
	## Live seam on an edge this cell does not own. The owned edge already has
	## its height wall in the surface mesh. This one toggles with the neighbor.
	var _sx_p := _Side.new()
	var _sx_m := _Side.new()
	var _sz_p := _Side.new()
	var _sz_m := _Side.new()
	var _cache := {}
	var _caves := {}
	var _over := {}
	## Set when both sky methods exist. A missing method leaves every overhead top off.
	var _want_overhead := false
	var _sky_top := -1
	var _failed := false

	func run() -> void:
		var item := _empty()
		# add_task runs this on the caller when the pool is busy. A 1 m cell is
		# 256 crater and cave samples and must not run inside the gameplay frame.
		# The same bounce applies when this thread is already inside a voxel fill.
		var blocked := int(OS.get_thread_caller_id()) == main_thread_id
		if not blocked and generator != null and generator.has_method(&"sample_blocks_this_thread"):
			blocked = bool(generator.call(&"sample_blocks_this_thread"))
		if blocked:
			item["retry"] = true
			item["job"] = source
		elif mailbox != null and not mailbox.abandoned:
			item = _build()
		if mailbox == null:
			return
		# Keep this job alive through the return. The pool does not hold that ref.
		var hold := self
		mailbox.mtx.lock()
		if not mailbox.abandoned:
			mailbox.results.append(item)
		mailbox.inflight -= 1
		mailbox.tasks.erase(hold)
		mailbox.mtx.unlock()

	func _empty() -> Dictionary:
		return {
			"x": x,
			"z": z,
			"size": size,
			"step": step,
			"center": center,
			"start": start,
			"y_min": 0,
			"y_max": -1,
			"vertices": PackedVector3Array(),
			"normals": PackedVector3Array(),
			"indices": PackedInt32Array(),
		}

	func _build() -> Dictionary:
		var quads := int(size / maxi(step, 1))
		if quads < 1:
			return _empty()
		_verts = PackedVector3Array()
		_norms = PackedVector3Array()
		_indices = PackedInt32Array()
		_cols = PackedColorArray()
		_uvs = PackedVector2Array()
		_px.clear()
		_mx.clear()
		_pz.clear()
		_mz.clear()
		_sx_p.clear()
		_sx_m.clear()
		_sz_p.clear()
		_sz_m.clear()
		_cache = {}
		_caves = {}
		_over = {}
		_failed = false
		_prepare_overhead()
		var heights := PackedInt32Array()
		var ices := PackedByteArray()
		var overs := PackedInt32Array()
		heights.resize(quads * quads)
		ices.resize(quads * quads)
		overs.resize(quads * quads)
		var y_min := 1000000000
		var y_max := -1000000000
		for iz in quads:
			if _failed or mailbox.abandoned or _shutting_down():
				return _empty()
			var wz := z + iz * step
			for ix in quads:
				var wx := x + ix * step
				var use := _use_step(ix, iz, quads)
				var shown_col := _column(wx, wz, use)
				var shown := shown_col.x
				var true_h := _height(wx, wz, step)
				if _failed:
					return _empty()
				# Face Y of a solid above this column, or -1 when that span is air.
				var over := _overhead_top(wx, wz, use)
				if _failed:
					return _empty()
				if over <= shown:
					over = -1
				var slot := iz * quads + ix
				heights[slot] = shown
				ices[slot] = shown_col.y
				overs[slot] = over
				if shown < y_min:
					y_min = shown
				if shown > y_max:
					y_max = shown
				if true_h < y_min:
					y_min = true_h
				if true_h > y_max:
					y_max = true_h
				if over > y_max:
					y_max = over
		if _failed or y_max < y_min:
			return _empty()
		for iz in quads:
			var row := iz * quads
			var z0 := float(iz * step)
			var z1 := z0 + float(step)
			for ix in quads:
				var h := int(heights[row + ix])
				var x0 := float(ix * step)
				var x1 := x0 + float(step)
				var tint := _ICE if int(ices[row + ix]) != 0 else _DUST
				_top(x0, z0, x1, z1, h, tint)
				var over_y := int(overs[row + ix])
				if over_y >= 0:
					_top(x0, z0, x1, z1, over_y, _DUST)
				if ix + 1 < quads:
					_wall_x(x1, z0, z1, h, int(heights[row + ix + 1]), true)
				elif emit_px:
					_border_x(true, h, iz)
				else:
					_seam_x(true, h, iz)
				if iz + 1 < quads:
					_wall_z(z1, x0, x1, h, int(heights[row + quads + ix]), true)
				elif emit_pz:
					_border_z(true, h, ix)
				else:
					_seam_z(true, h, ix)
				if ix == 0 and emit_mx:
					_border_x(false, h, iz)
				elif ix == 0:
					_seam_x(false, h, iz)
				if iz == 0 and emit_mz:
					_border_z(false, h, ix)
				elif iz == 0:
					_seam_z(false, h, ix)
				# Rim curtain sits under the height-step wall, from that seam
				# down past the lowest column in this cell.
				if skirt_px and ix + 1 == quads:
					_skirt_x(true, h, iz, y_min)
				if skirt_mx and ix == 0:
					_skirt_x(false, h, iz, y_min)
				if skirt_pz and iz + 1 == quads:
					_skirt_z(true, h, ix, y_min)
				if skirt_mz and iz == 0:
					_skirt_z(false, h, ix, y_min)
		if _failed:
			return _empty()
		return {
			"x": x,
			"z": z,
			"size": size,
			"step": step,
			"center": center,
			"start": start,
			"y_min": y_min,
			"y_max": y_max,
			"vertices": _verts,
			"normals": _norms,
			"indices": _indices,
			"colors": _cols,
			"uvs": _uvs,
			"skirt_px": _px.pack(),
			"skirt_mx": _mx.pack(),
			"skirt_pz": _pz.pack(),
			"skirt_mz": _mz.pack(),
			"seam_px": _sx_p.pack(),
			"seam_mx": _sx_m.pack(),
			"seam_pz": _sz_p.pack(),
			"seam_mz": _sz_m.pack(),
		}

	## Edge columns that must meet an already built neighbor use that neighbor's
	## snap. Interior columns use this cell's own step.
	func _use_step(ix: int, iz: int, quads: int) -> int:
		var use := step
		if ix == 0 and conform_mx and snap_mx > use:
			use = snap_mx
		if ix == quads - 1 and conform_px and snap_px > use:
			use = snap_px
		if iz == 0 and conform_mz and snap_mz > use:
			use = snap_mz
		if iz == quads - 1 and conform_pz and snap_pz > use:
			use = snap_pz
		return use

	func _height(wx: int, wz: int, column_step: int) -> int:
		return _column(wx, wz, column_step).x

	func _column(wx: int, wz: int, column_step: int) -> Vector2i:
		if _failed:
			return Vector2i.ZERO
		var span := maxi(column_step, 1)
		var sx := _snap(wx, span)
		var sz := _snap(wz, span)
		var key := Vector2i(sx, sz)
		if _cache.has(key):
			return _cache[key] as Vector2i
		if mailbox.abandoned or _shutting_down():
			_failed = true
			return Vector2i.ZERO
		var col := _sample(sx, sz)
		_cache[key] = col
		return col

	## x is the surface height. y is 1 when the column top is ice.
	## An int return is the old height-only sample, so the ice flag stays 0.
	func _sample(wx: int, wz: int) -> Vector2i:
		if generator == null or not generator.has_method(&"sample_surface_column"):
			return Vector2i.ZERO
		var value: Variant = generator.call(&"sample_surface_column", wx, wz, _caves)
		if value is Vector2i:
			var landed := value as Vector2i
			return Vector2i(landed.x, 1 if landed.y != 0 else 0)
		if value is int:
			return Vector2i(value as int, 0)
		if value is float:
			return Vector2i(int(value), 0)
		return Vector2i.ZERO

	## Both sky methods have to be on the generator. Otherwise this cell stays a ground sheet.
	func _prepare_overhead() -> void:
		_want_overhead = false
		_sky_top = -1
		if generator == null:
			return
		if not generator.has_method(&"sample_overhead_solid") or not generator.has_method(&"sky_top_y"):
			return
		var cap: Variant = generator.call(&"sky_top_y")
		if cap is int or cap is float:
			_sky_top = int(cap)
		_want_overhead = true

	## Top face of one solid above the walkable surface. -1 when that span is air
	## or the method is missing. The returned Y is the solid voxel. The face sits
	## on top of it. Air adds nothing.
	func _overhead_top(wx: int, wz: int, column_step: int) -> int:
		if not _want_overhead or _failed:
			return -1
		var span := maxi(column_step, 1)
		var sx := _snap(wx, span)
		var sz := _snap(wz, span)
		var key := Vector2i(sx, sz)
		if _over.has(key):
			return int(_over[key])
		if mailbox.abandoned or _shutting_down():
			_failed = true
			return -1
		var face := -1
		var value: Variant = generator.call(&"sample_overhead_solid", sx, sz, _caves)
		var solid := -1
		if value is int:
			solid = value
		elif value is float:
			solid = int(value)
		if solid >= 0 and (_sky_top < 0 or solid <= _sky_top):
			face = solid + 1
		_over[key] = face
		return face

	func _shutting_down() -> bool:
		if generator == null:
			return false
		return bool(generator.get(&"shutting_down"))

	func _snap(v: int, span: int) -> int:
		return int(floor(float(v) / float(span))) * span

	func _top(x0: float, z0: float, x1: float, z1: float, h: int, tint: Color) -> void:
		var y := float(h)
		# Stored normal is +Y. Index order in _quad is clockwise looking along it.
		_quad(
			Vector3(x0, y, z0),
			Vector3(x0, y, z1),
			Vector3(x1, y, z0),
			Vector3(x1, y, z1),
			Vector3.UP,
			tint
		)

	func _border_x(neighbor_positive: bool, h_own: int, iz: int) -> void:
		var nstep := snap_px if neighbor_positive else snap_mx
		nstep = maxi(nstep, 1)
		var z0 := float(iz * step)
		var edge := float(size) if neighbor_positive else 0.0
		var world_z := z + iz * step
		var world_x := (x + size) if neighbor_positive else (x - 1)
		if nstep >= step:
			_wall_x(edge, z0, z0 + float(step), h_own, _height(world_x, world_z, nstep), neighbor_positive)
			return
		var subs := int(step / nstep)
		for s in subs:
			var zs := z0 + float(s * nstep)
			var hn := _height(world_x, world_z + s * nstep, nstep)
			_wall_x(edge, zs, zs + float(nstep), h_own, hn, neighbor_positive)

	func _border_z(neighbor_positive: bool, h_own: int, ix: int) -> void:
		var nstep := snap_pz if neighbor_positive else snap_mz
		nstep = maxi(nstep, 1)
		var x0 := float(ix * step)
		var edge := float(size) if neighbor_positive else 0.0
		var world_x := x + ix * step
		var world_z := (z + size) if neighbor_positive else (z - 1)
		if nstep >= step:
			_wall_z(edge, x0, x0 + float(step), h_own, _height(world_x, world_z, nstep), neighbor_positive)
			return
		var subs := int(step / nstep)
		for s in subs:
			var xs := x0 + float(s * nstep)
			var hn := _height(world_x + s * nstep, world_z, nstep)
			_wall_z(edge, xs, xs + float(nstep), h_own, hn, neighbor_positive)

	## Below the height-step wall. The hem is one meter under this cell's lowest column.
	func _skirt_x(neighbor_positive: bool, h_own: int, iz: int, y_floor: int) -> void:
		var nstep := snap_px if neighbor_positive else snap_mx
		nstep = maxi(nstep, 1)
		var z0 := float(iz * step)
		var edge := float(size) if neighbor_positive else 0.0
		var world_z := z + iz * step
		var world_x := (x + size) if neighbor_positive else (x - 1)
		var side := 0 if neighbor_positive else 1
		if nstep >= step:
			_curtain_x(side, edge, z0, z0 + float(step), h_own, _height(world_x, world_z, nstep), y_floor, neighbor_positive)
			return
		var subs := int(step / nstep)
		for s in subs:
			var zs := z0 + float(s * nstep)
			var hn := _height(world_x, world_z + s * nstep, nstep)
			_curtain_x(side, edge, zs, zs + float(nstep), h_own, hn, y_floor, neighbor_positive)

	func _skirt_z(neighbor_positive: bool, h_own: int, ix: int, y_floor: int) -> void:
		var nstep := snap_pz if neighbor_positive else snap_mz
		nstep = maxi(nstep, 1)
		var x0 := float(ix * step)
		var edge := float(size) if neighbor_positive else 0.0
		var world_x := x + ix * step
		var world_z := (z + size) if neighbor_positive else (z - 1)
		var side := 2 if neighbor_positive else 3
		if nstep >= step:
			_curtain_z(side, edge, x0, x0 + float(step), h_own, _height(world_x, world_z, nstep), y_floor, neighbor_positive)
			return
		var subs := int(step / nstep)
		for s in subs:
			var xs := x0 + float(s * nstep)
			var hn := _height(world_x + s * nstep, world_z, nstep)
			_curtain_z(side, edge, xs, xs + float(nstep), h_own, hn, y_floor, neighbor_positive)

	func _curtain_x(side: int, edge: float, z0: float, z1: float, h_own: int, h_n: int, y_floor: int, neighbor_positive: bool) -> void:
		var seam := mini(h_own, h_n)
		var bottom := y_floor - SKIRT_PAST
		if seam <= bottom:
			return
		var y0 := float(bottom)
		var y1 := float(seam)
		if neighbor_positive:
			_skirt_quad(side, Vector3(edge, y0, z0), Vector3(edge, y1, z0), Vector3(edge, y0, z1), Vector3(edge, y1, z1), Vector3.RIGHT)
		else:
			_skirt_quad(side, Vector3(edge, y0, z0), Vector3(edge, y0, z1), Vector3(edge, y1, z0), Vector3(edge, y1, z1), Vector3.LEFT)

	func _curtain_z(side: int, edge: float, x0: float, x1: float, h_own: int, h_n: int, y_floor: int, neighbor_positive: bool) -> void:
		var seam := mini(h_own, h_n)
		var bottom := y_floor - SKIRT_PAST
		if seam <= bottom:
			return
		var y0 := float(bottom)
		var y1 := float(seam)
		if neighbor_positive:
			_skirt_quad(side, Vector3(x0, y0, edge), Vector3(x1, y0, edge), Vector3(x0, y1, edge), Vector3(x1, y1, edge), Vector3(0, 0, 1))
		else:
			_skirt_quad(side, Vector3(x0, y0, edge), Vector3(x0, y1, edge), Vector3(x1, y0, edge), Vector3(x1, y1, edge), Vector3(0, 0, -1))

	## side: 0 +X, 1 -X, 2 +Z, 3 -Z.
	func _skirt_quad(side: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
		_side(side).add_quad(a, b, c, d, normal, _DUST)

	func _side(side: int) -> _Side:
		match side:
			0:
				return _px
			1:
				return _mx
			2:
				return _pz
			_:
				return _mz

	## Neighbor column just across this edge. The wall spans both heights, so a
	## live surface above or below the LOD top still meets it.
	func _seam_x(neighbor_positive: bool, h_own: int, iz: int) -> void:
		var z0 := float(iz * step)
		var edge := float(size) if neighbor_positive else 0.0
		var world_z := z + iz * step
		var world_x := (x + size) if neighbor_positive else (x - 1)
		var hn := _height(world_x, world_z, step)
		var buf := _sx_p if neighbor_positive else _sx_m
		_seam_span(buf, true, edge, z0, z0 + float(step), h_own, hn, neighbor_positive)

	func _seam_z(neighbor_positive: bool, h_own: int, ix: int) -> void:
		var x0 := float(ix * step)
		var edge := float(size) if neighbor_positive else 0.0
		var world_x := x + ix * step
		var world_z := (z + size) if neighbor_positive else (z - 1)
		var hn := _height(world_x, world_z, step)
		var buf := _sz_p if neighbor_positive else _sz_m
		_seam_span(buf, false, edge, x0, x0 + float(step), h_own, hn, neighbor_positive)

	func _seam_span(buf: _Side, along_x: bool, edge: float, a0: float, a1: float, h_own: int, h_n: int, neighbor_positive: bool) -> void:
		if h_own == h_n:
			return
		var y0 := float(mini(h_own, h_n))
		var y1 := float(maxi(h_own, h_n))
		var face_positive := (h_own > h_n) if neighbor_positive else (h_own < h_n)
		if along_x:
			if face_positive:
				buf.add_quad(Vector3(edge, y0, a0), Vector3(edge, y1, a0), Vector3(edge, y0, a1), Vector3(edge, y1, a1), Vector3.RIGHT, _DUST)
			else:
				buf.add_quad(Vector3(edge, y0, a0), Vector3(edge, y0, a1), Vector3(edge, y1, a0), Vector3(edge, y1, a1), Vector3.LEFT, _DUST)
		elif face_positive:
			buf.add_quad(Vector3(a0, y0, edge), Vector3(a1, y0, edge), Vector3(a0, y1, edge), Vector3(a1, y1, edge), Vector3(0, 0, 1), _DUST)
		else:
			buf.add_quad(Vector3(a0, y0, edge), Vector3(a0, y1, edge), Vector3(a1, y0, edge), Vector3(a1, y1, edge), Vector3(0, 0, -1), _DUST)

	func _wall_x(edge: float, z0: float, z1: float, h_own: int, h_n: int, neighbor_positive: bool) -> void:
		if h_own == h_n:
			return
		var y0 := float(mini(h_own, h_n))
		var y1 := float(maxi(h_own, h_n))
		var face_positive := (h_own > h_n) if neighbor_positive else (h_own < h_n)
		if face_positive:
			_quad(
				Vector3(edge, y0, z0),
				Vector3(edge, y1, z0),
				Vector3(edge, y0, z1),
				Vector3(edge, y1, z1),
				Vector3.RIGHT
			)
		else:
			_quad(
				Vector3(edge, y0, z0),
				Vector3(edge, y0, z1),
				Vector3(edge, y1, z0),
				Vector3(edge, y1, z1),
				Vector3.LEFT
			)

	func _wall_z(edge: float, x0: float, x1: float, h_own: int, h_n: int, neighbor_positive: bool) -> void:
		if h_own == h_n:
			return
		var y0 := float(mini(h_own, h_n))
		var y1 := float(maxi(h_own, h_n))
		var face_positive := (h_own > h_n) if neighbor_positive else (h_own < h_n)
		if face_positive:
			_quad(
				Vector3(x0, y0, edge),
				Vector3(x1, y0, edge),
				Vector3(x0, y1, edge),
				Vector3(x1, y1, edge),
				Vector3(0, 0, 1)
			)
		else:
			_quad(
				Vector3(x0, y0, edge),
				Vector3(x0, y1, edge),
				Vector3(x1, y0, edge),
				Vector3(x1, y1, edge),
				Vector3(0, 0, -1)
			)

	func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, tint: Color = Color(0.55, 0.52, 0.48)) -> void:
		var i := _verts.size()
		_verts.append(a)
		_verts.append(b)
		_verts.append(c)
		_verts.append(d)
		_norms.append(normal)
		_norms.append(normal)
		_norms.append(normal)
		_norms.append(normal)
		_cols.append(tint)
		_cols.append(tint)
		_cols.append(tint)
		_cols.append(tint)
		_uvs.append(Vector2(0.0, 0.0))
		_uvs.append(Vector2(0.0, 1.0))
		_uvs.append(Vector2(1.0, 0.0))
		_uvs.append(Vector2(1.0, 1.0))
		# Clockwise along the stored normal. That winding is the front face.
		_indices.append(i)
		_indices.append(i + 2)
		_indices.append(i + 1)
		_indices.append(i + 1)
		_indices.append(i + 2)
		_indices.append(i + 3)


func configure(generator: Object, spawn_xz: Vector2, terrain: Node3D = null) -> void:
	_generator = generator
	_spawn = spawn_xz
	_terrain = terrain


func is_preload_ready() -> bool:
	return _preload_done


## True while a surface sample is on the private thread.
## The one-column ask does not call is_area_meshed then. That call waits on the sample.
func is_sampling() -> bool:
	_mailbox.mtx.lock()
	var busy := _mailbox.inflight > 0
	_mailbox.mtx.unlock()
	return busy


## x is how many start-square cells are attached. y is how many that square contains.
func start_disk_counts() -> Vector2i:
	return Vector2i(_start_attached, _start_total)


func set_gate_open() -> void:
	_gate_open = true


func _ready() -> void:
	_main_thread_id = int(OS.get_thread_caller_id())
	process_mode = Node.PROCESS_MODE_ALWAYS
	_read_limits()
	_make_material()
	if _generator == null:
		_armed = true
		return
	# Queue only. Sampling here would run on this call if the thread started inline.
	# The gate is the start square. The walking disk is scheduled after it opens.
	_schedule_start_square(_spawn)
	_armed = true


func _exit_tree() -> void:
	_mailbox.abandoned = true
	if _sample_thread != null and _sample_thread.is_started():
		_sample_thread.wait_to_finish()
		_sample_thread = null


func _process(_delta: float) -> void:
	var focus := _focus_xz()
	# Reap first so a finished sample counts as idle. Attach, then show or hide
	# LOD. The ask is one column after that, and only when this frame did not
	# change the viewer chunk. is_area_meshed does not run while the sample
	# thread is in flight, and the show/hide pass does not call it.
	_reap_sample()
	_attach_finished()
	_refresh_draw(focus)
	_ask_one_column()
	_complete_preload()
	if _gate_open:
		_stream(focus)
	_dispatch_sample()


func _read_limits() -> void:
	# lod_preload_chunks is the side of the start square. The walking disk uses generate.
	_preload_chunks = _limit("lod_preload_chunks", FALLBACK_PRELOAD)
	_generate_chunks = _limit("lod_generate_chunks", FALLBACK_GENERATE)
	_shadow_chunks = _limit("lod_shadow_chunks", FALLBACK_SHADOW)
	_max_chunks = _limit("lod_max_chunks", FALLBACK_MAX)


func _limit(key: String, fallback: int) -> int:
	var tree := get_tree()
	if tree == null:
		return fallback
	var balance := tree.root.get_node_or_null(^"Balance")
	if balance == null or not (key in balance):
		return fallback
	return maxi(int(balance.get(key)), 0)


func _radius_m(chunks: int) -> float:
	return float(mini(chunks, _max_chunks) * CHUNK_M)


## Generate disk. Never wider than the fallback max, and never wider than lod_max_chunks.
func _generate_radius_m() -> float:
	var chunks := _generate_chunks
	if chunks > FALLBACK_MAX:
		chunks = FALLBACK_MAX
	return _radius_m(chunks)


func _make_material() -> void:
	var mat := StandardMaterial3D.new()
	# White albedo. Tops and walls carry DUST or ICE in the vertex color.
	mat.albedo_color = Color(1, 1, 1)
	mat.vertex_color_use_as_albedo = true
	# Same sRGB read as the cube face. Dust and ice are stored in that space.
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.96
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	# The stored normal is the front face. The back is not drawn.
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	# Base albedo stays white. The regolith face is only the next-pass parameter,
	# the same way the cubes pass it to block_face.gdshader. A texture on this
	# material would multiply the vertex tint and darken the far ground.
	# Loaded here, not preloaded: terrain_setup already preloads this script.
	# MaterialDB.ID_REGOLITH is 1.
	var setup = load("res://scripts/world/terrain_setup.gd")
	var face: Texture2D = setup.face_texture(MaterialDB.ID_REGOLITH)
	var grazing := ShaderMaterial.new()
	grazing.shader = _BLOCK_FACE_SHADER
	grazing.set_shader_parameter(&"albedo_texture", face)
	mat.next_pass = grazing
	_material = mat


## Chunk columns from the player's chunk minus half the side through plus the rest.
## lod_preload_chunks is that side, not a radius. 5 is player-2 through player+2.
func _schedule_start_square(focus: Vector2) -> void:
	var side := _preload_chunks
	if side <= 0 or _generator == null:
		return
	var half_lo := side >> 1
	var half_hi := side - 1 - half_lo
	var ox := _snap(int(floor(focus.x)), CHUNK_M)
	var oz := _snap(int(floor(focus.y)), CHUNK_M)
	var reach := float((maxi(half_lo, half_hi) + 1) * CHUNK_M)
	var radius := maxf(_generate_radius_m(), reach)
	var cap := _radius_m(_max_chunks)
	if cap > 0.0 and radius > cap:
		radius = cap
	for ix in range(-half_lo, half_hi + 1):
		var x := ox + ix * CHUNK_M
		for iz in range(-half_lo, half_hi + 1):
			_enqueue_cell(x, oz + iz * CHUNK_M, focus, radius, true)


func _schedule(focus: Vector2, radius: float, start_disk: bool) -> void:
	if radius <= 0.0 or _generator == null:
		return
	var cap := _radius_m(_max_chunks)
	if cap <= 0.0:
		return
	if radius > cap:
		radius = cap
	var reach := int(ceil(radius))
	var min_x := _snap(int(floor(focus.x)) - reach, CHUNK_M)
	var max_x := _snap(int(floor(focus.x)) + reach, CHUNK_M)
	var min_z := _snap(int(floor(focus.y)) - reach, CHUNK_M)
	var max_z := _snap(int(floor(focus.y)) + reach, CHUNK_M)
	var x := min_x
	while x <= max_x:
		var z := min_z
		while z <= max_z:
			_enqueue_cell(x, z, focus, radius, start_disk)
			z += CHUNK_M
		x += CHUNK_M


func _enqueue_cell(x: int, z: int, focus: Vector2, radius: float, start_disk: bool) -> void:
	var slot := Vector2i(x, z)
	# Queued or already built. A finished cell is not sampled again.
	if _plans.has(slot) or _built.has(Vector3i(x, z, CHUNK_M)):
		return
	var center := Vector2(float(x) + float(CHUNK_M) * 0.5, float(z) + float(CHUNK_M) * 0.5)
	# The cell center has to sit inside the generate disk. A center past
	# lod_max_chunks is not built either. Do not pull in a cell that only overlaps.
	if not _center_in_disk(center, focus, radius):
		return
	if not _center_in_disk(center, focus, _radius_m(_max_chunks)):
		return
	var build := _step_at(x, z, focus)
	var left: Variant = _plans.get(Vector2i(x - CHUNK_M, z))
	var right: Variant = _plans.get(Vector2i(x + CHUNK_M, z))
	var down: Variant = _plans.get(Vector2i(x, z - CHUNK_M))
	var up: Variant = _plans.get(Vector2i(x, z + CHUNK_M))
	var has_left := left is Dictionary
	var has_right := right is Dictionary
	var has_down := down is Dictionary
	var has_up := up is Dictionary
	var left_plan: Dictionary = left if has_left else {}
	var right_plan: Dictionary = right if has_right else {}
	var down_plan: Dictionary = down if has_down else {}
	var up_plan: Dictionary = up if has_up else {}
	var step_mx := int(left_plan["step"]) if has_left else _step_at(x - CHUNK_M, z, focus)
	var step_px := int(right_plan["step"]) if has_right else _step_at(x + CHUNK_M, z, focus)
	var step_mz := int(down_plan["step"]) if has_down else _step_at(x, z - CHUNK_M, focus)
	var step_pz := int(up_plan["step"]) if has_up else _step_at(x, z + CHUNK_M, focus)
	if has_left and bool(left_plan["emit_px"]) and int(left_plan["snap_px"]) < build:
		build = int(left_plan["snap_px"])
	if has_right and bool(right_plan["emit_mx"]) and int(right_plan["snap_mx"]) < build:
		build = int(right_plan["snap_mx"])
	if has_down and bool(down_plan["emit_pz"]) and int(down_plan["snap_pz"]) < build:
		build = int(down_plan["snap_pz"])
	if has_up and bool(up_plan["emit_mz"]) and int(up_plan["snap_mz"]) < build:
		build = int(up_plan["snap_mz"])
	while build > 1 and CHUNK_M % build != 0:
		build >>= 1
	build = maxi(build, 1)
	# The finer cell owns a shared edge. Equal steps: the lesser X/Z cell owns it
	# by emitting +X/+Z. A cell already in the plan wins, so a later cell conforms.
	var emit_px := true
	var snap_px := step_px
	if has_right and bool(right_plan["emit_mx"]):
		emit_px = false
		snap_px = int(right_plan["snap_mx"])
	elif has_right:
		emit_px = true
		snap_px = int(right_plan["step"])
	elif step_px < build:
		emit_px = false
		snap_px = step_px
	var emit_mx := false
	var snap_mx := step_mx
	if has_left and bool(left_plan["emit_px"]):
		emit_mx = false
		snap_mx = int(left_plan["snap_px"])
	elif has_left:
		emit_mx = true
		snap_mx = int(left_plan["step"])
	elif step_mx > build:
		emit_mx = true
		snap_mx = step_mx
	var emit_pz := true
	var snap_pz := step_pz
	if has_up and bool(up_plan["emit_mz"]):
		emit_pz = false
		snap_pz = int(up_plan["snap_mz"])
	elif has_up:
		emit_pz = true
		snap_pz = int(up_plan["step"])
	elif step_pz < build:
		emit_pz = false
		snap_pz = step_pz
	var emit_mz := false
	var snap_mz := step_mz
	if has_down and bool(down_plan["emit_pz"]):
		emit_mz = false
		snap_mz = int(down_plan["snap_pz"])
	elif has_down:
		emit_mz = true
		snap_mz = int(down_plan["step"])
	elif step_mz > build:
		emit_mz = true
		snap_mz = step_mz
	# A neighbor outside this disk is never queued. This cell owns that edge,
	# including the -X/-Z sides the lesser cell would have owned.
	var skirt_px := _needs_skirt(x + CHUNK_M, z, focus, radius)
	var skirt_mx := _needs_skirt(x - CHUNK_M, z, focus, radius)
	var skirt_pz := _needs_skirt(x, z + CHUNK_M, focus, radius)
	var skirt_mz := _needs_skirt(x, z - CHUNK_M, focus, radius)
	if skirt_px:
		emit_px = true
	if skirt_mx:
		emit_mx = true
	if skirt_pz:
		emit_pz = true
	if skirt_mz:
		emit_mz = true
	var conform_mx := (not emit_mx) and has_left and snap_mx > build
	var conform_px := (not emit_px) and has_right and snap_px > build
	var conform_mz := (not emit_mz) and has_down and snap_mz > build
	var conform_pz := (not emit_pz) and has_up and snap_pz > build
	var plan := {
		"step": build,
		"emit_px": emit_px,
		"emit_mx": emit_mx,
		"emit_pz": emit_pz,
		"emit_mz": emit_mz,
		"snap_px": snap_px,
		"snap_mx": snap_mx,
		"snap_pz": snap_pz,
		"snap_mz": snap_mz,
	}
	_plans[slot] = plan
	if start_disk:
		_start_total += 1
	_queue.append({
		"x": x,
		"z": z,
		"size": CHUNK_M,
		"step": build,
		"center": center,
		"start": start_disk,
		"emit_px": emit_px,
		"emit_mx": emit_mx,
		"emit_pz": emit_pz,
		"emit_mz": emit_mz,
		"snap_px": snap_px,
		"snap_mx": snap_mx,
		"snap_pz": snap_pz,
		"snap_mz": snap_mz,
		"conform_px": conform_px,
		"conform_mx": conform_mx,
		"conform_pz": conform_pz,
		"conform_mz": conform_mz,
		"skirt_px": skirt_px,
		"skirt_mx": skirt_mx,
		"skirt_pz": skirt_pz,
		"skirt_mz": skirt_mz,
	})


## 1 m columns only. A stored plan keeps the step it was queued with.
func _step_at(x: int, z: int, _focus: Vector2) -> int:
	var slot := Vector2i(x, z)
	if _plans.has(slot):
		return int(_plans[slot]["step"])
	return STEP_FINE


## Reap only after the sample has stored its result, so wait_to_finish does not
## sit inside this frame during the 256 samples.
func _reap_sample() -> void:
	if _sample_thread == null:
		return
	_mailbox.mtx.lock()
	var busy := _mailbox.inflight > 0
	_mailbox.mtx.unlock()
	if busy:
		return
	_sample_thread.wait_to_finish()
	_sample_thread = null


## One cell per call, on the private thread. Not started until this frame's
## draw pass has already chosen live or LOD.
func _dispatch_sample() -> void:
	if _generator == null or _sample_thread != null:
		return
	# Closer missing cells run before farther ones. Built cells are not in this queue.
	_sort_queue_nearest(_focus_xz())
	_mailbox.mtx.lock()
	var room := _mailbox.inflight < TASK_CAP and not _queue.is_empty()
	var job: Dictionary = {}
	if room:
		job = _queue.pop_front()
		_mailbox.inflight += 1
	_mailbox.mtx.unlock()
	if not room:
		return
	_start_job(job)


func _start_job(job: Dictionary) -> void:
	var task := SurfaceJob.new()
	task.mailbox = _mailbox
	task.generator = _generator
	task.x = int(job["x"])
	task.z = int(job["z"])
	task.size = int(job["size"])
	task.step = int(job["step"])
	task.center = job["center"]
	task.start = bool(job.get("start", false))
	task.emit_px = bool(job.get("emit_px", true))
	task.emit_mx = bool(job.get("emit_mx", false))
	task.emit_pz = bool(job.get("emit_pz", true))
	task.emit_mz = bool(job.get("emit_mz", false))
	task.snap_px = int(job.get("snap_px", task.step))
	task.snap_mx = int(job.get("snap_mx", task.step))
	task.snap_pz = int(job.get("snap_pz", task.step))
	task.snap_mz = int(job.get("snap_mz", task.step))
	task.conform_px = bool(job.get("conform_px", false))
	task.conform_mx = bool(job.get("conform_mx", false))
	task.conform_pz = bool(job.get("conform_pz", false))
	task.conform_mz = bool(job.get("conform_mz", false))
	task.skirt_px = bool(job.get("skirt_px", false))
	task.skirt_mx = bool(job.get("skirt_mx", false))
	task.skirt_pz = bool(job.get("skirt_pz", false))
	task.skirt_mz = bool(job.get("skirt_mz", false))
	task.main_thread_id = _main_thread_id
	task.source = job
	_mailbox.mtx.lock()
	_mailbox.tasks.append(task)
	_mailbox.mtx.unlock()
	# Not WorkerThreadPool. add_task runs the callable before it returns when
	# that pool is busy, which holds the gameplay frame for the whole cell.
	var thread := Thread.new()
	var err := thread.start(Callable(task, &"run"))
	if err != OK:
		_mailbox.mtx.lock()
		_mailbox.inflight -= 1
		_mailbox.tasks.erase(task)
		_mailbox.mtx.unlock()
		_queue.push_front(job)
		return
	_sample_thread = thread


## Pending cells, nearest center first. A center outside the generate disk was never queued.
func _sort_queue_nearest(focus: Vector2) -> void:
	if _queue.size() < 2:
		return
	_sort_focus = focus
	_queue.sort_custom(_queue_nearer)


func _queue_nearer(a: Variant, b: Variant) -> bool:
	var ca: Vector2 = (a as Dictionary)["center"]
	var cb: Vector2 = (b as Dictionary)["center"]
	return ca.distance_squared_to(_sort_focus) < cb.distance_squared_to(_sort_focus)


func _attach_finished() -> void:
	var budget := ATTACH_BURST if not _gate_open else 1
	var batch := _take_results(budget)
	for item in batch:
		if item is Dictionary and bool(item.get("retry", false)):
			var job: Variant = item.get("job", {})
			if job is Dictionary:
				_queue.push_front(job)
			continue
		if item is Dictionary:
			_attach_one(item)


func _take_results(max_count: int) -> Array:
	var batch: Array = []
	_mailbox.mtx.lock()
	while batch.size() < max_count and not _mailbox.results.is_empty():
		batch.append(_mailbox.results.pop_front())
	_mailbox.mtx.unlock()
	return batch


func _attach_one(item: Dictionary) -> void:
	if not is_inside_tree():
		return
	var key := Vector3i(int(item["x"]), int(item["z"]), int(item["size"]))
	var center: Vector2 = item["center"]
	var y_min := int(item.get("y_min", 0))
	var y_max := int(item.get("y_max", -1))
	var mesh := _make_mesh(item)
	var count_start := bool(item.get("start", false))
	if _built.has(key):
		var rec: Dictionary = _built[key]
		var inst: MeshInstance3D = rec.get("instance") as MeshInstance3D
		if mesh == null:
			if inst != null and is_instance_valid(inst):
				inst.mesh = null
		elif inst == null or not is_instance_valid(inst):
			rec["instance"] = _make_instance(key, mesh)
		else:
			inst.mesh = mesh
		rec["center"] = center
		rec["y_min"] = y_min
		rec["y_max"] = y_max
		if count_start and not bool(rec.get("counted", false)):
			rec["counted"] = true
			_start_attached += 1
		_free_skirts(rec)
		_free_seams(rec)
		rec["skirts"] = _make_skirts(rec.get("instance") as MeshInstance3D, item)
		rec["seams"] = _make_seams(rec.get("instance") as MeshInstance3D, item)
		_built[key] = rec
		_retire_facing_skirts(key.x, key.y)
		return
	var counted := count_start
	if counted:
		_start_attached += 1
	var created := _make_instance(key, mesh) if mesh != null else null
	_built[key] = {
		"instance": created,
		"center": center,
		"x": key.x,
		"z": key.y,
		"y_min": y_min,
		"y_max": y_max,
		"counted": counted,
		"skirts": _make_skirts(created, item),
		"seams": _make_seams(created, item),
	}
	_retire_facing_skirts(key.x, key.y)


func _make_mesh(item: Dictionary) -> ArrayMesh:
	var verts: PackedVector3Array = item.get("vertices", PackedVector3Array())
	var indices: PackedInt32Array = item.get("indices", PackedInt32Array())
	if verts.is_empty() or indices.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = item["normals"]
	arrays[Mesh.ARRAY_INDEX] = indices
	var colors: Variant = item.get("colors", PackedColorArray())
	if colors is PackedColorArray and (colors as PackedColorArray).size() == verts.size():
		arrays[Mesh.ARRAY_COLOR] = colors
	var uvs: Variant = item.get("uvs", PackedVector2Array())
	if uvs is PackedVector2Array and (uvs as PackedVector2Array).size() == verts.size():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_instance(key: Vector3i, mesh: ArrayMesh) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.name = "Lod_%d_%d_%d" % [key.x, key.y, key.z]
	inst.mesh = mesh
	inst.material_override = _material
	inst.position = Vector3(key.x, 0.0, key.y)
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inst)
	return inst


func _refresh_draw(focus: Vector2) -> void:
	var max_r := _radius_m(_max_chunks)
	var max_r2 := max_r * max_r
	var shadow_r := float(_shadow_chunks * CHUNK_M)
	var shadow_r2 := shadow_r * shadow_r
	_cull_far_queue(focus, max_r2)
	# Show or hide only. The viewer chunk is noted with the box. No column
	# asks is_area_meshed here, including the frame that chunk changes.
	_update_view_box()
	var live := {}
	for key in _built.keys():
		var rec: Dictionary = _built[key]
		var center: Vector2 = rec["center"]
		var dist2 := center.distance_squared_to(focus)
		# Past lod_max_chunks the cell is freed. Neither live nor LOD.
		if dist2 > max_r2:
			_drop_built(key as Vector3i, rec)
			continue
		var inst: MeshInstance3D = rec.get("instance") as MeshInstance3D
		if inst == null or not is_instance_valid(inst):
			continue
		var shown := true
		if _column_in_view_box(rec):
			# Trailing columns show LOD on the chunk-change pass while the
			# live mesh is still up. Any other frame stays exclusive.
			var leaving := _chunk_changed and _on_trailing_side(rec)
			if not leaving:
				shown = not bool(rec.get("live_up", false))
		elif bool(rec.get("live_up", false)):
			# The viewer drops that mesh on the way out. A return has to ask again.
			rec["live_up"] = false
		if inst.visible != shown:
			inst.visible = shown
		if not shown:
			# Parent hide takes the skirts and seams with the LOD.
			live[key as Vector3i] = true
			continue
		var cast := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if dist2 <= shadow_r2:
			cast = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_match_shadow(rec, cast)
	_sync_seams(live)


## The camera's VoxelViewer, by group or as the child named VoxelViewer.
## Missing viewer means no column is live, so the LOD stays up.
func _voxel_viewer() -> VoxelViewer:
	if _viewer != null and is_instance_valid(_viewer):
		return _viewer
	_viewer = null
	var tree := get_tree()
	if tree == null:
		return null
	var grouped := tree.get_first_node_in_group(&"voxel_viewer")
	if grouped is VoxelViewer:
		_viewer = grouped
		return _viewer
	if not is_instance_valid(_player):
		_player = tree.get_first_node_in_group(&"player") as Node3D
	if _player == null:
		return null
	_viewer = _player.get_node_or_null(^"Head/Camera3D/VoxelViewer") as VoxelViewer
	return _viewer


## Box the viewer is using this frame. Half-extent is view_distance on X and Z,
## and view_distance * view_distance_vertical_ratio on Y. No second radius.
## The chunk test uses that same terrain-space position, in 16 m blocks.
func _update_view_box() -> void:
	_have_view_box = false
	_chunk_changed = false
	_step_x = 0
	_step_z = 0
	var viewer := _voxel_viewer()
	if viewer == null:
		return
	var at := viewer.global_position
	if _terrain != null and is_instance_valid(_terrain):
		at = _terrain.to_local(at)
	_viewer_xz = Vector2(at.x, at.z)
	_note_viewer_chunk(at.x, at.z)
	var reach := float(viewer.view_distance)
	var vertical := reach * float(viewer.view_distance_vertical_ratio)
	if reach <= 0.0 or vertical <= 0.0:
		return
	var half := Vector3(reach, vertical, reach)
	_view_box = AABB(at - half, half * 2.0)
	_have_view_box = true


## 16 m chunk of the viewer in terrain space. The first sample is not a change.
## No get_voxel and no raycast.
func _note_viewer_chunk(x: float, z: float) -> void:
	var cx := _snap(int(floor(x)), CHUNK_M)
	var cz := _snap(int(floor(z)), CHUNK_M)
	if not _have_viewer_chunk:
		_viewer_cx = cx
		_viewer_cz = cz
		_have_viewer_chunk = true
		return
	if cx == _viewer_cx and cz == _viewer_cz:
		return
	_step_x = cx - _viewer_cx
	_step_z = cz - _viewer_cz
	_viewer_cx = cx
	_viewer_cz = cz
	_chunk_changed = true


## The cell's 16 m square overlaps the viewer box, and its surface blocks meet
## that box in Y. A missing viewer, or a cell with no surface, is not inside.
func _column_in_view_box(rec: Dictionary) -> bool:
	if not _have_view_box:
		return false
	var y_min := int(rec.get("y_min", 0))
	var y_max := int(rec.get("y_max", -1))
	if y_max < y_min:
		return false
	var solid0 := maxi(y_min - 1, 0)
	var solid1 := maxi(y_max - 1, 0)
	var y0 := _snap(mini(solid0, solid1), CHUNK_M)
	var y1 := _snap(maxi(solid0, solid1), CHUNK_M) + CHUNK_M
	var origin := Vector3(float(rec.get("x", 0)), float(y0), float(rec.get("z", 0)))
	var column := AABB(origin, Vector3(float(CHUNK_M), float(y1 - y0), float(CHUNK_M)))
	return _view_box.intersects(column)


## True when this column still overlaps the box and sits on the face opposite
## the chunk step. Moving +X leaves the min-X row. A diagonal step counts either face.
func _on_trailing_side(rec: Dictionary) -> bool:
	if _step_x == 0 and _step_z == 0:
		return false
	if not _have_view_box:
		return false
	var x := float(rec.get("x", 0))
	var z := float(rec.get("z", 0))
	var span := float(CHUNK_M)
	var box_max := _view_box.position + _view_box.size
	# One chunk in from the face the viewer just left. That is the row still
	# inside the box and about to be the one the viewer drops.
	if _step_x > 0 and x + span <= _view_box.position.x + span:
		return true
	if _step_x < 0 and x >= box_max.x - span:
		return true
	if _step_z > 0 and z + span <= _view_box.position.z + span:
		return true
	if _step_z < 0 and z >= box_max.z - span:
		return true
	return false


## One column inside the box, after the show/hide pass. Not on the frame the
## viewer chunk changed, and not while a sample is in flight. The result is
## stored on the cell. The draw pass reads it later and does not ask itself.
func _ask_one_column() -> void:
	if _chunk_changed or not _have_view_box or is_sampling():
		return
	var chosen := Vector3i.ZERO
	var chosen_d := 0.0
	var have := false
	var fallback := Vector3i.ZERO
	var fallback_d := 0.0
	var have_fallback := false
	for key in _built.keys():
		var rec: Dictionary = _built[key]
		if bool(rec.get("live_up", false)):
			continue
		if not _column_in_view_box(rec):
			continue
		var center: Vector2 = rec["center"]
		var dist := center.distance_squared_to(_viewer_xz)
		if not have_fallback or dist < fallback_d:
			fallback = key as Vector3i
			fallback_d = dist
			have_fallback = true
		if _have_ask_key and (key as Vector3i) == _ask_key:
			continue
		if not have or dist < chosen_d:
			chosen = key as Vector3i
			chosen_d = dist
			have = true
	if not have and have_fallback:
		chosen = fallback
		have = true
	if not have:
		return
	var rec: Dictionary = _built[chosen]
	rec["live_up"] = _live_surface_meshed(rec)
	_built[chosen] = rec
	_ask_key = chosen
	_have_ask_key = true


## Generated blocks in this cell's surface span. The span is y_min - 1 through
## y_max - 1, in the same 16 m Y blocks as before. A skipped or rejected block
## does not count. None generated yet means the live mesh is not up. No
## get_voxel and no raycast. The draw pass does not call this.
func _live_surface_meshed(rec: Dictionary) -> bool:
	if _terrain == null or not is_instance_valid(_terrain):
		return false
	if not _terrain.has_method(&"is_area_meshed"):
		return false
	var y_min := int(rec.get("y_min", 0))
	var y_max := int(rec.get("y_max", -1))
	if y_max < y_min:
		return false
	var solid0 := maxi(y_min - 1, 0)
	var solid1 := maxi(y_max - 1, 0)
	var b0 := int(floor(float(solid0) / float(CHUNK_M)))
	var b1 := int(floor(float(solid1) / float(CHUNK_M)))
	# Cell origin is already in terrain space. The box stops one voxel
	# short so the test does not ask for the next block.
	var extent := Vector3(CHUNK_M, CHUNK_M, CHUNK_M) - Vector3.ONE
	var counted := 0
	var by := b0
	while by <= b1:
		var origin := Vector3i(int(rec["x"]), by * CHUNK_M, int(rec["z"]))
		if not _MoonGenerator.block_was_generated(origin):
			by += 1
			continue
		counted += 1
		if not bool(_terrain.call(&"is_area_meshed", AABB(Vector3(origin), extent))):
			return false
		by += 1
	return counted > 0


## Past the draw radius. The plan entry goes too, so the generate disk can build it again.
func _drop_built(key: Vector3i, rec: Dictionary) -> void:
	var inst: MeshInstance3D = rec.get("instance") as MeshInstance3D
	if inst != null and is_instance_valid(inst):
		inst.visible = false
		inst.queue_free()
	_built.erase(key)
	var x := int(rec.get("x", key.x))
	var z := int(rec.get("z", key.y))
	_plans.erase(Vector2i(x, z))


## Queued cells past the draw radius are not sampled. Start-disk jobs stay so the gate can finish.
func _cull_far_queue(focus: Vector2, max_r2: float) -> void:
	var i := 0
	while i < _queue.size():
		var job: Variant = _queue[i]
		if job is Dictionary and not bool((job as Dictionary).get("start", false)):
			var center: Vector2 = (job as Dictionary)["center"]
			if center.distance_squared_to(focus) > max_r2:
				_plans.erase(Vector2i(int(job["x"]), int(job["z"])))
				_queue.remove_at(i)
				continue
		i += 1


func _complete_preload() -> void:
	if _preload_sent or not _armed:
		return
	if _start_attached < _start_total:
		return
	_preload_done = true
	_preload_sent = true
	preload_ready.emit()


func _stream(focus: Vector2) -> void:
	if _generator == null:
		return
	if _have_stream and focus.distance_squared_to(_stream_focus) < float(CHUNK_M * CHUNK_M):
		return
	_stream_focus = focus
	_have_stream = true
	# Walking disk. New ground only. Then cells out to lod_max whose surface block
	# was already filled. That second pass is a dictionary lookup, once per chunk.
	_schedule(focus, _generate_radius_m(), false)
	_schedule_remembered(focus)


## Missing cells outside the generate disk and inside lod_max_chunks.
## Sampled only when the surface block of that column was filled. No surface sample.
func _schedule_remembered(focus: Vector2) -> void:
	var max_r := _radius_m(_max_chunks)
	var gen_r := _generate_radius_m()
	if max_r <= 0.0 or max_r <= gen_r or _generator == null:
		return
	var reach := int(ceil(max_r))
	var min_x := _snap(int(floor(focus.x)) - reach, CHUNK_M)
	var max_x := _snap(int(floor(focus.x)) + reach, CHUNK_M)
	var min_z := _snap(int(floor(focus.y)) - reach, CHUNK_M)
	var max_z := _snap(int(floor(focus.y)) + reach, CHUNK_M)
	var x := min_x
	while x <= max_x:
		var z := min_z
		while z <= max_z:
			var slot := Vector2i(x, z)
			var center := Vector2(float(x) + float(CHUNK_M) * 0.5, float(z) + float(CHUNK_M) * 0.5)
			var outside := not _center_in_disk(center, focus, gen_r)
			var inside := _center_in_disk(center, focus, max_r)
			if outside and inside and not _plans.has(slot) and not _built.has(Vector3i(x, z, CHUNK_M)):
				if _surface_block_generated(x, z):
					_enqueue_cell(x, z, focus, max_r, false)
			z += CHUNK_M
		x += CHUNK_M


## Dictionary lookup across the column. The walkable Y is not known without a
## surface sample, and this path does not take one. A filled block in the column
## means that column was generated, surface included. Sky above the cap is not asked.
func _surface_block_generated(x: int, z: int) -> bool:
	var top := _sky_block_origin()
	var y := 0
	while y <= top:
		if _MoonGenerator.block_was_generated(Vector3i(x, y, z)):
			return true
		y += CHUNK_M
	return false


func _sky_block_origin() -> int:
	var cap := _limit("column_depth", 150) + _limit("hill_amplitude", 1) + _limit("crater_rim_height_max", 8) + SKY_MARGIN
	return _snap(cap, CHUNK_M)


func _focus_xz() -> Vector2:
	if not is_instance_valid(_player):
		var tree := get_tree()
		_player = null
		if tree != null:
			_player = tree.get_first_node_in_group(&"player") as Node3D
	if _player == null:
		return _spawn
	var at := _player.global_position
	if _terrain != null and is_instance_valid(_terrain):
		at = _terrain.to_local(at)
	return Vector2(at.x, at.z)


func _center_in_disk(center: Vector2, focus: Vector2, radius: float) -> bool:
	if radius <= 0.0:
		return false
	return center.distance_squared_to(focus) <= radius * radius


## Skirt when that neighbor will not be generated. A cell already planned keeps the shared edge.
func _needs_skirt(nx: int, nz: int, focus: Vector2, radius: float) -> bool:
	if _plans.has(Vector2i(nx, nz)):
		return false
	var center := Vector2(float(nx) + float(CHUNK_M) * 0.5, float(nz) + float(CHUNK_M) * 0.5)
	return not _center_in_disk(center, focus, radius)


func _make_skirts(parent: MeshInstance3D, item: Dictionary) -> Dictionary:
	var skirts := {}
	if parent == null or not is_instance_valid(parent):
		return skirts
	for side in ["px", "mx", "pz", "mz"]:
		var geom: Variant = item.get("skirt_" + side, {})
		if not (geom is Dictionary):
			continue
		var mesh := _make_mesh(geom)
		if mesh == null:
			continue
		var inst := MeshInstance3D.new()
		inst.name = "Skirt_%s" % side
		inst.mesh = mesh
		inst.material_override = _material
		inst.cast_shadow = parent.cast_shadow
		parent.add_child(inst)
		skirts[side] = inst
	return skirts


func _make_seams(parent: MeshInstance3D, item: Dictionary) -> Dictionary:
	var seams := {}
	if parent == null or not is_instance_valid(parent):
		return seams
	for side in ["px", "mx", "pz", "mz"]:
		var geom: Variant = item.get("seam_" + side, {})
		if not (geom is Dictionary):
			continue
		var mesh := _make_mesh(geom)
		if mesh == null:
			continue
		var inst := MeshInstance3D.new()
		inst.name = "Seam_%s" % side
		inst.mesh = mesh
		inst.material_override = _material
		inst.cast_shadow = parent.cast_shadow
		inst.visible = false
		parent.add_child(inst)
		seams[side] = inst
	return seams


func _free_seams(rec: Dictionary) -> void:
	var seams: Variant = rec.get("seams", {})
	if not (seams is Dictionary):
		return
	for side in seams.keys():
		var inst: MeshInstance3D = seams[side] as MeshInstance3D
		if inst != null and is_instance_valid(inst):
			inst.visible = false
			inst.queue_free()


func _match_shadow(rec: Dictionary, cast: int) -> void:
	var inst: MeshInstance3D = rec.get("instance") as MeshInstance3D
	if inst != null and is_instance_valid(inst) and inst.cast_shadow != cast:
		inst.cast_shadow = cast
	for bucket in ["skirts", "seams"]:
		var group: Variant = rec.get(bucket, {})
		if not (group is Dictionary):
			continue
		for side in group.keys():
			var child: MeshInstance3D = group[side] as MeshInstance3D
			if child != null and is_instance_valid(child) and child.cast_shadow != cast:
				child.cast_shadow = cast


## A seam stays up when this pass hid the neighbor LOD. That neighbor is live.
## A neighbor still showing its LOD covers the edge, so the seam stays down.
func _sync_seams(live: Dictionary) -> void:
	for key in _built.keys():
		var rec: Dictionary = _built[key]
		var seams: Variant = rec.get("seams", {})
		if not (seams is Dictionary) or (seams as Dictionary).is_empty():
			continue
		var x := int(rec.get("x", 0))
		var z := int(rec.get("z", 0))
		_seam_side(seams, "px", x + CHUNK_M, z, live)
		_seam_side(seams, "mx", x - CHUNK_M, z, live)
		_seam_side(seams, "pz", x, z + CHUNK_M, live)
		_seam_side(seams, "mz", x, z - CHUNK_M, live)


func _seam_side(seams: Dictionary, side: String, nx: int, nz: int, live: Dictionary) -> void:
	var inst: MeshInstance3D = seams.get(side) as MeshInstance3D
	if inst == null or not is_instance_valid(inst):
		return
	var show := live.has(Vector3i(nx, nz, CHUNK_M))
	if inst.visible != show:
		inst.visible = show


func _free_skirts(rec: Dictionary) -> void:
	var skirts: Variant = rec.get("skirts", {})
	if not (skirts is Dictionary):
		return
	for side in skirts.keys():
		var inst: MeshInstance3D = skirts[side] as MeshInstance3D
		if inst != null and is_instance_valid(inst):
			inst.visible = false
			inst.queue_free()


func _retire_facing_skirts(x: int, z: int) -> void:
	_drop_skirt(x - CHUNK_M, z, "px")
	_drop_skirt(x + CHUNK_M, z, "mx")
	_drop_skirt(x, z - CHUNK_M, "pz")
	_drop_skirt(x, z + CHUNK_M, "mz")


func _drop_skirt(x: int, z: int, side: String) -> void:
	var key := Vector3i(x, z, CHUNK_M)
	if not _built.has(key):
		return
	var rec: Dictionary = _built[key]
	var skirts: Variant = rec.get("skirts", {})
	if not (skirts is Dictionary) or not skirts.has(side):
		return
	var inst: MeshInstance3D = skirts[side] as MeshInstance3D
	if inst != null and is_instance_valid(inst):
		inst.visible = false
		inst.queue_free()
	skirts.erase(side)
	rec["skirts"] = skirts
	_built[key] = rec


func _snap(v: int, span: int) -> int:
	return int(floor(float(v) / float(span))) * span
