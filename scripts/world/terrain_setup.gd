extends Node
## Configures the parent VoxelTerrain and parents a VoxelViewer to the player Head.
## Must be a child of VoxelTerrain and earlier in the tree than the player, so the
## generator exists before the player tries to spawn.

## Spawn view and start-square cells stay 16 m. The mesh edge is 32 m, not the spawn distance.
const MESH_BLOCK_SIZE := 32
const _SPAWN_VIEW_VOXELS := 16
const _SQUARE_CHUNK_M := 16
## A few meters per frame after the start gate opens. Not a jump to the full radius.
const _VIEW_GROW_VOXELS := 4
## Fully underground, the viewer is this radius on every axis.
## The start gate still waits on this vertical half-extent. The 3 by 3 depth stays in the generator.
const _UNDERGROUND_RADIUS := 112
## Sky cap margin above column depth, hill amplitude, and the tallest rim.
const _SKY_MARGIN_M := 2.0
## is_area_meshed calls on one frame. The square is not scanned in one pass.
const _GATE_PROBES := 4
## Idle gap between autosave waves. The wave itself is a handful of chunks per frame.
const _AUTOSAVE_SEC := 300.0
const _AUTOSAVE_BATCH := 4
## One picture per block face. The last row and column are copies, so the
## unique texels are one shorter than the image on each axis.
const _TEX_SIZE := 64
const _PERIOD := 63

var _terrain: VoxelTerrain
var _viewer: VoxelViewer
var _player: Node
var _spawn_xz := Vector2.ZERO
var _full_view := 0
## Play distance on the surface. Starts at 16 m and grows only after the gate opens.
var _surface_view := _SPAWN_VIEW_VOXELS
var _gate_open := false
## The first process frame keeps the spawn distance. The square reach is the frame after.
var _held_spawn_frame := true
var _underground := false
var _spawn_locked := false
var _spawn_chunk := Vector2i.ZERO
var _spawn_local := Vector3.ZERO
var _chunk_origin := Vector2i.ZERO
var _gate_side := 0
var _gate_count := 0
var _gate_task_started := false
var _gate_list_installed := false
var _gate_walk: _GateWalk = null
var _chunk_listed: Array[bool] = []
var _chunk_total: Array[int] = []
var _chunk_meshed: Array[int] = []
var _probe_blocks: Array[Vector3i] = []
var _probe_cursor := 0
var _meshed := {}
var _meshed_count := 0
var _origin_chunk := {}
var _sim: Node
var _sim_ready := false
var _sky_rig: Node
var _dust_fog: Node
var _dust_fog_miss_logged := false
var _headless_map_skip_logged := false
var _autosave_wait := 0.0
var _autosave_writing := false

static var _face_textures: Dictionary = {}
## One warning per material when its painted png is missing. The flat stand-in is still cached.
static var _face_load_warned: Dictionary = {}

const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")
const _GameLog := preload("res://scripts/debug/game_log.gd")
const _LightShell := preload("res://scripts/world/light_shell.gd")
const _SessionCache := preload("res://scripts/world/session_cache.gd")
const _LoadingBar := preload("res://scripts/ui/loading_bar.gd")
const _TERRAIN_FACE_SHADER := preload("res://scripts/world/terrain_face.gdshader")
## Extra sun Lambert on sunlit ground. Ice is higher than regolith. Specular stays off.
const _SUN_BOOST_REGOLITH := 0.32
const _SUN_BOOST_ICE := 0.88
## One warning when the combined face shader cannot be attached.
static var _terrain_face_warned := false
## One face material per cube. Wash, light-cancel, and sun boost share that draw.
## The sky rig writes the daylight amount onto every face material.
static var _terrain_faces: Array[ShaderMaterial] = []
static var _terrain_wash_amount := 0.0

## The start square from start_square_chunks is on screen. Remembered blocks
## in that square are meshed.
signal load_gate_ready


## The terrain sizes its blocks when it enters the tree. This runs while the
## parent exists and is still outside the tree, so the 32 m edge is in place
## before any 16 m buffer is allocated. Assigning it later crashes.
func _notification(what: int) -> void:
	if what != NOTIFICATION_PARENTED:
		return
	var terrain := get_parent() as VoxelTerrain
	if terrain == null or terrain.is_inside_tree():
		return
	# Type channel is 16-bit before any block exists. A later change is too late.
	var format := VoxelFormat.new()
	format.set_channel_depth(VoxelBuffer.CHANNEL_TYPE, VoxelBuffer.DEPTH_16_BIT)
	terrain.format = format
	if int(terrain.mesh_block_size) != MESH_BLOCK_SIZE:
		terrain.mesh_block_size = MESH_BLOCK_SIZE


