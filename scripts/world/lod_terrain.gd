extends Node3D
## Blocky surface mesh around the player. No collision and no voxel fill.
## Each sample is a flat top at an integer height, plus a vertical wall where a
## neighbor is lower, including the column across a cell edge. Samples run on a
## private thread, not WorkerThreadPool. add_task on that pool runs a whole 1 m
## cell on the caller when every worker is busy. The frame only attaches meshes.
## A cell stays visible until the live terrain has meshed the ground under it.
## The mesh is kept, so walking back does not sample that cell again.

const CHUNK_M := 16
## Live voxel reach. Cells whose centers lie inside this ask is_area_meshed.
const LIVE_M := 96.0
## Sample step is 1 m out to this many chunks, then 2 m out to lod_max_chunks.
const FINE_CHUNKS := 24
const STEP_FINE := 1
const STEP_COARSE := 2
## One surface sample at a time, on its own thread. Voxel meshing uses
## WorkerThreadPool, and add_task on that pool runs the sample on the gameplay
## frame when every worker is busy.
const TASK_CAP := 1
const ATTACH_BURST := 8
const FALLBACK_PRELOAD := 12
const FALLBACK_GENERATE := 48
const FALLBACK_SHADOW := 24
const FALLBACK_MAX := 48
## Regolith tint from MaterialDB / the block faces in terrain_setup.gd.
const DUST := Color(0.55, 0.52, 0.48)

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
var _armed := false
var _gate_open := false
var _preload_done := false
var _preload_sent := false
var _start_total := 0
var _start_attached := 0
var _cover_cursor := 0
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


