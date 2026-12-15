extends Node
## Configures the parent VoxelTerrain and parents a VoxelViewer to the player camera.
## Must be a child of VoxelTerrain and earlier in the tree than the player, so the
## generator exists before the player tries to spawn.

const VIEW_DISTANCE := 64
const MAX_VIEW_DISTANCE := 80
const MESH_BLOCK_SIZE := 16
const MATERIAL_COUNT := 13

const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")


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

	terrain.generator = _MoonGenerator.new()
	terrain.mesher = mesher
	# Block meshes have to cast shadows or directional light passes through them.
	terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	terrain.generate_collisions = true
	terrain.collision_layer = 1
	terrain.collision_mask = 1
	terrain.mesh_block_size = MESH_BLOCK_SIZE
	terrain.max_view_distance = MAX_VIEW_DISTANCE

	var camera := _player_camera()
	if camera == null:
		push_error("TerrainSetup could not find the player camera. Chunks will not load.")
		return
	var viewer := VoxelViewer.new()
	viewer.name = &"VoxelViewer"
	viewer.view_distance = VIEW_DISTANCE
	viewer.requires_visuals = true
	viewer.requires_collisions = true
	camera.add_child(viewer)


func _build_library() -> VoxelBlockyLibrary:
	var library := VoxelBlockyLibrary.new()
	for id in MATERIAL_COUNT:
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
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.albedo_color = MaterialDB.color_of(id)
	material.roughness = 0.96
	material.metallic = 0.0
	cube.set_material_override(0, material)
	if cube.get_collision_aabbs().is_empty():
		cube.collision_aabbs = [AABB(Vector3.ZERO, Vector3.ONE)]
	return cube


func _player_camera() -> Camera3D:
	var world := get_parent().get_parent()
	if world == null:
		return null
	var player := world.get_node_or_null(^"Player")
	if player == null:
		return null
	# The player script's @onready camera is not assigned until the player's
	# own _ready, which runs after this node.
	return player.get_node_or_null(^"Head/Camera3D") as Camera3D