func _ready() -> void:
	var terrain := get_parent() as VoxelTerrain
	if terrain == null:
		push_error("TerrainSetup must be a child of VoxelTerrain.")
		return
	if not terrain.is_in_group(&"voxel_terrain"):
		terrain.add_to_group(&"voxel_terrain")

	var library := _build_library()
	var mesher := VoxelMesherBlocky.new()
	mesher.library = library
	mesher.occlusion_enabled = true

	var world_seed := _resolve_world_seed()
	var generator := _MoonGenerator.new()
	generator.set_world_seed(world_seed)
	terrain.mesher = mesher
	# A mine face points into the room. The shadow ray leaves that face, crosses
	# solid rock, and hits the outer face from the back. One-sided faces do not
	# cast from the back, so the room stays lit. Double-sided blocks that ray.
	terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	terrain.generate_collisions = true
	terrain.collision_layer = 1
	terrain.collision_mask = 1
	# Already 32 from the scene and from _notification before enter_tree.
	# Setting it again here rebuilds buffers the engine sized at 16 and crashes.
	if int(terrain.mesh_block_size) != MESH_BLOCK_SIZE:
		push_warning("VoxelTerrain entered the tree with a %d m mesh block. It has to be 32 m before enter, or the engine keeps 16 m buffers and crashes." % int(terrain.mesh_block_size))
		return
	var type_depth := -1
	if terrain.format != null:
		type_depth = int(terrain.format.get_channel_depth(VoxelBuffer.CHANNEL_TYPE))
	if type_depth != VoxelBuffer.DEPTH_16_BIT:
		_append_setup_log("Terrain setup failure: type channel depth is %d, not 16-bit, after the terrain entered the tree." % type_depth)
	# VoxelTerrain keeps an axis-aligned box. The horizontal axis is shrunk so a corner
	# of that reach stays inside Balance.chunk_sphere_radius. On the surface the vertical
	# half-extent is the sky cap. Underground it is the 112 m sphere. Digging down moves
	# the box, so far horizon chunks unload once their centers leave it. The full column
	# is not kept loaded.
	var axis := _box_axis_voxels(maxi(Balance.chunk_sphere_radius, MESH_BLOCK_SIZE))
	_full_view = axis
	_surface_view = mini(_SPAWN_VIEW_VOXELS, axis)
	_terrain = terrain
	terrain.max_view_distance = axis

	terrain.generator = generator
	_attach_light_shell(terrain)

	_player = _player_node()
	if _player != null and _player.has_method(&"set_world_ready"):
		_player.call(&"set_world_ready", false)
	var loading := _LoadingBar.new()
	loading.name = &"LoadingBar"
	add_child(loading)

	var camera := _player_camera()
	if camera == null:
		push_error("TerrainSetup could not find the player camera. Chunks will not load.")
		return
	# Head stays on the old eye point. CameraSocket sits a little toward -Z, and
	# VoxelTerrain floordiv would then drop the viewer into the previous mesh cell.
	var viewer_host := camera.get_parent() as Node3D
	if viewer_host == null:
		push_error("TerrainSetup could not find the player Head. Chunks will not load.")
		return
	var viewer := VoxelViewer.new()
	viewer.name = &"VoxelViewer"
	viewer.view_distance = _surface_view
	viewer.view_distance_vertical_ratio = _viewer_vertical_m(0.0) / float(maxi(_surface_view, 1))
	viewer.requires_visuals = true
	viewer.requires_collisions = true
	viewer_host.add_child(viewer)
	_viewer = viewer
	_publish_view_sphere(_shelter_amount())


## Quit. Set the flag before VoxelTerrain waits on its runner. No frame wait and no world walk.
func _exit_tree() -> void:
	_MoonGenerator.shutting_down = true
	_MoonGenerator.hand_off_ready_block(null)
	_MoonGenerator.wait_for_fills()


func _process(delta: float) -> void:
	var spike_t0 := Time.get_ticks_usec()
	# One finished buffer. A paste does not generate and does not wait on a worker.
	if _terrain != null:
		_MoonGenerator.hand_off_ready_block(_terrain)
	var pasted := _MoonGenerator.consume_pasted_ready_block()
	var shelter := _shelter_amount()
	if _viewer != null and not _gate_open:
		_apply_viewer(shelter, false)
		if _advance_gate():
			# The open frame is the 16 m play distance. Growth starts the frame after.
			_apply_viewer(shelter, false)
	else:
		_apply_viewer(shelter, true)
	_publish_view_sphere(shelter)
	var autosave := _pace_autosave(delta)
	_held_spawn_frame = false
	var terrain_ms := float(Time.get_ticks_usec() - spike_t0) / 1000.0
	var view := -1
	if _viewer != null:
		view = int(_viewer.view_distance)
	_FrameSpikeLog.record_terrain(terrain_ms, pasted, autosave, view)


## Viewer position, plus the shelter float EnvironmentSim already computed.
## Radius covers the vertical band. Horizontal is the current view distance,
## capped at the box axis from Balance.chunk_sphere_radius. Shelter >= 1
## publishes that same capped distance; the generator ignores the circle.
## This does not fill noise and does not paste.
func _publish_view_sphere(shelter: float) -> void:
	if _viewer == null:
		return
	var radius := maxf(float(_viewer.view_distance), _viewer_vertical_m(shelter))
	var horizontal := minf(float(_viewer.view_distance), float(_full_view))
	_MoonGenerator.set_view_sphere(_viewer.global_position, radius, horizontal)
	_MoonGenerator.set_shelter_amount(shelter)
	if _terrain != null:
		_MoonGenerator.schedule_entered_blocks(_terrain, 2)