class SurfaceJob:
	extends RefCounted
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
	var _verts := PackedVector3Array()
	var _norms := PackedVector3Array()
	var _indices := PackedInt32Array()
	var _cache := {}
	var _caves := {}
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
		_cache = {}
		_caves = {}
		_failed = false
		var heights := PackedInt32Array()
		heights.resize(quads * quads)
		var y_min := 1000000000
		var y_max := -1000000000
		for iz in quads:
			if _failed or mailbox.abandoned or _shutting_down():
				return _empty()
			var wz := z + iz * step
			for ix in quads:
				var wx := x + ix * step
				var shown := _shown_height(wx, wz, ix, iz, quads)
				var true_h := _height(wx, wz, step)
				if _failed:
					return _empty()
				heights[iz * quads + ix] = shown
				if shown < y_min:
					y_min = shown
				if shown > y_max:
					y_max = shown
				if true_h < y_min:
					y_min = true_h
				if true_h > y_max:
					y_max = true_h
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
				_top(x0, z0, x1, z1, h)
				if ix + 1 < quads:
					_wall_x(x1, z0, z1, h, int(heights[row + ix + 1]), true)
				elif emit_px:
					_border_x(true, h, iz)
				if iz + 1 < quads:
					_wall_z(z1, x0, x1, h, int(heights[row + quads + ix]), true)
				elif emit_pz:
					_border_z(true, h, ix)
				if ix == 0 and emit_mx:
					_border_x(false, h, iz)
				if iz == 0 and emit_mz:
					_border_z(false, h, ix)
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
		}

	## Edge columns that must meet an already built neighbor use that neighbor's
	## snap. Interior columns use this cell's own step.
	func _shown_height(wx: int, wz: int, ix: int, iz: int, quads: int) -> int:
		var use := step
		if ix == 0 and conform_mx and snap_mx > use:
			use = snap_mx
		if ix == quads - 1 and conform_px and snap_px > use:
			use = snap_px
		if iz == 0 and conform_mz and snap_mz > use:
			use = snap_mz
		if iz == quads - 1 and conform_pz and snap_pz > use:
			use = snap_pz
		return _height(wx, wz, use)

	func _height(wx: int, wz: int, column_step: int) -> int:
		if _failed:
			return 0
		var span := maxi(column_step, 1)
		var sx := _snap(wx, span)
		var sz := _snap(wz, span)
		var key := Vector2i(sx, sz)
		if _cache.has(key):
			return int(_cache[key])
		if mailbox.abandoned or _shutting_down():
			_failed = true
			return 0
		var h := _sample(sx, sz)
		_cache[key] = h
		return h

	func _sample(wx: int, wz: int) -> int:
		if generator == null or not generator.has_method(&"sample_surface_column"):
			return 0
		var value: Variant = generator.call(&"sample_surface_column", wx, wz, _caves)
		if value == null:
			return 0
		return int(value)

	func _shutting_down() -> bool:
		if generator == null:
			return false
		return bool(generator.get(&"shutting_down"))

	func _snap(v: int, span: int) -> int:
		return int(floor(float(v) / float(span))) * span

	func _top(x0: float, z0: float, x1: float, z1: float, h: int) -> void:
		var y := float(h)
		# cross(b - a, c - a) is +Y. Same winding the old sheet used for an upward face.
		_quad(
			Vector3(x0, y, z0),
			Vector3(x0, y, z1),
			Vector3(x1, y, z0),
			Vector3(x1, y, z1),
			Vector3.UP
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

	func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
		var i := _verts.size()
		_verts.append(a)
		_verts.append(b)
		_verts.append(c)
		_verts.append(d)
		_norms.append(normal)
		_norms.append(normal)
		_norms.append(normal)
		_norms.append(normal)
		_indices.append(i)
		_indices.append(i + 1)
		_indices.append(i + 2)
		_indices.append(i + 2)
		_indices.append(i + 1)
		_indices.append(i + 3)


func configure(generator: Object, spawn_xz: Vector2, terrain: Node3D = null) -> void:
	_generator = generator
	_spawn = spawn_xz
	_terrain = terrain


func is_preload_ready() -> bool:
	return _preload_done


## True while a surface sample is on the pool. Callers skip is_area_meshed then.
func is_sampling() -> bool:
	_mailbox.mtx.lock()
	var busy := _mailbox.inflight > 0
	_mailbox.mtx.unlock()
	return busy


## x is how many start-disk cells are attached. y is how many that disk contains.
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
	_schedule(_spawn, _radius_m(_preload_chunks), true)
	_armed = true


func _exit_tree() -> void:
	_mailbox.abandoned = true
	if _sample_thread != null and _sample_thread.is_started():
		_sample_thread.wait_to_finish()
		_sample_thread = null


func _process(_delta: float) -> void:
	var focus := _focus_xz()
	_pump()
	_attach_finished()
	_refresh_draw(focus)
	_complete_preload()
	if _gate_open:
		_stream(focus)
		_pump()


func _read_limits() -> void:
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


func _make_material() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = DUST
	mat.roughness = 0.96
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	_material = mat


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
	if _plans.has(slot):
		return
	var half := float(CHUNK_M) * 0.5
	var center := Vector2(float(x) + half, float(z) + half)
	# Cover the disk, including a cell whose center sits just outside it.
	# A center past lod_max_chunks is not built.
	if _gap_dist(center, half, focus) > radius:
		return
	var max_r := _radius_m(_max_chunks)
	if center.distance_squared_to(focus) > max_r * max_r:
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
	})


func _step_at(x: int, z: int, focus: Vector2) -> int:
	var slot := Vector2i(x, z)
	if _plans.has(slot):
		return int(_plans[slot]["step"])
	var center := Vector2(float(x) + float(CHUNK_M) * 0.5, float(z) + float(CHUNK_M) * 0.5)
	var fine := float(FINE_CHUNKS * CHUNK_M)
	if center.distance_squared_to(focus) <= fine * fine:
		return STEP_FINE
	return STEP_COARSE


