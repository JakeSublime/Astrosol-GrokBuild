extends MeshInstance3D
## Shadow-only walls on the loaded view box, plus a floor under bedrock.
## A ray onto the real surface passes over a wall. A ray into a buried room hits one.
## Open pits stay lit: those rays come through the dug opening, not this distant wall.
## No collision and no voxel edits. The mesh is not drawn in the color pass.
## A worker samples the rim. The frame installs at most one finished mesh.

## One mesh block. The shell is rebuilt after the camera moves about this far.
const REBUILD_DISTANCE := 16.0
## Thick enough that a grazing shadow ray cannot slip between thin triangles.
const WALL_THICKNESS := 4.0
## One column per cell. A 4 m wall is one cell thick and steps by this along its length.
const COLUMN_SPACING := 8.0
## Slab occupying the meter just under bedrock. Top meets the walls at y = 0.
const FLOOR_TOP := -1.0
const FLOOR_THICKNESS := 1.0
## Mesh blocks are 32 m. The fallback axis is how many of those fit inside chunk_sphere_radius.
const _MESH_BLOCK_M := 32.0
## Used when chunk_sphere_radius is missing or not positive. Surface axis is 256 m.
const _AXIS_FALLBACK_M := 256.0

const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")

var _anchor := Vector2(INF, INF)
var _half := -1.0
## Cylinder radius used only when the live viewer half is not positive. Cached at setup.
var _axis_fallback_m := 256.0
var _bad_sphere_warned := false
var _has_shell := false
var _camera: Camera3D
var _viewer: VoxelViewer
var _generator: RefCounted
var _box_tris := PackedInt32Array()


