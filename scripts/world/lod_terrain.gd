extends Node3D
## Visual surface outside the live voxel sphere. No collision. Samples run on
## WorkerThreadPool. The frame only attaches finished meshes.

const CHUNK_M := 16
## Live voxel reach. About 96 m, six chunks. Cells fully inside this stay hidden.
const LIVE_M := 96.0
## Sample bands, measured from the player when the cell is first built.
const NEAR_M := 256.0
const MID_M := 512.0
const CELL_MIN := 32
const CELL_BAND := 64
const CELL_FAR := 128
const STEP_NEAR := 4
const STEP_MID := 16
const STEP_FAR := 32
const TASK_CAP := 4
const ATTACH_BURST := 8
const FALLBACK_PRELOAD := 48
const FALLBACK_GENERATE := 32
const FALLBACK_SHADOW := 32
const FALLBACK_MAX := 96
## Regolith tint from MaterialDB / the block faces in terrain_setup.gd.
const DUST := Color(0.55, 0.52, 0.48)

signal preload_ready

var _generator: Object
var _spawn := Vector2.ZERO
var _mailbox := Mailbox.new()
var _material: StandardMaterial3D
var _queue: Array = []
var _slots := {}
var _built := {}
var _reclip_queued := {}
var _preload_chunks := FALLBACK_PRELOAD
var _generate_chunks := FALLBACK_GENERATE
var _shadow_chunks := FALLBACK_SHADOW
var _max_chunks := FALLBACK_MAX
var _stream_focus := Vector2.ZERO
var _have_stream := false
var _player: Node3D
var _armed := false
var _preload_done := false
var _preload_sent := false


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
	## Sits just under the voxel tops where a cell overlaps the live edge.
	const SURFACE_BIAS := -0.05
	var mailbox: Mailbox
	var generator: Object
	var x := 0
	var z := 0
	var size := 32
	var step := 4
	var center := Vector2.ZERO
	var focus := Vector2.ZERO
	var live := 96.0
	var preset := PackedFloat32Array()

	func run() -> void:
		var item := _empty()
		if mailbox != null and not mailbox.abandoned:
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
			"clipped": false,
			"heights": PackedFloat32Array(),
			"vertices": PackedVector3Array(),
			"normals": PackedVector3Array(),
			"indices": PackedInt32Array(),
		}

	func _build() -> Dictionary:
		var quads := int(size / maxi(step, 1))
		if quads < 1:
			return _empty()
		var count := quads + 1
		var heights := preset
		if heights.size() != count * count:
			heights = PackedFloat32Array()
			heights.resize(count * count)
			var caves := {}
			for iz in count:
				if mailbox.abandoned or _shutting_down():
					return _empty()
				var wz := z + iz * step
				for ix in count:
					var wx := x + ix * step
					heights[iz * count + ix] = _sample(wx, wz, caves)
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		verts.resize(count * count)
		norms.resize(count * count)
		var span_step := float(step)
		for iz in count:
			for ix in count:
				var i := iz * count + ix
				var h := heights[i] + SURFACE_BIAS
				verts[i] = Vector3(float(ix * step), h, float(iz * step))
				var ix0 := maxi(ix - 1, 0)
				var ix1 := mini(ix + 1, quads)
				var iz0 := maxi(iz - 1, 0)
				var iz1 := mini(iz + 1, quads)
				var span_x := float(ix1 - ix0) * span_step
				var span_z := float(iz1 - iz0) * span_step
				var normal := Vector3.UP
				if span_x > 0.001 and span_z > 0.001:
					var dhx := (heights[iz * count + ix0] - heights[iz * count + ix1]) / span_x
					var dhz := (heights[iz0 * count + ix] - heights[iz1 * count + ix]) / span_z
					normal = Vector3(dhx, 1.0, dhz).normalized()
				norms[i] = normal
		var indices := PackedInt32Array()
		var clipped := false
		for iz in quads:
			var row := iz * count
			var cz := float(z) + (float(iz) + 0.5) * span_step
			for ix in quads:
				var cx := float(x) + (float(ix) + 0.5) * span_step
				if Vector2(cx, cz).distance_to(focus) <= live:
					clipped = true
					continue
				var a := row + ix
				var b := a + count
				var c := a + 1
				var d := b + 1
				indices.append(a)
				indices.append(b)
				indices.append(c)
				indices.append(c)
				indices.append(b)
				indices.append(d)
		return {
			"x": x,
			"z": z,
			"size": size,
			"step": step,
			"center": center,
			"clipped": clipped,
			"heights": heights,
			"vertices": verts,
			"normals": norms,
			"indices": indices,
		}

	func _sample(wx: int, wz: int, caves: Dictionary) -> float:
		if generator == null or not generator.has_method(&"sample_surface_column"):
			return 0.0
		var value: Variant = generator.call(&"sample_surface_column", wx, wz, caves)
		if value == null:
			return 0.0
		return float(value)

	func _shutting_down() -> bool:
		if generator == null:
			return false
		return bool(generator.get(&"shutting_down"))