## Every 300 seconds, write chunks that are not on disk yet. A handful per frame, then stop.
## True only on a frame that calls flush_active.
func _pace_autosave(delta: float) -> bool:
	if _autosave_writing:
		_SessionCache.flush_active(_AUTOSAVE_BATCH)
		if not _SessionCache.has_pending():
			_autosave_writing = false
			_autosave_wait = 0.0
		return true
	_autosave_wait += delta
	if _autosave_wait < _AUTOSAVE_SEC:
		return false
	_autosave_wait = 0.0
	if not _SessionCache.has_pending():
		return false
	_autosave_writing = true
	_SessionCache.flush_active(_AUTOSAVE_BATCH)
	if not _SessionCache.has_pending():
		_autosave_writing = false
	return true


func is_load_gate_ready() -> bool:
	return _gate_open


## Share of remembered probe blocks that are already meshed. One meshed block moves this above 0.
func load_progress() -> float:
	if _gate_open:
		return 1.0
	if _gate_count <= 0 or not _gate_list_installed:
		return 0.0
	var count := _probe_blocks.size()
	if count <= 0:
		return 0.0
	return float(_meshed_count) / float(count)


## Surface play distance, the closed-gate square, or the underground sphere.
## allow_growth is false on the frame the gate opens, so that frame stays at 16 m.
func _apply_viewer(shelter: float, allow_growth: bool) -> void:
	if _viewer == null:
		return
	_underground = shelter >= 1.0
	var distance := _SPAWN_VIEW_VOXELS
	if _underground:
		distance = _UNDERGROUND_RADIUS
	elif not _gate_open:
		if _held_spawn_frame:
			distance = mini(_SPAWN_VIEW_VOXELS, maxi(_full_view, 1))
		else:
			distance = mini(_square_reach(), maxi(_full_view, 1))
	else:
		if allow_growth and _surface_view < _full_view:
			_surface_view = mini(_surface_view + _VIEW_GROW_VOXELS, _full_view)
		distance = mini(_surface_view, maxi(_full_view, 1))
	distance = maxi(distance, 1)
	var ratio := _viewer_vertical_m(shelter) / float(distance)
	# The engine treats a write as a view change. Skip both when this frame's
	# distance and vertical ratio already match the viewer.
	if int(_viewer.view_distance) == distance and is_equal_approx(float(_viewer.view_distance_vertical_ratio), ratio):
		return
	if int(_viewer.view_distance) != distance:
		_viewer.view_distance = distance
	if not is_equal_approx(float(_viewer.view_distance_vertical_ratio), ratio):
		_viewer.view_distance_vertical_ratio = ratio


## True on the frame the gate opens. A few remembered blocks are probed, not the whole square.
func _advance_gate() -> bool:
	if _viewer == null or _terrain == null:
		return false
	if not _lock_spawn():
		return false
	_start_gate_list()
	_install_finished_list()
	_probe_gate()
	if not _gate_list_installed:
		return false
	if _probe_blocks.is_empty() or _meshed_count < _probe_blocks.size():
		return false
	# Spawn meshes stay the first wait. The world clock starts only after the
	# first loaded dust height map is installed, so the ease does not run while
	# overlay and motes are still hidden.
	if not _dust_map_allows_gate():
		return false
	_gate_open = true
	_surface_view = mini(_SPAWN_VIEW_VOXELS, maxi(_full_view, 1))
	if _player != null and is_instance_valid(_player) and _player.has_method(&"set_world_ready"):
		_player.call(&"set_world_ready", true)
	# Same moment the world is marked ready. Later frames do not enter this path.
	load_gate_ready.emit()
	return true


## Windowed play waits for the first loaded height map. Headless still opens
## when the overlay cannot be drawn, so --quit-after cannot hang on dust.
func _dust_map_allows_gate() -> bool:
	var fog := _dust_fog_node()
	if fog != null and fog.has_method(&"has_height_map") and bool(fog.call(&"has_height_map")):
		return true
	if _headless_skips_dust_draw(fog):
		if not _headless_map_skip_logged:
			_headless_map_skip_logged = true
			_append_setup_log(
				"Terrain setup: headless load gate opened without a dust height map because the overlay cannot be drawn headless."
			)
		return true
	if fog == null and not _dust_fog_miss_logged:
		_dust_fog_miss_logged = true
		_append_setup_log("Terrain setup surprise: DustFog is missing, so the load gate is still waiting for the first height map.")
	return false


func _headless_skips_dust_draw(fog: Node) -> bool:
	if OS.has_feature("headless") or DisplayServer.get_name() == "headless":
		if fog != null and fog.has_method(&"overlay_can_draw"):
			return not bool(fog.call(&"overlay_can_draw"))
		return true
	return false


func _dust_fog_node() -> Node:
	if is_instance_valid(_dust_fog) and _dust_fog.has_method(&"has_height_map"):
		return _dust_fog
	_dust_fog = null
	var sky := _sky_rig_node()
	if sky == null:
		return null
	var fog := sky.get_node_or_null(^"DustFog")
	if fog != null and fog.has_method(&"has_height_map"):
		_dust_fog = fog
	return _dust_fog


## Cached after the first find. The closed load gate asks every frame, so this
## does not search the sky group once the rig is known.
func _sky_rig_node() -> Node:
	if is_instance_valid(_sky_rig):
		return _sky_rig
	_sky_rig = null
	var tree := get_tree()
	if tree == null:
		return null
	_sky_rig = tree.get_first_node_in_group(&"sky_rig")
	return _sky_rig