## The pool task holds this, not the mesh node. Quit can free the node while a walk is still leaving.
## The mutex is process-lifetime and is never freed.
class _ShellTask extends RefCounted:
	const _Moon := preload("res://scripts/world/moon_generator.gd")
	static var _mutex := Mutex.new()
	static var _busy := false
	static var _pending_ready := false
	static var _pending_verts := PackedVector3Array()
	static var _pending_indices := PackedInt32Array()
	static var _pending_flat := Vector2.ZERO
	static var _pending_half := 0.0

	var generator: RefCounted
	var center := Vector3.ZERO
	var half := 0.0
	## Used only when half is not a positive cylinder radius.
	var reach_fallback := 0.0
	var tris := PackedInt32Array()

	static func try_begin() -> bool:
		_mutex.lock()
		if _busy:
			_mutex.unlock()
			return false
		_busy = true
		_mutex.unlock()
		return true

	static func release_worker() -> void:
		_mutex.lock()
		_busy = false
		_mutex.unlock()

	static func take_job() -> Dictionary:
		_mutex.lock()
		if not _pending_ready:
			_mutex.unlock()
			return {}
		var job := {
			"verts": _pending_verts,
			"indices": _pending_indices,
			"flat": _pending_flat,
			"half": _pending_half,
		}
		_pending_verts = PackedVector3Array()
		_pending_indices = PackedInt32Array()
		_pending_ready = false
		_mutex.unlock()
		return job

	static func _publish(verts: PackedVector3Array, indices: PackedInt32Array, flat: Vector2, shell_half: float) -> void:
		_mutex.lock()
		if _Moon.shutting_down:
			_busy = false
			_mutex.unlock()
			return
		_pending_verts = verts
		_pending_indices = indices
		_pending_flat = flat
		_pending_half = shell_half
		_pending_ready = true
		_busy = false
		_mutex.unlock()

	## Pool thread. surface_height only. No scene tree, no ArrayMesh, no mutex across the walk.
	## A run on the main thread means the pool executed this on the caller. Leave the shell stale.
	func run(spacing: float, wall: float, floor_top: float, floor_thick: float) -> void:
		if _Moon.shutting_down or _on_main_thread():
			release_worker()
			return
		if generator == null or not is_instance_valid(generator):
			release_worker()
			return
		var min_x := center.x - half
		var max_x := center.x + half
		var min_z := center.z - half
		var max_z := center.z + half
		var verts := PackedVector3Array()
		var indices := PackedInt32Array()
		var ok := _fill_slab(verts, indices, max_x - wall, max_x, min_z, max_z, spacing)
		ok = ok and _fill_slab(verts, indices, min_x, min_x + wall, min_z, max_z, spacing)
		ok = ok and _fill_slab(verts, indices, min_x + wall, max_x - wall, max_z - wall, max_z, spacing)
		ok = ok and _fill_slab(verts, indices, min_x + wall, max_x - wall, min_z, min_z + wall, spacing)
		if not ok or _Moon.shutting_down:
			release_worker()
			return
		_add_box(
			verts,
			indices,
			Vector3(min_x, floor_top, min_z),
			Vector3(max_x - min_x, floor_thick, max_z - min_z)
		)
		if _Moon.shutting_down:
			release_worker()
			return
		_publish(verts, indices, Vector2(center.x, center.z), half)

	func _fill_slab(
		verts: PackedVector3Array,
		indices: PackedInt32Array,
		x0: float,
		x1: float,
		z0: float,
		z1: float,
		spacing: float
	) -> bool:
		if _Moon.shutting_down:
			return false
		if x1 <= x0 or z1 <= z0:
			return true
		var x := x0
		while x < x1:
			var cell_x1 := minf(x + spacing, x1)
			var z := z0
			while z < z1:
				if _Moon.shutting_down:
					return false
				var cell_z1 := minf(z + spacing, z1)
				if _cell_outside_radius(x, cell_x1, z, cell_z1):
					z = cell_z1
					continue
				var top := _highest_surface(x, cell_x1, z, cell_z1)
				if top < 0.0:
					return false
				if top > 0.0:
					_add_box(verts, indices, Vector3(x, 0.0, z), Vector3(cell_x1 - x, top, cell_z1 - z))
				z = cell_z1
			x = cell_x1
		return true

	## Closest point of the cell past the viewer's horizontal radius. Do not sample that corner.
	func _cell_outside_radius(x0: float, x1: float, z0: float, z1: float) -> bool:
		var reach := half
		if reach <= 0.0:
			reach = reach_fallback
		var cx := clampf(center.x, x0, x1)
		var cz := clampf(center.z, z0, z1)
		var dx := cx - center.x
		var dz := cz - center.z
		return dx * dx + dz * dz > reach * reach

	func _highest_surface(x0: float, x1: float, z0: float, z1: float) -> float:
		if _Moon.shutting_down or generator == null or not is_instance_valid(generator):
			return -1.0
		var ix0 := floori(x0)
		var iz0 := floori(z0)
		var ix1 := maxi(ceili(x1) - 1, ix0)
		var iz1 := maxi(ceili(z1) - 1, iz0)
		var mid_x := clampi(floori((x0 + x1) * 0.5), ix0, ix1)
		var mid_z := clampi(floori((z0 + z1) * 0.5), iz0, iz1)
		var points := PackedVector2Array([
			Vector2(ix0, iz0),
			Vector2(ix1, iz0),
			Vector2(ix0, iz1),
			Vector2(ix1, iz1),
			Vector2(mid_x, mid_z),
		])
		var best := 0.0
		for point in points:
			if _Moon.shutting_down or not is_instance_valid(generator):
				return -1.0
			best = maxf(best, float(generator.call(&"surface_height", int(point.x), int(point.y))))
		return best

	func _add_box(verts: PackedVector3Array, indices: PackedInt32Array, origin: Vector3, size: Vector3) -> void:
		if size.x <= 0.0 or size.y <= 0.0 or size.z <= 0.0:
			return
		var base := verts.size()
		var x0 := origin.x
		var y0 := origin.y
		var z0 := origin.z
		var x1 := origin.x + size.x
		var y1 := origin.y + size.y
		var z1 := origin.z + size.z
		verts.push_back(Vector3(x0, y0, z0))
		verts.push_back(Vector3(x1, y0, z0))
		verts.push_back(Vector3(x1, y1, z0))
		verts.push_back(Vector3(x0, y1, z0))
		verts.push_back(Vector3(x0, y0, z1))
		verts.push_back(Vector3(x1, y0, z1))
		verts.push_back(Vector3(x1, y1, z1))
		verts.push_back(Vector3(x0, y1, z1))
		for offset in tris:
			indices.push_back(base + int(offset))

	static func _on_main_thread() -> bool:
		return OS.get_thread_caller_id() == OS.get_main_thread_id()


func _ready() -> void:
	_cache_axis_fallback()
	_box_tris = PackedInt32Array([
		0, 2, 1, 0, 3, 2,
		4, 5, 6, 4, 6, 7,
		0, 7, 3, 0, 4, 7,
		1, 2, 6, 1, 6, 5,
		0, 1, 5, 0, 5, 4,
		3, 6, 2, 3, 7, 6,
	])
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.WHITE
	material_override = material


func _process(_delta: float) -> void:
	var spike_t0 := Time.get_ticks_usec()
	var installed := _run_shell_frame()
	_FrameSpikeLog.record_shell(float(Time.get_ticks_usec() - spike_t0) / 1000.0, installed)