func configure(generator: Object, spawn_xz: Vector2) -> void:
	_generator = generator
	_spawn = spawn_xz


func is_preload_ready() -> bool:
	return _preload_done


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_read_limits()
	_make_material()
	if _generator == null:
		_armed = true
		return
	_schedule(_spawn, _radius_m(_preload_chunks))
	_stream_focus = _spawn
	_have_stream = true
	_pump()
	_armed = true


func _exit_tree() -> void:
	_mailbox.abandoned = true


func _process(_delta: float) -> void:
	var focus := _focus_xz()
	_pump()
	_attach_finished()
	_refresh_draw(focus)
	_complete_preload()
	if _preload_done:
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


func _schedule(focus: Vector2, radius: float) -> void:
	if radius <= 0.0:
		return
	var reach := int(ceil(radius)) + CELL_FAR
	var min_x := _snap(int(floor(focus.x)) - reach, CELL_FAR)
	var max_x := _snap(int(floor(focus.x)) + reach, CELL_FAR)
	var min_z := _snap(int(floor(focus.y)) - reach, CELL_FAR)
	var max_z := _snap(int(floor(focus.y)) + reach, CELL_FAR)
	var x := min_x
	while x <= max_x:
		var z := min_z
		while z <= max_z:
			_consider(x, z, CELL_FAR, focus, radius)
			z += CELL_FAR
		x += CELL_FAR


func _consider(x: int, z: int, size: int, focus: Vector2, radius: float) -> void:
	var half := float(size) * 0.5
	var center := Vector2(float(x) + half, float(z) + half)
	if not _hits(center, half, focus, radius):
		return
	# The live sphere already draws this ground. Leave the slot free so leaving
	# the hole can build it once, without sampling it during the preload.
	if _inside(center, half, focus, LIVE_M):
		return
	var state := _slot_state(x, z, size)
	if state == 2:
		return
	var closest := _gap_dist(center, half, focus)
	var farthest := _corner_dist(center, half, focus)
	var cap := _cell_cap(center.distance_to(focus))
	var split := size > CELL_MIN and (
		state == 1
		or (closest < LIVE_M and farthest > LIVE_M)
		or _band(closest) != _band(farthest)
		or size > cap
	)
	if split:
		var h := int(size / 2)
		_consider(x, z, h, focus, radius)
		_consider(x + h, z, h, focus, radius)
		_consider(x, z + h, h, focus, radius)
		_consider(x + h, z + h, h, focus, radius)
		return
	if state != 0:
		return
	_take_slots(x, z, size)
	_queue.append({
		"x": x,
		"z": z,
		"size": size,
		"step": _step_for(center.distance_to(focus), size),
		"center": center,
		"focus": focus,
	})


func _band(dist: float) -> int:
	if dist <= NEAR_M:
		return 0
	if dist <= MID_M:
		return 1
	return 2


func _cell_cap(dist: float) -> int:
	if dist <= MID_M:
		return CELL_BAND
	return CELL_FAR


func _step_for(dist: float, size: int) -> int:
	var step := STEP_FAR
	if dist <= NEAR_M:
		step = STEP_NEAR
	elif dist <= MID_M:
		step = STEP_MID
	if step > size:
		step = size
	while step > 1 and size % step != 0:
		step >>= 1
	return maxi(step, 1)


func _slot_state(x: int, z: int, size: int) -> int:
	var n := int(size / CELL_MIN)
	var ix0 := _slot_index(x)
	var iz0 := _slot_index(z)
	var taken := 0
	var total := n * n
	for dz in n:
		for dx in n:
			if _slots.has(Vector2i(ix0 + dx, iz0 + dz)):
				taken += 1
	if taken <= 0:
		return 0
	if taken >= total:
		return 2
	return 1


func _take_slots(x: int, z: int, size: int) -> void:
	var n := int(size / CELL_MIN)
	var ix0 := _slot_index(x)
	var iz0 := _slot_index(z)
	for dz in n:
		for dx in n:
			_slots[Vector2i(ix0 + dx, iz0 + dz)] = true


func _slot_index(meter: int) -> int:
	return int(floor(float(meter) / float(CELL_MIN)))


func _pump() -> void:
	if _generator == null:
		return
	while true:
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
	task.focus = job.get("focus", _spawn)
	task.live = LIVE_M
	var preset: Variant = job.get("heights")
	if preset is PackedFloat32Array:
		task.preset = preset
	_mailbox.mtx.lock()
	_mailbox.tasks.append(task)
	_mailbox.mtx.unlock()
	WorkerThreadPool.add_task(Callable(task, &"run"), false, "LOD surface")


