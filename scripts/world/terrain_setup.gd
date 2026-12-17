extends Node
## Configures the parent VoxelTerrain and parents a VoxelViewer to the player camera.
## Must be a child of VoxelTerrain and earlier in the tree than the player, so the
## generator exists before the player tries to spawn.

const MESH_BLOCK_SIZE := 16
## Spawn view is 16 voxels. That radius does not load a block on every side of the camera.
const _SPAWN_VIEW_VOXELS := MESH_BLOCK_SIZE
## A few meters per frame after the spawn ring exists. Not a jump to the full radius.
const _VIEW_GROW_VOXELS := 4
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
var _lod: Node
var _spawn_xz := Vector2.ZERO
var _full_view := 0
var _spawn_unlocked := false
var _load_gate_open := false
var _autosave_wait := 0.0
var _autosave_writing := false
## Block origins in the start disk. Rebuilt when the viewer moves. Probes are cached.
var _live_blocks: Array[Vector3i] = []
var _live_meshed := {}
var _live_probe := 0
var _live_key := ""
var _live_probes_left := 0
var _live_probe_frame := -1
## Spawn-ring block origins. Probed a few per frame until every one is meshed.
var _ring_blocks: Array[Vector3i] = []
var _ring_meshed := {}
var _ring_probe := 0
var _ring_key := ""
## A few is_area_meshed calls per frame. The full box used to run on one frame.
const _LIVE_PROBES_PER_FRAME := 8
const _RING_PROBES_PER_FRAME := 4

static var _face_textures: Dictionary = {}

const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")
const _LightShell := preload("res://scripts/world/light_shell.gd")
const _LodTerrain := preload("res://scripts/world/lod_terrain.gd")
const _SessionCache := preload("res://scripts/world/session_cache.gd")
const _BLOCK_FACE_SHADER := preload("res://scripts/world/block_face.gdshader")

## The 12-chunk start disk is on screen. Live blocks in that disk and in the
## live reach are meshed, and the LOD cells in that disk are attached.
signal load_gate_ready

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
	terrain.mesh_block_size = MESH_BLOCK_SIZE
	# VoxelTerrain keeps an axis-aligned box (horizontal, vertical, horizontal), not a sphere.
	# Both axes use the same distance. That distance is shrunk so a corner of the box stays
	# inside Balance.chunk_sphere_radius. Digging down moves the box, so far horizon chunks
	# unload once their centers leave it. The full column is not kept loaded.
	var axis := _box_axis_voxels(maxi(Balance.chunk_sphere_radius, MESH_BLOCK_SIZE))
	_full_view = axis
	_terrain = terrain
	terrain.max_view_distance = axis

	terrain.generator = generator
	_attach_light_shell(terrain)

	_player = _player_node()
	if _player != null and _player.has_method(&"set_world_ready"):
		_player.call(&"set_world_ready", false)
	_attach_lod(terrain, generator)

	var camera := _player_camera()
	if camera == null:
		push_error("TerrainSetup could not find the player camera. Chunks will not load.")
		return
	var viewer := VoxelViewer.new()
	viewer.name = &"VoxelViewer"
	viewer.view_distance = mini(_SPAWN_VIEW_VOXELS, axis)
	viewer.view_distance_vertical_ratio = 1.0
	viewer.requires_visuals = true
	viewer.requires_collisions = true
	camera.add_child(viewer)
	_viewer = viewer
	_publish_view_sphere()


func _process(delta: float) -> void:
	# One finished buffer, then more fills. A paste does not stop fills already running.
	if _terrain != null:
		_MoonGenerator.hand_off_ready_block(_terrain)
	_publish_view_sphere()
	_pace_autosave(delta)
	_pace_spawn_view()


## Current viewer position and view_distance. Entered blocks are queued to a worker.
## This does not fill noise and does not paste.
func _publish_view_sphere() -> void:
	if _viewer == null:
		return
	_MoonGenerator.set_view_sphere(_viewer.global_position, float(_viewer.view_distance))
	if _terrain != null:
		_MoonGenerator.schedule_entered_blocks(_terrain, 2)


