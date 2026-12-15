extends Node
## Radiation rate and air temperature from the sky rig, the body, and nearby voxels.
## Sky occlusion is two cached rays. Uraninite is the only source that ignores the sky.

const SUN_RADS := 7.0
const GIANT_RADS := 2.3
const HORIZON_CLEAR_DEG := 8.0
const URANINITE_ID := 8
const AIR_ID := 0
const ORE_RADIUS := 6
const ORE_PER_BLOCK := 0.4
const ORE_CAP := 2.0
const OCCLUSION_DISTANCE := 64.0
const SAMPLE_INTERVAL := 0.25
const NIGHT_C := -80.0
const SUNLIT_C := 70.0
const GIANT_HEAT_C := 12.0
const REGULATED_C := 5.0
const BURY_BLOCKS := 6.0
const ALTITUDE_BLOCKS := 20.0
const ALTITUDE_FLOOR_C := -110.0
const FEET_FALLBACK := 0.9

var _ore_spike: float = 0.0
var _sun_blocked: bool = false
var _giant_blocked: bool = false
var _sample_wait: float = 0.0
var _sky: Node
var _player: Node3D
var _terrain: Node

func _ready() -> void:
	add_to_group(&"environment_sim")
	call_deferred("_refresh_samples")

func _process(delta: float) -> void:
	_sample_wait += delta
	if _sample_wait < SAMPLE_INTERVAL:
		return
	_sample_wait = 0.0
	_refresh_samples()

func rads_per_sec() -> float:
	return SUN_RADS * _sun_gain() + GIANT_RADS * _giant_gain() + _ore_spike

func radiation_field() -> float:
	return rads_per_sec()

func exposure_celsius() -> float:
	var exposure := lerpf(NIGHT_C, SUNLIT_C, _sun_gain()) + GIANT_HEAT_C * _giant_gain()
	var player := _player_body()
	if player == null:
		return exposure
	var local := _terrain_local(_feet_world(player))
	var above := local.y - _surface_y(local)
	if above >= 0.0:
		var climb := smoothstep(0.0, ALTITUDE_BLOCKS, above)
		return lerpf(exposure, ALTITUDE_FLOOR_C, climb)
	var bury := clampf(-above / BURY_BLOCKS, 0.0, 1.0)
	return lerpf(exposure, REGULATED_C, bury)

func temperature_target() -> float:
	return exposure_celsius()

func underground() -> bool:
	var player := _player_body()
	if player == null:
		return false
	var local := _terrain_local(_feet_world(player))
	return local.y < _surface_y(local) - 0.05

func _refresh_samples() -> void:
	_refresh_occlusion()
	_ore_spike = _measure_ore_spike()

func _refresh_occlusion() -> void:
	_sun_blocked = _ray_hits_solid(_body_direction(&"sun_direction", &"sun_elevation_degrees"))
	_giant_blocked = _ray_hits_solid(_body_direction(&"gas_giant_direction", &"gas_giant_elevation_degrees"))

func _sun_gain() -> float:
	if _sun_blocked:
		return 0.0
	return _horizon_factor(_sky_float(&"sun_elevation_degrees"))

func _giant_gain() -> float:
	if _giant_blocked:
		return 0.0
	return _horizon_factor(_sky_float(&"gas_giant_elevation_degrees"))

func _horizon_factor(elevation_deg: float) -> float:
	if elevation_deg <= 0.0:
		return 0.0
	if elevation_deg >= HORIZON_CLEAR_DEG:
		return 1.0
	return smoothstep(0.0, HORIZON_CLEAR_DEG, elevation_deg)

func _ray_hits_solid(direction: Vector3) -> bool:
	if direction.length_squared() < 0.000001:
		return false
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		return false
	var hit: VoxelRaycastResult = tool.raycast(_chest_world(player), direction.normalized(), OCCLUSION_DISTANCE)
	if hit == null:
		return false
	return int(tool.get_voxel(hit.position)) != AIR_ID