func _lock_spawn() -> bool:
	if _spawn_locked:
		return true
	if _player == null or not is_instance_valid(_player):
		return false
	if not ("world_spawn_ready" in _player) or not bool(_player.get(&"world_spawn_ready")):
		return false
	if _viewer == null or _terrain == null:
		return false
	var body := _viewer.global_position
	var marked: Variant = _player.get(&"world_spawn")
	if marked is Vector3:
		body = marked
	var body_local := _terrain.to_local(body)
	_spawn_chunk = Vector2i(_voxel_to_block(floori(body_local.x)), _voxel_to_block(floori(body_local.z)))
	_spawn_local = _terrain.to_local(_viewer.global_position)
	_gate_side = _start_square_chunks()
	var half := _gate_side >> 1
	_chunk_origin = _spawn_chunk - Vector2i(half, half)
	_gate_count = _gate_side * _gate_side
	_chunk_listed.resize(_gate_count)
	_chunk_listed.fill(false)
	_chunk_total.resize(_gate_count)
	_chunk_total.fill(0)
	_chunk_meshed.resize(_gate_count)
	_chunk_meshed.fill(0)
	_spawn_locked = true
	return true


## Hands the square to one pool task. Returns immediately. Does not walk columns.
## If the pool runs the task on this caller, it is rejected and tried on a later frame.
func _start_gate_list() -> void:
	if _gate_task_started or _MoonGenerator.shutting_down:
		return
	if WorkerThreadPool.get_caller_task_id() != -1:
		return
	var generator := _surface_generator()
	if generator == null:
		return
	var walk := _GateWalk.new()
	_gate_walk = walk
	_gate_task_started = true
	WorkerThreadPool.add_task(
		Callable(walk, &"run").bind(
			generator,
			_gate_side,
			_chunk_origin,
			_spawn_chunk,
			_spawn_local,
			_gate_horizontal(),
			_sky_cap_block(),
			float(_UNDERGROUND_RADIUS),
			_SQUARE_CHUNK_M,
			MESH_BLOCK_SIZE
		),
		false,
		"Start square blocks"
	)
	walk.mutex.lock()
	var dropped := walk.finished and walk.rejected
	walk.mutex.unlock()
	if dropped:
		_gate_task_started = false
		_gate_walk = null


## Copies the block list only after the worker has stored it. Does not wait and does not sample.
func _install_finished_list() -> void:
	if _gate_list_installed or _gate_walk == null or _MoonGenerator.shutting_down:
		return
	var walk := _gate_walk
	walk.mutex.lock()
	var ready := walk.finished and not walk.rejected
	var blocks := walk.blocks
	var owners := walk.owners
	walk.mutex.unlock()
	if not ready:
		return
	# An empty list must not stick. The next frame starts the walk again.
	if blocks.is_empty():
		_gate_list_installed = false
		_gate_task_started = false
		_gate_walk = null
		return
	_gate_list_installed = true
	_probe_blocks = blocks
	var totals: Array[int] = []
	totals.resize(_gate_count)
	totals.fill(0)
	var count := mini(blocks.size(), owners.size())
	for i in count:
		var chunk := owners[i]
		if chunk < 0 or chunk >= _gate_count:
			continue
		_origin_chunk[blocks[i]] = chunk
		totals[chunk] = int(totals[chunk]) + 1
	for i in _gate_count:
		_chunk_total[i] = int(totals[i])
		_chunk_listed[i] = true


func _probe_gate() -> void:
	var count := _probe_blocks.size()
	if count == 0 or _terrain == null or not _terrain.has_method(&"is_area_meshed"):
		return
	# One voxel short of the next block, so the test does not require an unloaded neighbor.
	var extent := Vector3(MESH_BLOCK_SIZE, MESH_BLOCK_SIZE, MESH_BLOCK_SIZE) - Vector3.ONE
	var probes := _GATE_PROBES
	var attempts := 0
	while probes > 0 and attempts < count and _meshed_count < count:
		attempts += 1
		var origin := _probe_blocks[_probe_cursor]
		_probe_cursor = (_probe_cursor + 1) % count
		if _meshed.has(origin):
			continue
		probes -= 1
		var area := AABB(Vector3(origin), extent)
		if bool(_terrain.call(&"is_area_meshed", area)):
			_meshed[origin] = true
			_meshed_count += 1
			var chunk := int(_origin_chunk[origin])
			_chunk_meshed[chunk] = int(_chunk_meshed[chunk]) + 1


func _gate_horizontal() -> float:
	return float(mini(_square_reach(), maxi(_full_view, 1)))


## Far edge of the outer chunk when the body sits on the near edge of the spawn chunk.
func _square_reach() -> int:
	var side := _gate_side if _spawn_locked else _start_square_chunks()
	var half := side >> 1
	return maxi((half + 1) * _SQUARE_CHUNK_M, _SPAWN_VIEW_VOXELS)


func _start_square_chunks() -> int:
	var value: Variant = Balance.get(&"start_square_chunks")
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return 5
	return maxi(int(value), 1)


## Column depth, hill amplitude, tallest raised rim, and the margin. Same sum the generator publishes.
func _sky_cap_m() -> float:
	return (
		float(Balance.column_depth)
		+ float(Balance.hill_amplitude)
		+ float(Balance.crater_rim_height_max)
		+ _SKY_MARGIN_M
	)


