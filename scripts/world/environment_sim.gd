extends Node
## Radiation rate and air temperature from the sky rig, the body, and nearby voxels.
## Sky occlusion is two cached rays. Uraninite is the only source that ignores the sky.
## Rates live in balance.cfg.

const URANINITE_ID := 8
const AIR_ID := 0
const OCCLUSION_DISTANCE := 64.0
const SAMPLE_INTERVAL := 0.25
const FAN_COUNT := 9
const RING_COUNT := 8
const RING_REACH := 6.0

var _ore_spike: float = 0.0
var _sun_blocked: bool = false
var _giant_blocked: bool = false
var _sky_cover: float = 0.0
var _cover_blocks: float = 0.0
var _openness: float = 1.0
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
	return Balance.sun_rads * _sky_gain(_sun_blocked, &"sun_elevation_degrees") + Balance.giant_rads * _sky_gain(_giant_blocked, &"gas_giant_elevation_degrees") + _ore_spike

## Surface air is night lerped toward sunlit by the sun's horizon factor.
## A blocked sun adds no sun heat. Giant warmth is the same idea.
## Cover then eases that toward underground_c. Being below the original surface is not enough.
func exposure_celsius() -> float:
	var exposure := lerpf(Balance.night_c, Balance.sunlit_c, _sky_gain(_sun_blocked, &"sun_elevation_degrees"))
	exposure += Balance.giant_warmth * _sky_gain(_giant_blocked, &"gas_giant_elevation_degrees")
	var blend := Balance.cover_blend_distance
	if blend <= 0.0:
		return exposure
	# Open sky stays at the surface temperature. A roofed shaft eases toward underground_c
	# across cover_blend_distance. The horizontal ring is openness; walls are not a roof.
	var covered := smoothstep(0.0, blend, _cover_blocks) * clampf(_sky_cover, 0.0, 1.0)
	# A wide open ring keeps a grazing hit at surface temperature. A real roof does not.
	if _sky_cover < 0.5:
		covered *= clampf(1.0 - _openness, 0.0, 1.0)
	return lerpf(exposure, Balance.underground_c, covered)

## Fraction of the upward fan that hits rock before the sky. 0 is open sky.
func sky_cover() -> float:
	return _sky_cover

## Fraction of the horizontal ring that still sees air. 1 is a wide open space.
func openness() -> float:
	return _openness

## Roofed. An open quarry is not shelter, and night by itself is not shelter.
func is_sheltered() -> bool:
	return _sky_cover >= 0.5

func _refresh_samples() -> void:
	_refresh_occlusion()
	_refresh_shelter()
	_ore_spike = _measure_ore_spike()

func _refresh_occlusion() -> void:
	_sun_blocked = _ray_hits_solid(_body_direction(&"sun_direction", &"sun_elevation_degrees"))
	_giant_blocked = _ray_hits_solid(_body_direction(&"gas_giant_direction", &"gas_giant_elevation_degrees"))

func _refresh_shelter() -> void:
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		return
	var origin := _chest_world(player)
	var reach := int(ceil(maxf(Balance.cover_blend_distance, 1.0)))
	# Straight up decides whether the sky is open. Crater walls must not read as a roof.
	var overhead := _cover_thickness(tool, origin, Vector3.UP, reach)
	var hits := 0
	if overhead > 0:
		hits = 1
		for i in range(1, FAN_COUNT):
			if _cover_thickness(tool, origin, _fan_direction(i), reach) > 0:
				hits += 1
	_sky_cover = float(hits) / float(FAN_COUNT)
	_cover_blocks = float(overhead)
	var open_rays := 0
	for i in RING_COUNT:
		var angle := TAU * float(i) / float(RING_COUNT)
		var dir := Vector3(sin(angle), 0.0, cos(angle))
		if not _ray_hits_solid(dir, RING_REACH):
			open_rays += 1
	_openness = float(open_rays) / float(RING_COUNT)

func _fan_direction(index: int) -> Vector3:
	if index <= 0:
		return Vector3.UP
	var angle := TAU * float(index - 1) / float(FAN_COUNT - 1)
	return Vector3(sin(angle) * 0.45, 1.0, cos(angle) * 0.45).normalized()

## Solid blocks overhead before the ray breaks into sky. Open sky returns 0.
func _cover_thickness(tool: VoxelTool, origin: Vector3, direction: Vector3, reach: int) -> int:
	var terrain := _terrain_node()
	var solids := 0
	var air_run := 0
	var origin_cell := _world_to_voxel(terrain, origin)
	var last := Vector3i(1_000_000, 1_000_000, 1_000_000)
	for step in range(1, reach + 1):
		var cell := _world_to_voxel(terrain, origin + direction * float(step))
		if cell == last:
			continue
		last = cell
		if int(tool.get_voxel(cell)) == AIR_ID:
			air_run += 1
			if solids > 0 and air_run >= 2:
				return solids
			continue
		# A solid beside the body is a wall, not a roof. Open quarries stay uncovered.
		if cell.y <= origin_cell.y and solids == 0:
			return 0
		solids += 1
		air_run = 0
	return solids

func _sky_gain(blocked: bool, elevation_method: StringName) -> float:
	if blocked:
		return 0.0
	return _horizon_factor(_sky_float(elevation_method))

func _horizon_factor(elevation_deg: float) -> float:
	if elevation_deg <= 0.0:
		return 0.0
	var ramp := Balance.horizon_ramp_deg
	if ramp <= 0.0 or elevation_deg >= ramp:
		return 1.0
	return smoothstep(0.0, ramp, elevation_deg)

func _ray_hits_solid(direction: Vector3, distance: float = OCCLUSION_DISTANCE) -> bool:
	if direction.length_squared() < 0.000001:
		return false
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		return false
	var hit: VoxelRaycastResult = tool.raycast(_chest_world(player), direction.normalized(), distance)
	if hit == null:
		return false
	return int(tool.get_voxel(hit.position)) != AIR_ID

func _measure_ore_spike() -> float:
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		return 0.0
	var max_distance := Balance.uraninite_max_distance
	var max_rads := Balance.uraninite_max_rads
	var cap := Balance.uraninite_cap
	if max_distance <= 0.0 or max_rads <= 0.0 or cap <= 0.0:
		return 0.0
	var origin := _world_to_voxel(_terrain_node(), _chest_world(player))
	var radius := int(ceil(max_distance))
	var spike := 0.0
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			for z in range(-radius, radius + 1):
				var dist := sqrt(float(x * x + y * y + z * z))
				if dist >= max_distance:
					continue
				if int(tool.get_voxel(origin + Vector3i(x, y, z))) != URANINITE_ID:
					continue
				spike += max_rads * (1.0 - dist / max_distance)
				if spike >= cap:
					return cap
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

func _chest_world(body: Node3D) -> Vector3:
	var shape_node := _collision_shape(body)
	if shape_node != null:
		return shape_node.global_position
	return body.global_position

func _collision_shape(body: Node3D) -> CollisionShape3D:
	var shape_node := body.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	if shape_node == null or shape_node.disabled or shape_node.shape == null:
		return null
	return shape_node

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
