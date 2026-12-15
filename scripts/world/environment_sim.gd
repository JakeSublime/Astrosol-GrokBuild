extends Node
## Radiation and temperature from the sky rig, the player, and nearby voxels.

const BACKGROUND := 0.02
const SUN_RAD_MAX := 0.70
const GIANT_RAD_MAX := 0.25
const FIELD_MAX := 1.2
const URANINITE_ID := 8
const AIR_ID := 0
const ORE_RADIUS := 6
const ORE_PER_BLOCK := 0.08
const ORE_CAP := 0.5
const SAMPLE_INTERVAL := 0.5
const NIGHT_C := -40.0
const DAY_C := 35.0
const SHELTER_C := -5.0
const SHELTER_PULL := 0.85
const HEAD_FALLBACK := 1.7

var _ore_spike: float = 0.0
var _sample_wait: float = 0.0
var _sky: Node
var _player: Node3D
var _terrain: Node

func _ready() -> void:
	add_to_group(&"environment_sim")
	call_deferred("_refresh_ore")

func _process(delta: float) -> void:
	_sample_wait += delta
	if _sample_wait < SAMPLE_INTERVAL:
		return
	_sample_wait = 0.0
	_refresh_ore()

func radiation_field() -> float:
	var field := BACKGROUND
	field += _body_radiation(_sky_float(&"sun_elevation_degrees"), SUN_RAD_MAX)
	field += _body_radiation(_sky_float(&"gas_giant_elevation_degrees"), GIANT_RAD_MAX)
	field += _ore_spike
	return clampf(field, 0.0, FIELD_MAX)

func temperature_target() -> float:
	var elev := _sky_float(&"sun_elevation_degrees")
	var blend := clampf(elev, 0.0, 90.0) / 90.0
	var temp := lerpf(NIGHT_C, DAY_C, blend)
	if underground():
		temp = lerpf(temp, SHELTER_C, SHELTER_PULL)
	return temp

func underground() -> bool:
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		return false
	var terrain := _terrain_node()
	var head := _head_world(player)
	head.y -= 0.05
	var above := _world_to_voxel(terrain, head) + Vector3i.UP
	return tool.get_voxel(above) != AIR_ID

func _refresh_ore() -> void:
	_ore_spike = _measure_ore_spike()

func _body_radiation(elevation_deg: float, maximum: float) -> float:
	if elevation_deg <= 0.0:
		return 0.0
	var clamped := clampf(elevation_deg, 0.0, 90.0)
	return maximum * sin(deg_to_rad(clamped))

func _measure_ore_spike() -> float:
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		return 0.0
	var origin := _world_to_voxel(_terrain_node(), player.global_position)
	var radius_sq := ORE_RADIUS * ORE_RADIUS
	var spike := 0.0
	for y in range(-ORE_RADIUS, ORE_RADIUS + 1):
		for x in range(-ORE_RADIUS, ORE_RADIUS + 1):
			for z in range(-ORE_RADIUS, ORE_RADIUS + 1):
				if x * x + y * y + z * z > radius_sq:
					continue
				var id := tool.get_voxel(origin + Vector3i(x, y, z))
				if id != URANINITE_ID:
					continue
				spike += ORE_PER_BLOCK
				if spike >= ORE_CAP:
					return ORE_CAP
	return spike

func _head_world(body: Node3D) -> Vector3:
	var top_y := body.global_position.y + HEAD_FALLBACK
	for child in body.get_children():
		top_y = maxf(top_y, _shape_top_y(child))
		for grandchild in child.get_children():
			top_y = maxf(top_y, _shape_top_y(grandchild))
	return Vector3(body.global_position.x, top_y, body.global_position.z)

func _shape_top_y(node: Node) -> float:
	var col := node as CollisionShape3D
	if col == null or col.disabled or col.shape == null:
		return -INF
	var shape_top := col.global_position.y
	var shape := col.shape
	if shape is CapsuleShape3D:
		# Godot 4 height includes both hemispheres.
		var capsule := shape as CapsuleShape3D
		shape_top += capsule.height * 0.5
	elif shape is CylinderShape3D:
		var cylinder := shape as CylinderShape3D
		shape_top += cylinder.height * 0.5
	elif shape is BoxShape3D:
		var box := shape as BoxShape3D
		shape_top += box.size.y * 0.5
	elif shape is SphereShape3D:
		var sphere := shape as SphereShape3D
		shape_top += sphere.radius
	else:
		shape_top += 0.9
	return shape_top

func _world_to_voxel(terrain: Node, world: Vector3) -> Vector3i:
	var local := world
	var spatial := terrain as Node3D
	if spatial != null:
		local = spatial.to_local(world)
	return Vector3i(floori(local.x), floori(local.y), floori(local.z))

func _voxel_tool() -> VoxelTool:
	var terrain := _terrain_node()
	if terrain == null or not terrain.has_method(&"get_voxel_tool"):
		return null
	var tool := terrain.call(&"get_voxel_tool") as VoxelTool
	if tool == null:
		return null
	tool.channel = VoxelBuffer.CHANNEL_TYPE
	return tool

func _sky_float(method_name: StringName) -> float:
	var sky := _sky_rig()
	if sky == null or not sky.has_method(method_name):
		return 0.0
	return float(sky.call(method_name))

func _sky_rig() -> Node:
	if is_instance_valid(_sky) and _sky.is_in_group(&"sky_rig"):
		return _sky
	_sky = _first_in_group(&"sky_rig")
	return _sky

func _player_body() -> Node3D:
	if is_instance_valid(_player) and _player.is_in_group(&"player"):
		return _player
	_player = _first_in_group(&"player") as Node3D
	return _player

func _terrain_node() -> Node:
	if is_instance_valid(_terrain) and _terrain.is_in_group(&"voxel_terrain"):
		return _terrain
	_terrain = _first_in_group(&"voxel_terrain")
	return _terrain

func _first_in_group(group_name: StringName) -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group(group_name)