## Surface half-extent is the sky cap. At full shelter the viewer is the 112 m sphere.
func _viewer_vertical_m(shelter: float) -> float:
	if shelter >= 1.0:
		return float(_UNDERGROUND_RADIUS)
	return _sky_cap_m()


func _sky_cap_block() -> int:
	return _voxel_to_block(floori(_sky_cap_m()))


func _surface_generator() -> Object:
	if _terrain == null or not _terrain.has_method(&"get_generator"):
		return null
	var generator: Variant = _terrain.call(&"get_generator")
	if generator is Object and (generator as Object).has_method(&"surface_height"):
		return generator
	return null


func _shelter_amount() -> float:
	var sim := _environment_sim()
	if sim == null:
		return 0.0
	return clampf(float(sim.call(&"shelter_amount")), 0.0, 1.0)


func _environment_sim() -> Node:
	if is_instance_valid(_sim) and _sim_ready:
		return _sim
	_sim = null
	_sim_ready = false
	var tree := get_tree()
	if tree == null:
		return null
	var found := tree.get_first_node_in_group(&"environment_sim")
	if found == null or not found.has_method(&"shelter_amount"):
		return null
	_sim = found
	_sim_ready = true
	return _sim


func _voxel_to_block(voxel: int) -> int:
	return int(floor(float(voxel) / float(_SQUARE_CHUNK_M)))


func _attach_light_shell(terrain: VoxelTerrain) -> void:
	# TerrainSetup._ready runs while VoxelTerrain is still entering the tree,
	# so a direct add_child on the parent is rejected. Defer past that setup.
	var shell := _LightShell.new()
	shell.name = &"LightShell"
	terrain.add_child.call_deferred(shell)


func _resolve_world_seed() -> int:
	# 0 means roll. The value stays on Balance so the HUD can show the world that was built.
	# config/game.cfg is left alone, so a 0 there still rolls on the next launch.
	var chosen := int(Balance.world_seed)
	if chosen != 0:
		return chosen
	chosen = int(randi())
	if chosen <= 0:
		chosen = 1
	Balance.world_seed = chosen
	return chosen


func _box_axis_voxels(sphere_radius: int) -> int:
	# ceildiv(distance, block size) blocks are loaded on each side of the viewer.
	# A corner of that cube is axis * sqrt(3) away, so the axis has to be smaller than the sphere.
	var blocks := int(floor(float(sphere_radius) / (float(MESH_BLOCK_SIZE) * sqrt(3.0))))
	blocks = maxi(blocks, 1)
	return blocks * MESH_BLOCK_SIZE


func _build_library() -> VoxelBlockyLibrary:
	_terrain_faces.clear()
	var library := VoxelBlockyLibrary.new()
	for id in MaterialDB.model_count():
		if id == 0:
			library.add_model(_make_air())
		elif MaterialDB.is_voxel(id):
			library.add_model(_make_cube(id))
		else:
			# A non-voxel id in this range keeps an empty model so a later voxel still lines up with its id.
			library.add_model(_make_air())
	library.bake()
	# Bake reads the models as they are. Keep air from occluding solid faces
	# even if a later bake resets the empty model's default.
	var air := library.get_model(0)
	if air != null:
		air.culls_neighbors = false
	return library


func _make_air() -> VoxelBlockyModelEmpty:
	var air := VoxelBlockyModelEmpty.new()
	# The empty model defaults to occluding neighbors, which would hide every
	# solid face that touches air.
	air.culls_neighbors = false
	air.collision_aabbs = []
	return air


func _make_cube(id: int) -> VoxelBlockyModelCube:
	var cube := VoxelBlockyModelCube.new()
	cube.culls_neighbors = true
	# The cube defaults to a 16x16 atlas, which would show one corner tile.
	# A 1x1 atlas draws this texture once across the face.
	cube.atlas_size_in_tiles = Vector2i.ONE
	var texture := face_texture(id)
	# One face draw: Lambert, wash, light-cancel, and sun boost share this material.
	# Specular stays disabled. Dust is not painted on the faces.
	var material := _make_terrain_face(texture, id)
	# Override 0 is the material for every face of a blocky cube.
	cube.set_material_override(0, material)
	if cube.get_collision_aabbs().is_empty():
		cube.collision_aabbs = [AABB(Vector3.ZERO, Vector3.ONE)]
	return cube


func _sun_surface_boost_amount(id: int) -> float:
	if id == MaterialDB.ID_ICE:
		return _SUN_BOOST_ICE
	if id == MaterialDB.ID_REGOLITH:
		return _SUN_BOOST_REGOLITH
	return 0.0


## One material for this cube. The sky rig writes the wash amount through set_terrain_wash.
func _make_terrain_face(texture: Texture2D, id: int) -> Material:
	if _TERRAIN_FACE_SHADER == null:
		_warn_terrain_face_once("Terrain face shader failed to load: terrain_face.gdshader is missing. Cubes draw Lambert only, without wash, light-cancel, or sun boost.")
		return _make_lambert_fallback(texture)
	var face := ShaderMaterial.new()
	face.shader = _TERRAIN_FACE_SHADER
	if face.shader == null:
		_warn_terrain_face_once("Terrain face material failed to load: terrain_face.gdshader did not attach. Cubes draw Lambert only, without wash, light-cancel, or sun boost.")
		return _make_lambert_fallback(texture)
	face.set_shader_parameter(&"albedo_texture", texture)
	face.set_shader_parameter(&"wash", _terrain_wash_amount)
	face.set_shader_parameter(&"sun_boost", _sun_surface_boost_amount(id))
	_terrain_faces.append(face)
	return face