## Every 300 seconds, write chunks that are not on disk yet. A handful per frame, then stop.
func _pace_autosave(delta: float) -> void:
	if _autosave_writing:
		_SessionCache.flush_active(_AUTOSAVE_BATCH)
		if not _SessionCache.has_pending():
			_autosave_writing = false
			_autosave_wait = 0.0
		return
	_autosave_wait += delta
	if _autosave_wait < _AUTOSAVE_SEC:
		return
	_autosave_wait = 0.0
	if not _SessionCache.has_pending():
		return
	_autosave_writing = true
	_SessionCache.flush_active(_AUTOSAVE_BATCH)
	if not _SessionCache.has_pending():
		_autosave_writing = false


## Grow view_distance toward the play radius after the spawn ring is meshed.
## The load gate stays shut until the 12-chunk start disk is rendered.
func _pace_spawn_view() -> void:
	if _viewer == null:
		return
	if not _spawn_unlocked:
		if not _spawn_ring_ready():
			return
		_spawn_unlocked = true
	if _viewer.view_distance < _full_view:
		_viewer.view_distance = mini(_viewer.view_distance + _VIEW_GROW_VOXELS, _full_view)
	_try_open_load_gate()


func is_load_gate_ready() -> bool:
	return _load_gate_open


## Share of the 12-chunk start disk that is already on screen.
## 0 before any of it is ready, 1 when that disk is rendered and the gate can open.
func load_progress() -> float:
	if _load_gate_open:
		return 1.0
	if _viewer == null or _terrain == null:
		return 0.0
	var done := 0
	var total := 0
	var live := _count_start_live()
	done += live.x
	total += live.y
	var lod_counts := _lod_start_counts()
	done += lod_counts.x
	total += lod_counts.y
	if total <= 0:
		return 0.0
	if done >= total:
		return 1.0
	return float(done) / float(total)


func _try_open_load_gate() -> void:
	if _load_gate_open or not _spawn_unlocked:
		return
	if load_progress() < 1.0:
		return
	_load_gate_open = true
	if _lod != null and is_instance_valid(_lod) and _lod.has_method(&"set_gate_open"):
		_lod.call(&"set_gate_open")
	if _player != null and is_instance_valid(_player) and _player.has_method(&"set_world_ready"):
		_player.call(&"set_world_ready", true)
	load_gate_ready.emit()


func _start_disk_chunks() -> int:
	if "lod_preload_chunks" in Balance:
		return maxi(int(Balance.lod_preload_chunks), 0)
	return 12


## Live 16 m blocks whose centers sit in the start disk and in the full live reach.
## x is how many of those are meshed. y is how many belong in the set.
## The set is remembered. One frame asks is_area_meshed for a handful of blocks
## that are already inside the viewer, and never while a LOD sample is running.
func _count_start_live() -> Vector2i:
	if _terrain == null or _viewer == null:
		return Vector2i(0, 0)
	if not _terrain.has_method(&"is_area_meshed"):
		return Vector2i(0, 0)
	_rebuild_live_blocks()
	_probe_live_blocks()
	var done := 0
	for origin in _live_blocks:
		if _live_meshed.has(origin):
			done += 1
	return Vector2i(done, _live_blocks.size())


func _lod_is_sampling() -> bool:
	if _lod == null or not is_instance_valid(_lod) or not _lod.is_inside_tree():
		return false
	if not _lod.has_method(&"is_sampling"):
		return false
	return bool(_lod.call(&"is_sampling"))


func _rebuild_live_blocks() -> void:
	var reach := float(_full_view)
	if reach <= 0.0:
		_live_blocks = []
		_live_meshed = {}
		_live_key = ""
		return
	var local := _terrain.to_local(_viewer.global_position)
	var key := "%d,%d,%d,%d" % [
		_voxel_to_block(floori(local.x)),
		_voxel_to_block(floori(local.y)),
		_voxel_to_block(floori(local.z)),
		_full_view,
	]
	if key == _live_key:
		return
	var vertical := reach * float(_viewer.view_distance_vertical_ratio)
	var disk := float(_start_disk_chunks() * MESH_BLOCK_SIZE)
	var disk2 := disk * disk
	var reach2 := reach * reach
	var min_voxel := Vector3i(floori(local.x - reach), floori(local.y - vertical), floori(local.z - reach))
	var max_voxel := Vector3i(floori(local.x + reach), floori(local.y + vertical), floori(local.z + reach))
	var block_min := Vector3i(_voxel_to_block(min_voxel.x), _voxel_to_block(min_voxel.y), _voxel_to_block(min_voxel.z))
	var block_max := Vector3i(_voxel_to_block(max_voxel.x), _voxel_to_block(max_voxel.y), _voxel_to_block(max_voxel.z))
	var next: Array[Vector3i] = []
	if block_max.x > block_min.x and block_max.y > block_min.y and block_max.z > block_min.z:
		var half := float(MESH_BLOCK_SIZE) * 0.5
		for bz in range(block_min.z, block_max.z):
			for by in range(block_min.y, block_max.y):
				for bx in range(block_min.x, block_max.x):
					var origin := Vector3i(bx, by, bz) * MESH_BLOCK_SIZE
					var mid := Vector3(origin) + Vector3(half, half, half)
					var sx := mid.x - _spawn_xz.x
					var sz := mid.z - _spawn_xz.y
					if sx * sx + sz * sz > disk2:
						continue
					var lx := mid.x - local.x
					var ly := mid.y - local.y
					var lz := mid.z - local.z
					if lx * lx + lz * lz > reach2:
						continue
					if absf(ly) > vertical:
						continue
					next.append(origin)
	var keep := {}
	for origin in next:
		if _live_meshed.has(origin):
			keep[origin] = true
	_live_blocks = next
	_live_meshed = keep
	_live_probe = 0
	_live_key = key