func _run_shell_frame() -> bool:
	if _MoonGenerator.shutting_down:
		return false
	var installed := _install_ready_shell()
	var terrain := get_parent() as VoxelTerrain
	if terrain == null:
		return installed
	var camera := _viewer_camera(terrain)
	var generator := _terrain_generator(terrain)
	if camera == null or generator == null:
		return installed
	var extents := _box_half_extents(terrain, camera)
	# Horizontal rim only. Vertical reach is the sky cap, not the height of this mesh.
	var half := extents.x
	if half < 1.0 or extents.y <= 0.0:
		return installed
	var local := terrain.to_local(camera.global_position)
	var flat := Vector2(local.x, local.z)
	if _has_shell and is_equal_approx(_half, half) and flat.distance_to(_anchor) < REBUILD_DISTANCE:
		return installed
	_start_shell_worker(generator, local, half)
	return installed


func _install_ready_shell() -> bool:
	var job := _ShellTask.take_job()
	if job.is_empty():
		return false
	var verts: PackedVector3Array = job["verts"]
	var indices: PackedInt32Array = job["indices"]
	var installed := false
	if verts.is_empty():
		mesh = null
	else:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_INDEX] = indices
		var built := ArrayMesh.new()
		built.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh = built
		installed = true
	_anchor = job["flat"]
	_half = float(job["half"])
	_has_shell = true
	return installed


func _start_shell_worker(generator: _MoonGenerator, center: Vector3, half: float) -> void:
	if _MoonGenerator.shutting_down:
		return
	# add_task from a pool thread runs on that caller when the pool is busy.
	if WorkerThreadPool.get_caller_task_id() != -1:
		return
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return
	if not _ShellTask.try_begin():
		return
	var task := _ShellTask.new()
	task.generator = generator
	task.center = center
	task.half = half
	task.reach_fallback = _axis_fallback_m
	task.tris = _box_tris
	var task_id := WorkerThreadPool.add_task(
		Callable(task, &"run").bind(COLUMN_SPACING, WALL_THICKNESS, FLOOR_TOP, FLOOR_THICKNESS),
		false,
		"Shadow shell"
	)
	if task_id == -1:
		_ShellTask.release_worker()


## Same axis the sky uses when the sphere is present: floor(sphere / (32 * sqrt(3))) * 32.
## A missing or non-positive sphere warns once and uses 256 m.
func _cache_axis_fallback() -> void:
	var sphere_value: Variant = Balance.get(&"chunk_sphere_radius")
	var sphere := 0.0
	if sphere_value is int or sphere_value is float:
		sphere = float(sphere_value)
	if sphere <= 0.0:
		if not _bad_sphere_warned:
			_bad_sphere_warned = true
			push_warning(
				"Light shell cylinder: Balance.chunk_sphere_radius was %s. The corner skip is using 256 m."
				% str(sphere_value)
			)
		_axis_fallback_m = _AXIS_FALLBACK_M
		return
	var fitted := maxi(int(sphere), int(_MESH_BLOCK_M))
	var blocks := int(floor(float(fitted) / (_MESH_BLOCK_M * sqrt(3.0))))
	blocks = maxi(blocks, 1)
	_axis_fallback_m = float(blocks) * _MESH_BLOCK_M


func _box_half_extents(terrain: VoxelTerrain, camera: Camera3D) -> Vector2:
	# Horizontal half-extent is the loaded view and the shell's rim.
	# Vertical reach is the sky cap on the viewer. The shell is not that tall.
	var horizontal := float(terrain.max_view_distance)
	var ratio := 1.0
	var viewer := _viewer_of(camera)
	if viewer != null and viewer.view_distance > 0:
		horizontal = minf(horizontal, float(viewer.view_distance))
		ratio = float(viewer.view_distance_vertical_ratio)
	return Vector2(horizontal, horizontal * ratio)


func _viewer_of(camera: Camera3D) -> VoxelViewer:
	if _viewer != null and is_instance_valid(_viewer):
		var parent := _viewer.get_parent()
		if parent == camera or (camera != null and parent == camera.get_parent()):
			return _viewer
	_viewer = null
	if camera == null:
		return null
	var host := camera.get_parent()
	if host != null:
		_viewer = host.get_node_or_null(^"VoxelViewer") as VoxelViewer
	if _viewer == null:
		_viewer = camera.get_node_or_null(^"VoxelViewer") as VoxelViewer
	return _viewer


func _viewer_camera(terrain: Node) -> Camera3D:
	if _camera != null and is_instance_valid(_camera):
		return _camera
	var world := terrain.get_parent()
	if world == null:
		return null
	var player := world.get_node_or_null(^"Player")
	if player == null:
		return null
	_camera = player.get_node_or_null(^"Head/Camera3D") as Camera3D
	return _camera


func _terrain_generator(terrain: Node) -> _MoonGenerator:
	if _generator != null and is_instance_valid(_generator):
		return _generator as _MoonGenerator
	_generator = null
	if terrain == null or not terrain.has_method(&"get_generator"):
		return null
	var found: Variant = terrain.call(&"get_generator")
	if found is _MoonGenerator:
		_generator = found
		return _generator as _MoonGenerator
	return null