## Lambert stand-in when the combined face shader cannot load. Specular stays off.
func _make_lambert_fallback(texture: Texture2D) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	# The texture already holds the material color, so a tint would shift fleck hue.
	material.albedo_color = Color.WHITE
	material.albedo_texture = texture
	# Same mipmapped face the shader path uses. Linear + mipmaps + anisotropic.
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.roughness = 0.96
	material.metallic = 0.0
	# Specular glints exaggerate voxel edge/corner light leaks underground.
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	# Lambert does not wrap past a cube corner. Shadow settings stay at engine defaults.
	material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	return material


## 0 is unwashed ground. Night and full shelter pass 0. The gas giant does not drive this.
func set_terrain_wash(amount: float) -> void:
	_terrain_wash_amount = clampf(amount, 0.0, 1.0)
	for face in _terrain_faces:
		if face == null:
			continue
		face.set_shader_parameter(&"wash", _terrain_wash_amount)


func _warn_terrain_face_once(message: String) -> void:
	if _terrain_face_warned:
		return
	_terrain_face_warned = true
	push_warning(message)
	_append_setup_log(message)


func _append_setup_log(message: String) -> void:
	_GameLog.append_line(message)


func _player_node() -> Node:
	var terrain := get_parent()
	if terrain == null:
		return null
	var world := terrain.get_parent()
	if world == null:
		return null
	return world.get_node_or_null(^"Player")


func _player_camera() -> Camera3D:
	var player := _player if _player != null else _player_node()
	if player == null:
		return null
	# The player script's @onready camera is not assigned until the player's
	# own _ready, which runs after this node.
	return player.get_node_or_null(^"Head/Camera3D") as Camera3D


## Albedo used on the voxel cube. The same texture the inventory icon samples. Null for air.
## The fifteen block materials load a painted png as one face and do not call _albedo_image.
## Mipmaps are generated once when this texture is first built, then cached.
static func face_texture(id: int) -> Texture2D:
	if id <= 0:
		return null
	if _face_textures.has(id):
		var cached: Variant = _face_textures[id]
		if cached is Texture2D:
			return cached
	var path := _voxel_art_path(id)
	var texture: Texture2D = _texture_from_voxel_png(id, path) if not path.is_empty() else null
	if texture == null:
		var image := _albedo_image(id)
		if image == null:
			return null
		texture = _face_texture_from_image(image, id)
	_face_textures[id] = texture
	return texture


## Painted cube faces. The png is used whole: no retile, no edge fill, no recolor.
static func _voxel_art_path(id: int) -> String:
	if MaterialDB.has_method(&"picture_path"):
		return str(MaterialDB.picture_path(id))
	return ""


static func _texture_from_voxel_png(id: int, path: String) -> Texture2D:
	if not FileAccess.file_exists(path):
		_warn_voxel_face(id, path, "the file is missing")
		return _flat_face(id)
	var image := Image.new()
	var err := image.load(path)
	if err != OK or image.get_width() < 1 or image.get_height() < 1:
		var reason := error_string(err) if err != OK else "the image is empty"
		_warn_voxel_face(id, path, reason)
		return _flat_face(id)
	return _face_texture_from_image(image, id)


static func _flat_face(id: int) -> Texture2D:
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(MaterialDB.color_of(id))
	return _face_texture_from_image(image, id)


## Mipmaps are built once here, when the face texture is first made. Later draws
## sample the cached texture. A failed generate keeps the full-size image.
static func _face_texture_from_image(image: Image, id: int) -> Texture2D:
	if image == null or image.is_empty():
		return null
	var mip_err := image.generate_mipmaps()
	if mip_err != OK:
		_GameLog.append_line(
			"Voxel face mipmaps failed: generate_mipmaps for face id %d (%s) returned %s. The full-size texture stays."
			% [id, MaterialDB.display_name(id), error_string(mip_err)]
		)
	return ImageTexture.create_from_image(image)


static func _warn_voxel_face(id: int, path: String, reason: String) -> void:
	if _face_load_warned.has(id):
		return
	_face_load_warned[id] = true
	push_warning(
		"Voxel face texture id %d (%s) could not load %s because %s. Using a 1x1 color so the block is not invisible."
		% [id, MaterialDB.display_name(id), path, reason]
	)


static func _albedo_image(id: int) -> Image:
	var base := MaterialDB.color_of(id)
	var image := Image.create(_TEX_SIZE, _TEX_SIZE, false, Image.FORMAT_RGBA8)
	image.fill(base)
	for y in _PERIOD:
		for x in _PERIOD:
			image.set_pixel(x, y, _texel(id, x, y, base))
	_force_tile_edges(image)
	return image


# Marks are drawn on a torus of (_TEX_SIZE - 1). The last column is then a copy
# of the first, and the last row a copy of the first, so the pixels that meet at
# a shared block edge are the same texels.
static func _force_tile_edges(image: Image) -> void:
	var width := image.get_width()
	var height := image.get_height()
	for y in height:
		image.set_pixel(width - 1, y, image.get_pixel(0, y))
	for x in width:
		image.set_pixel(x, height - 1, image.get_pixel(x, 0))