func _measure_ore_spike() -> float:
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		return 0.0
	var origin := _world_to_voxel(_terrain_node(), _chest_world(player))
	var radius_sq := ORE_RADIUS * ORE_RADIUS
	var spike := 0.0
	for y in range(-ORE_RADIUS, ORE_RADIUS + 1):
		for x in range(-ORE_RADIUS, ORE_RADIUS + 1):
			for z in range(-ORE_RADIUS, ORE_RADIUS + 1):
				if x * x + y * y + z * z > radius_sq:
					continue
				if int(tool.get_voxel(origin + Vector3i(x, y, z))) != URANINITE_ID:
					continue
				spike += ORE_PER_BLOCK
				if spike >= ORE_CAP:
					return ORE_CAP
	return spike

func _body_direction(direction_method: StringName, elevation_method: StringName) -> Vector3:
	var sky := _sky_rig()
	if sky != null and sky.has_method(direction_method):
		var value: Variant = sky.call(direction_method)
		if value is Vector3:
			var dir := value as Vector3
			if dir.length_squared() > 0.000001:
				return dir
	return _direction_from_elevation(_sky_float(elevation_method))

func _direction_from_elevation(elevation_deg: float) -> Vector3:
	# Last resort when the rig has no direction method. Pitch matches elevation; heading is +Z.
	var pitch := deg_to_rad(elevation_deg)
	return Vector3(0.0, sin(pitch), cos(pitch))

func _surface_y(local_pos: Vector3) -> float:
	var reported: Variant = _generator_surface(floori(local_pos.x), floori(local_pos.z))
	if reported is int or reported is float:
		return float(reported)
	return _sampled_surface_y(local_pos)

func _generator_surface(x: int, z: int) -> Variant:
	var generator := _generator()
	if generator == null:
		return null
	if generator.has_method(&"surface_height"):
		return generator.call(&"surface_height", x, z)
	var script := generator.get_script() as Script
	if script == null or not _script_declares(script, &"surface_height"):
		return null
	if script.has_method(&"surface_height"):
		return script.call(&"surface_height", x, z)
	return null

func _script_declares(script: Script, method_name: StringName) -> bool:
	for info in script.get_script_method_list():
		if StringName(info[&"name"]) == method_name:
			return true
	return false

func _sampled_surface_y(local_pos: Vector3) -> float:
	var tool := _voxel_tool()
	if tool == null:
		return local_pos.y
	var x := floori(local_pos.x)
	var z := floori(local_pos.z)
	var y := floori(local_pos.y)
	var span := 6
	var highest_solid := y - span - 1
	var any_solid := false
	for i in range(y - span, y + span + 1):
		if int(tool.get_voxel(Vector3i(x, i, z))) == AIR_ID:
			continue
		any_solid = true
		highest_solid = i
	if not any_solid:
		return float(y - span)
	return float(highest_solid + 1)

func _generator() -> Object:
	var terrain := _terrain_node()
	if terrain == null or not terrain.has_method(&"get_generator"):
		return null
	return terrain.call(&"get_generator") as Object

func _chest_world(body: Node3D) -> Vector3:
	var shape_node := _collision_shape(body)
	if shape_node != null:
		return shape_node.global_position
	return body.global_position

func _feet_world(body: Node3D) -> Vector3:
	var shape_node := _collision_shape(body)
	if shape_node != null and shape_node.shape is CapsuleShape3D:
		var capsule := shape_node.shape as CapsuleShape3D
		var center := shape_node.global_position
		return Vector3(center.x, center.y - capsule.height * 0.5, center.z)
	return body.global_position + Vector3(0.0, -FEET_FALLBACK, 0.0)

func _collision_shape(body: Node3D) -> CollisionShape3D:
	var shape_node := body.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	if shape_node == null or shape_node.disabled or shape_node.shape == null:
		return null
	return shape_node

func _terrain_local(world: Vector3) -> Vector3:
	var spatial := _terrain_node() as Node3D
	if spatial == null:
		return world
	return spatial.to_local(world)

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