func _probe_live_blocks() -> void:
	var frame := Engine.get_process_frames()
	if frame != _live_probe_frame:
		_live_probe_frame = frame
		_live_probes_left = _LIVE_PROBES_PER_FRAME
	if _live_probes_left <= 0 or _live_blocks.is_empty():
		return
	if _lod_is_sampling():
		return
	var extent := Vector3(MESH_BLOCK_SIZE, MESH_BLOCK_SIZE, MESH_BLOCK_SIZE) - Vector3.ONE
	var n := _live_blocks.size()
	var attempts := 0
	while _live_probes_left > 0 and attempts < n:
		attempts += 1
		var origin: Vector3i = _live_blocks[_live_probe % n]
		_live_probe = (_live_probe + 1) % n
		if _live_meshed.has(origin):
			continue
		if not _MoonGenerator.block_in_view_sphere(origin, MESH_BLOCK_SIZE):
			continue
		_live_probes_left -= 1
		var area := AABB(Vector3(origin), extent)
		if bool(_terrain.call(&"is_area_meshed", area)):
			_live_meshed[origin] = true


func _lod_start_counts() -> Vector2i:
	if _lod == null or not is_instance_valid(_lod) or not _lod.is_inside_tree():
		return Vector2i(0, 1)
	if not _lod.has_method(&"start_disk_counts"):
		return Vector2i(0, 1)
	var counts: Variant = _lod.call(&"start_disk_counts")
	if counts is Vector2i:
		return counts
	return Vector2i(0, 1)


func _attach_lod(terrain: VoxelTerrain, generator: Object) -> void:
	var world := terrain.get_parent()
	if world == null:
		return
	var lod := _LodTerrain.new()
	lod.name = &"LodTerrain"
	var spawn := Vector2.ZERO
	if _player is Node3D:
		var local := terrain.to_local((_player as Node3D).global_position)
		spawn = Vector2(local.x, local.z)
	_spawn_xz = spawn
	lod.configure(generator, spawn, terrain)
	_lod = lod
	# World is still entering the tree here, so a direct add_child is rejected.
	world.add_child.call_deferred(lod)


## Blocks of the viewer box whose centers pass the play test (horizontal radius and vertical band).
## is_area_meshed does not generate. Diagonal corners and blocks outside that band are left out.
## A few blocks per frame. The whole box used to wait on one frame.
func _spawn_ring_ready() -> bool:
	if _terrain == null or _viewer == null:
		return false
	# The 1 m sample holds the generator. is_area_meshed waits on that same
	# terrain lock, so the frame never returns. Ask again once the sample is done.
	if _lod_is_sampling():
		return false
	if _player == null or not is_instance_valid(_player):
		return false
	if not ("world_spawn_ready" in _player) or not bool(_player.get(&"world_spawn_ready")):
		return false
	if not _terrain.has_method(&"is_area_meshed"):
		return false
	_rebuild_ring_blocks()
	_probe_ring_blocks()
	if _ring_blocks.is_empty():
		return false
	for origin in _ring_blocks:
		if not _ring_meshed.has(origin):
			return false
	return true