static func _texel(id: int, x: int, y: int, base: Color) -> Color:
	if id == MaterialDB.ID_REGOLITH:
		return _regolith(x, y, base)
	if id == MaterialDB.ID_BASALT:
		return _basalt(x, y, base)
	if id == MaterialDB.ID_ICE:
		return _ice(x, y, base)
	if _is_ore(id):
		return _ore(x, y, base, _fleck_color(id))
	return _grain(x, y, base, id)


static func _is_ore(id: int) -> bool:
	return (
		id == MaterialDB.ID_IRON
		or id == MaterialDB.ID_COPPER
		or id == MaterialDB.ID_GOLD
		or id == MaterialDB.ID_BAUXITE
		or id == MaterialDB.ID_NICKEL
		or id == MaterialDB.ID_ILMENITE
		or id == MaterialDB.ID_URANINITE
		or id == MaterialDB.ID_SILICA
	)


static func _fleck_color(id: int) -> Color:
	if id == MaterialDB.ID_IRON:
		return Color(0.46, 0.24, 0.10)
	if id == MaterialDB.ID_COPPER:
		return Color(0.95, 0.45, 0.08)
	if id == MaterialDB.ID_GOLD:
		return Color(1.0, 0.82, 0.15)
	if id == MaterialDB.ID_BAUXITE:
		return Color(0.78, 0.26, 0.18)
	if id == MaterialDB.ID_NICKEL:
		return Color(0.52, 0.74, 0.26)
	if id == MaterialDB.ID_ILMENITE:
		return Color(0.42, 0.55, 0.78)
	if id == MaterialDB.ID_URANINITE:
		return Color(0.32, 0.92, 0.22)
	return Color(0.97, 0.98, 1.0)


static func _regolith(x: int, y: int, base: Color) -> Color:
	var shade := lerpf(0.94, 1.05, _hash01(x, y, 2))
	for i in 18:
		var cx := int(_hash01(i, 0, 11) * float(_PERIOD))
		var cy := int(_hash01(i, 1, 11) * float(_PERIOD))
		var radius := lerpf(1.6, 3.3, _hash01(i, 2, 11))
		var dist := _torus_length(x, y, cx, cy)
		if dist < radius:
			var t := dist / radius
			shade = minf(shade, lerpf(0.46, 1.0, t * t))
	return _shade(base, shade)


static func _basalt(x: int, y: int, base: Color) -> Color:
	var shade := lerpf(0.94, 1.04, _hash01(x, y, 5))
	for i in 10:
		var cx := int(_hash01(i, 0, 17) * float(_PERIOD))
		var cy := int(_hash01(i, 1, 17) * float(_PERIOD))
		var angle := _hash01(i, 2, 17) * TAU
		var rx := lerpf(3.4, 5.6, _hash01(i, 3, 17))
		var ry := lerpf(0.8, 1.5, _hash01(i, 4, 17))
		var dx := float(_torus_signed(x, cx))
		var dy := float(_torus_signed(y, cy))
		var along := dx * cos(angle) + dy * sin(angle)
		var across := -dx * sin(angle) + dy * cos(angle)
		var ellipse := (along * along) / (rx * rx) + (across * across) / (ry * ry)
		if ellipse < 1.0:
			shade = minf(shade, lerpf(0.38, 1.0, ellipse))
	return _shade(base, shade)


static func _ice(x: int, y: int, base: Color) -> Color:
	var color := _shade(base, lerpf(0.97, 1.04, _hash01(x, y, 8)))
	var dist := 1000.0
	for i in 6:
		var ax := int(_hash01(i, 0, 31) * float(_PERIOD))
		var ay := int(_hash01(i, 1, 31) * float(_PERIOD))
		var angle := _hash01(i, 2, 31) * TAU
		var length := lerpf(16.0, 30.0, _hash01(i, 3, 31))
		var bx := ax + int(round(cos(angle) * length))
		var by := ay + int(round(sin(angle) * length))
		dist = minf(dist, _wrap_seg_dist(x, y, ax, ay, bx, by))
	if dist < 0.55:
		return Color(0.94, 0.98, 1.0)
	if dist < 1.05:
		return color.lerp(Color(0.38, 0.56, 0.74), 0.7)
	return color


static func _ore(x: int, y: int, base: Color, fleck: Color) -> Color:
	var color := _shade(base, lerpf(0.86, 1.05, _hash01(x, y, 21)))
	var amount := _fleck_amount(x, y)
	if amount <= 0.0:
		return color
	return color.lerp(fleck, amount * 0.9)


static func _grain(x: int, y: int, base: Color, id: int) -> Color:
	return _shade(base, lerpf(0.90, 1.08, _hash01(x, y, 60 + id)))


# Same fleck centers for every ore. Only the tint changes.
static func _fleck_amount(x: int, y: int) -> float:
	var best := 0.0
	for i in 16:
		var cx := int(_hash01(i, 0, 44) * float(_PERIOD))
		var cy := int(_hash01(i, 1, 44) * float(_PERIOD))
		var radius := lerpf(1.15, 2.2, _hash01(i, 2, 44))
		var dist := _torus_length(x, y, cx, cy)
		if dist < radius:
			best = maxf(best, 1.0 - dist / radius)
	return best