func _pump() -> void:
	if _generator == null:
		return
	# One cell per call. Reap only after the sample has stored its result, so
	# wait_to_finish does not sit inside this frame during the 256 samples.
	if _sample_thread != null:
		_mailbox.mtx.lock()
		var busy := _mailbox.inflight > 0
		_mailbox.mtx.unlock()
		if busy:
			return
		_sample_thread.wait_to_finish()
		_sample_thread = null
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
		_built[key] = rec
		return
	var counted := count_start
	if counted:
		_start_attached += 1
	_built[key] = {
		"instance": _make_instance(key, mesh) if mesh != null else null,
		"center": center,
		"x": key.x,
		"z": key.y,
		"y_min": y_min,
		"y_max": y_max,
		"counted": counted,
	}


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
	var live_r2 := LIVE_M * LIVE_M
	for key in _built.keys():
		var rec: Dictionary = _built[key]
		var inst: MeshInstance3D = rec.get("instance") as MeshInstance3D
		if inst == null or not is_instance_valid(inst):
			continue
		var center: Vector2 = rec["center"]
		var dist2 := center.distance_squared_to(focus)
		var within := dist2 <= max_r2
		var covered := bool(rec.get("covered", false))
		var shown := within and not covered
		if inst.visible != shown:
			inst.visible = shown
		if not shown:
			continue
		var cast := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if dist2 <= shadow_r2:
			cast = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if inst.cast_shadow != cast:
			inst.cast_shadow = cast
	_probe_one_cover(focus, live_r2)


## One is_area_meshed per frame, and none while a sample is on the pool.
## The cell stays up until every surface block under it has passed.
func _probe_one_cover(focus: Vector2, live_r2: float) -> void:
	if is_sampling():
		return
	if _terrain == null or not is_instance_valid(_terrain):
		return
	if not _terrain.has_method(&"is_area_meshed"):
		return
	var keys := _built.keys()
	var n := keys.size()
	if n == 0:
		return
	for attempt in n:
		var idx := (_cover_cursor + attempt) % n
		var key: Variant = keys[idx]
		var rec: Dictionary = _built[key]
		if bool(rec.get("covered", false)):
			continue
		var center: Vector2 = rec["center"]
		if center.distance_squared_to(focus) > live_r2:
			continue
		_cover_cursor = (idx + 1) % n
		if _advance_cover(rec):
			rec["covered"] = true
			var inst: MeshInstance3D = rec.get("instance") as MeshInstance3D
			if inst != null and is_instance_valid(inst):
				inst.visible = false
		_built[key] = rec
		return


## Hide only once every surface block under the cell is meshed. The box is one
## voxel short of the next block, matching TerrainSetup, and it does not generate.
## One block of that column per call, so the frame does not wait on the stack.
func _advance_cover(rec: Dictionary) -> bool:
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
	var extent := Vector3(CHUNK_M, CHUNK_M, CHUNK_M) - Vector3.ONE
	var count := b1 - b0 + 1
	var step_i := int(rec.get("cover_i", 0))
	if step_i < 0 or step_i >= count:
		step_i = 0
	var by := b0 + step_i
	# Cell origin is already in terrain space. The box stops one voxel
	# short so the test does not ask for the next block.
	var local_origin := Vector3(float(rec["x"]), float(by * CHUNK_M), float(rec["z"]))
	if not bool(_terrain.call(&"is_area_meshed", AABB(local_origin, extent))):
		rec["cover_i"] = 0
		return false
	step_i += 1
	rec["cover_i"] = step_i
	return step_i >= count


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
	_schedule(focus, _radius_m(_generate_chunks), false)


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


func _gap_dist(center: Vector2, half: float, focus: Vector2) -> float:
	var dx := maxf(absf(focus.x - center.x) - half, 0.0)
	var dz := maxf(absf(focus.y - center.y) - half, 0.0)
	return sqrt(dx * dx + dz * dz)


func _snap(v: int, span: int) -> int:
	return int(floor(float(v) / float(span))) * span