func _rebuild_ring_blocks() -> void:
	var local := _terrain.to_local(_viewer.global_position)
	var reach := float(_viewer.view_distance)
	var vertical := reach * float(_viewer.view_distance_vertical_ratio)
	var key := "%d,%d,%d,%d" % [
		_voxel_to_block(floori(local.x)),
		_voxel_to_block(floori(local.y)),
		_voxel_to_block(floori(local.z)),
		int(reach),
	]
	if key == _ring_key:
		return
	var min_voxel := Vector3i(floori(local.x - reach), floori(local.y - vertical), floori(local.z - reach))
	var max_voxel := Vector3i(floori(local.x + reach), floori(local.y + vertical), floori(local.z + reach))
	var block_min := Vector3i(_voxel_to_block(min_voxel.x), _voxel_to_block(min_voxel.y), _voxel_to_block(min_voxel.z))
	var block_max := Vector3i(_voxel_to_block(max_voxel.x), _voxel_to_block(max_voxel.y), _voxel_to_block(max_voxel.z))
	var next: Array[Vector3i] = []
	if block_max.x > block_min.x and block_max.y > block_min.y and block_max.z > block_min.z:
		for bz in range(block_min.z, block_max.z):
			for by in range(block_min.y, block_max.y):
				for bx in range(block_min.x, block_max.x):
					var origin := Vector3i(bx, by, bz) * MESH_BLOCK_SIZE
					if not _MoonGenerator.block_in_view_sphere(origin, MESH_BLOCK_SIZE):
						continue
					next.append(origin)
	var keep := {}
	for origin in next:
		if _ring_meshed.has(origin):
			keep[origin] = true
	_ring_blocks = next
	_ring_meshed = keep
	_ring_probe = 0
	_ring_key = key


func _probe_ring_blocks() -> void:
	if _ring_blocks.is_empty():
		return
	# One voxel short of the next block, so the test does not require a neighbor that stays unloaded.
	var extent := Vector3(MESH_BLOCK_SIZE, MESH_BLOCK_SIZE, MESH_BLOCK_SIZE) - Vector3.ONE
	var n := _ring_blocks.size()
	var probes := _RING_PROBES_PER_FRAME
	var attempts := 0
	while probes > 0 and attempts < n:
		attempts += 1
		var origin: Vector3i = _ring_blocks[_ring_probe % n]
		_ring_probe = (_ring_probe + 1) % n
		if _ring_meshed.has(origin):
			continue
		probes -= 1
		var area := AABB(Vector3(origin), extent)
		if bool(_terrain.call(&"is_area_meshed", area)):
			_ring_meshed[origin] = true


func _voxel_to_block(voxel: int) -> int:
	return int(floor(float(voxel) / float(MESH_BLOCK_SIZE)))


func _attach_light_shell(terrain: VoxelTerrain) -> void:
	# TerrainSetup._ready runs while VoxelTerrain is still entering the tree,
	# so a direct add_child on the parent is rejected. Defer past that setup.
	var shell := _LightShell.new()
	shell.name = &"LightShell"
	terrain.add_child.call_deferred(shell)


func _resolve_world_seed() -> int:
	# 0 means roll. The value stays on Balance so the HUD can show the world that was built.
	# balance.cfg is left alone, so a 0 there still rolls on the next launch.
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
	var library := VoxelBlockyLibrary.new()
	for id in MaterialDB.model_count():
		if id == 0:
			library.add_model(_make_air())
		else:
			library.add_model(_make_cube(id))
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
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	# The texture already holds the material color, so a tint would shift fleck hue.
	material.albedo_color = Color.WHITE
	material.albedo_texture = texture
	material.roughness = 0.96
	material.metallic = 0.0
	# Specular glints exaggerate voxel edge/corner light leaks underground.
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	# Lambert does not wrap past a cube corner. Shadow settings stay at engine defaults.
	material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	var grazing := ShaderMaterial.new()
	grazing.shader = _BLOCK_FACE_SHADER
	grazing.set_shader_parameter(&"albedo_texture", texture)
	material.next_pass = grazing
	# Override 0 is the material for every face of a blocky cube.
	cube.set_material_override(0, material)
	if cube.get_collision_aabbs().is_empty():
		cube.collision_aabbs = [AABB(Vector3.ZERO, Vector3.ONE)]
	return cube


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
static func face_texture(id: int) -> Texture2D:
	if id <= 0:
		return null
	if _face_textures.has(id):
		var cached: Variant = _face_textures[id]
		if cached is Texture2D:
			return cached
	var image := _albedo_image(id)
	if image == null:
		return null
	var texture := ImageTexture.create_from_image(image)
	_face_textures[id] = texture
	return texture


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