static func _shade(base: Color, factor: float) -> Color:
	return Color(base.r * factor, base.g * factor, base.b * factor, 1.0)


static func _torus_length(x: int, y: int, cx: int, cy: int) -> float:
	var dx := float(_torus_signed(x, cx))
	var dy := float(_torus_signed(y, cy))
	return sqrt(dx * dx + dy * dy)


static func _torus_signed(a: int, b: int) -> int:
	var delta := a - b
	var half := _PERIOD >> 1
	if delta > half:
		delta -= _PERIOD
	elif delta < -half:
		delta += _PERIOD
	return delta


static func _wrap_seg_dist(px: int, py: int, ax: int, ay: int, bx: int, by: int) -> float:
	var best := 1000.0
	for oy in [-_PERIOD, 0, _PERIOD]:
		for ox in [-_PERIOD, 0, _PERIOD]:
			best = minf(best, _seg_dist(float(px), float(py), float(ax + ox), float(ay + oy), float(bx + ox), float(by + oy)))
	return best


static func _seg_dist(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
	var abx := bx - ax
	var aby := by - ay
	var denom := abx * abx + aby * aby
	var t := 0.0
	if denom > 0.0001:
		t = clampf(((px - ax) * abx + (py - ay) * aby) / denom, 0.0, 1.0)
	var dx := ax + abx * t - px
	var dy := ay + aby * t - py
	return sqrt(dx * dx + dy * dy)


static func _hash01(x: int, y: int, salt: int) -> float:
	var n := x * 374761393 + y * 668265263 + salt * 1442695041
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(absi(n % 1000003)) / 1000002.0


## Start-square walk. RefCounted, not a node, so quitting can free TerrainSetup while this returns.
class _GateWalk extends RefCounted:
	const _Moon := preload("res://scripts/world/moon_generator.gd")
	var mutex := Mutex.new()
	var finished := false
	var rejected := false
	var blocks: Array[Vector3i] = []
	var owners: Array[int] = []

	func run(
		generator: Object,
		side: int,
		chunk_origin: Vector2i,
		spawn_chunk: Vector2i,
		spawn_local: Vector3,
		reach: float,
		cap_block: int,
		vertical_m: float,
		block_size: int,
		mesh_size: int
	) -> void:
		if _stop(generator):
			return
		var found_blocks: Array[Vector3i] = []
		var found_owners: Array[int] = []
		var seen := {}
		var columns := block_size * block_size
		var count := side * side
		for chunk in count:
			if _stop(generator):
				return
			var cx := chunk_origin.x + (chunk % side)
			var cz := chunk_origin.y + int(chunk / float(side))
			var deep := maxi(absi(cx - spawn_chunk.x), absi(cz - spawn_chunk.y)) <= 1
			var block_x := cx * block_size
			var block_z := cz * block_size
			var pending := {}
			for column in columns:
				if _stop(generator):
					return
				var x := block_x + (column % block_size)
				var z := block_z + int(column / float(block_size))
				_remember_column(
					generator,
					x,
					z,
					block_x,
					block_z,
					deep,
					spawn_local,
					reach,
					cap_block,
					vertical_m,
					block_size,
					mesh_size,
					pending
				)
			for key in pending.keys():
				var origin: Vector3i = key
				if seen.has(origin):
					continue
				seen[origin] = true
				found_blocks.append(origin)
				found_owners.append(chunk)
		mutex.lock()
		blocks = found_blocks
		owners = found_owners
		rejected = false
		finished = true
		mutex.unlock()

	func _stop(generator: Object) -> bool:
		if (
			_Moon.shutting_down
			or OS.get_thread_caller_id() == OS.get_main_thread_id()
			or not is_instance_valid(generator)
		):
			_finish(true)
			return true
		return false

	func _finish(did_reject: bool) -> void:
		mutex.lock()
		rejected = did_reject
		finished = true
		mutex.unlock()

	static func _mesh_origin(origin: Vector3i, mesh_size: int) -> Vector3i:
		return Vector3i(
			origin.x - posmod(origin.x, mesh_size),
			origin.y - posmod(origin.y, mesh_size),
			origin.z - posmod(origin.z, mesh_size)
		)

	func _remember_column(
		generator: Object,
		x: int,
		z: int,
		block_x: int,
		block_z: int,
		deep: bool,
		spawn_local: Vector3,
		reach: float,
		cap_block: int,
		vertical_m: float,
		block_size: int,
		mesh_size: int,
		pending: Dictionary
	) -> void:
		if _Moon.shutting_down or not is_instance_valid(generator):
			return
		var surface := int(generator.call(&"surface_height", x, z))
		var ground_block := int(floor(float(surface - 1) / float(block_size)))
		var low_block := ground_block
		if deep:
			low_block = int(floor(float(surface - int(vertical_m)) / float(block_size)))
		low_block = maxi(low_block, 0)
		var high_block := maxi(ground_block, cap_block)
		var half := float(block_size) * 0.5
		for by in range(low_block, high_block + 1):
			var origin := Vector3i(block_x, by * block_size, block_z)
			var center := Vector3(origin) + Vector3(half, half, half)
			if (
				absf(center.x - spawn_local.x) <= reach
				and absf(center.z - spawn_local.z) <= reach
				and absf(center.y - spawn_local.y) <= vertical_m
			):
				pending[_mesh_origin(origin, mesh_size)] = true