func _attach_finished() -> void:
	var budget := ATTACH_BURST if not _preload_done else 1
	var batch := _take_results(budget)
	for item in batch:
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
	var heights: PackedFloat32Array = item.get("heights", PackedFloat32Array())
	var clipped := bool(item.get("clipped", false))
	var mesh := _make_mesh(item)
	_reclip_queued.erase(key)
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
		rec["heights"] = heights
		rec["clipped"] = clipped
		rec["center"] = center
		_built[key] = rec
		return
	_built[key] = {
		"instance": _make_instance(key, mesh) if mesh != null else null,
		"center": center,
		"half": float(key.z) * 0.5,
		"heights": heights,
		"step": int(item.get("step", STEP_NEAR)),
		"x": key.x,
		"z": key.y,
		"size": key.z,
		"clipped": clipped,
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
	var max_r2 := _radius_m(_max_chunks)
	max_r2 *= max_r2
	var shadow_r := float(_shadow_chunks * CHUNK_M)
	var shadow_r2 := shadow_r * shadow_r
	for key in _built.keys():
		var rec: Dictionary = _built[key]
		var inst: MeshInstance3D = rec.get("instance") as MeshInstance3D
		if inst == null or not is_instance_valid(inst):
			continue
		var center: Vector2 = rec["center"]
		var half: float = rec["half"]
		var shown := not _inside(center, half, focus, LIVE_M) and center.distance_squared_to(focus) <= max_r2
		if inst.visible != shown:
			inst.visible = shown
		if not shown:
			continue
		var cast := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if center.distance_squared_to(focus) <= shadow_r2:
			cast = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if inst.cast_shadow != cast:
			inst.cast_shadow = cast


func _complete_preload() -> void:
	if _preload_sent or not _armed:
		return
	if not _queue.is_empty() or _inflight_count() > 0 or _pending_results():
		return
	_preload_done = true
	_preload_sent = true
	preload_ready.emit()


func _inflight_count() -> int:
	_mailbox.mtx.lock()
	var n := _mailbox.inflight
	_mailbox.mtx.unlock()
	return n


func _pending_results() -> bool:
	_mailbox.mtx.lock()
	var any := not _mailbox.results.is_empty()
	_mailbox.mtx.unlock()
	return any


func _stream(focus: Vector2) -> void:
	if _generator == null:
		return
	if _have_stream and focus.distance_squared_to(_stream_focus) < float(CHUNK_M * CHUNK_M):
		return
	_stream_focus = focus
	_have_stream = true
	_schedule(focus, _radius_m(_generate_chunks))
	_queue_reclips(focus)


func _queue_reclips(focus: Vector2) -> void:
	for key in _built.keys():
		if _reclip_queued.has(key):
			continue
		var rec: Dictionary = _built[key]
		var center: Vector2 = rec["center"]
		var half: float = float(rec["half"])
		var hits := _hits(center, half, focus, LIVE_M)
		if not hits and not bool(rec.get("clipped", false)):
			continue
		var heights: PackedFloat32Array = rec.get("heights", PackedFloat32Array())
		if heights.is_empty():
			continue
		_reclip_queued[key] = true
		_queue.append({
			"x": int(rec["x"]),
			"z": int(rec["z"]),
			"size": int(rec["size"]),
			"step": int(rec["step"]),
			"center": center,
			"focus": focus,
			"heights": heights,
		})


func _focus_xz() -> Vector2:
	if not is_instance_valid(_player):
		var tree := get_tree()
		_player = null
		if tree != null:
			_player = tree.get_first_node_in_group(&"player") as Node3D
	if _player == null:
		return _spawn
	var at := _player.global_position
	return Vector2(at.x, at.z)


func _hits(center: Vector2, half: float, focus: Vector2, radius: float) -> bool:
	return _gap_dist(center, half, focus) <= radius


func _inside(center: Vector2, half: float, focus: Vector2, radius: float) -> bool:
	return _corner_dist(center, half, focus) <= radius


func _gap_dist(center: Vector2, half: float, focus: Vector2) -> float:
	var dx := maxf(absf(focus.x - center.x) - half, 0.0)
	var dz := maxf(absf(focus.y - center.y) - half, 0.0)
	return sqrt(dx * dx + dz * dz)


func _corner_dist(center: Vector2, half: float, focus: Vector2) -> float:
	var dx := absf(focus.x - center.x) + half
	var dz := absf(focus.y - center.y) + half
	return sqrt(dx * dx + dz * dz)


func _snap(v: int, step: int) -> int:
	return int(floor(float(v) / float(step))) * step
