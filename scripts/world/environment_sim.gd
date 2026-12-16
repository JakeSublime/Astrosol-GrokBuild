extends Node
## Radiation rate and air temperature from the sky rig, the body, and nearby voxels.
## A clear ray keeps a body's horizon gain. A blocked ray keeps a residual from a short fan.
## Outdoor fill keeps open-pillar umbra from snapping to night when residual hits zero.
## Roof cover and tight-shaft depth both pull temperature toward underground_c.
## A wide sky chimney vents shaft insulation even when chest-height walls stay tight.
## Uraninite is the only source that ignores the sky. Rates live in balance.cfg.

const URANINITE_ID := 8
const AIR_ID := 0
const OCCLUSION_DISTANCE := 64.0
const SAMPLE_INTERVAL := 0.25
const FAN_COUNT := 9
const RING_COUNT := 8
const RING_REACH := 6.0

var _ore_spike: float = 0.0
var _sun_visibility: float = 1.0
var _giant_visibility: float = 1.0
var _sky_cover: float = 0.0
var _cover_blocks: float = 0.0
var _openness: float = 1.0
var _sky_aperture: float = 1.0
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
	return Balance.sun_rads * _body_gain(_sun_visibility, &"sun_elevation_degrees") + Balance.giant_rads * _body_gain(_giant_visibility, &"gas_giant_elevation_degrees") + _ore_spike

## Surface air is night lerped toward sunlit by the sun's visible horizon factor.
## Residual shade scales heat the same way it scales rads. Giant warmth is the same idea.
## Roof cover and a tight shaft then ease that toward underground_c. The stronger blend wins.
func exposure_celsius() -> float:
	var exposure := lerpf(Balance.night_c, Balance.sunlit_c, _body_gain(_sun_visibility, &"sun_elevation_degrees"))
	exposure += Balance.giant_warmth * _body_gain(_giant_visibility, &"gas_giant_elevation_degrees")
	return lerpf(exposure, Balance.underground_c, shelter_amount())

## Cover blend used for temperature, from 0 (surface air) to 1 (underground_c).
func shelter_amount() -> float:
	return clampf(maxf(_roof_blend(), _shaft_blend()), 0.0, 1.0)

## Chest height in world meters. One voxel is one meter.
func altitude_m() -> float:
	var player := _player_body()
	if player == null:
		return 0.0
	return _chest_world(player).y

## Meters below the local generator surface. 0 at or above that surface.
func depth_m() -> float:
	var player := _player_body()
	if player == null:
		return 0.0
	var terrain := _terrain_node()
	var chest := _chest_world(player)
	var surface := _surface_height_at(terrain, chest)
	if surface < 0:
		return 0.0
	var local_y := chest.y
	var spatial := terrain as Node3D
	if spatial != null:
		local_y = spatial.to_local(chest).y
	return maxf(0.0, float(surface) - local_y)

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
	# Shelter first so outdoor shade fill can read openness and shelter_amount.
	_refresh_shelter()
	_refresh_occlusion()
	_ore_spike = _measure_ore_spike()

func _refresh_occlusion() -> void:
	_sun_visibility = _measure_visibility(&"sun_direction", &"sun_elevation_degrees")
	_giant_visibility = _measure_visibility(&"gas_giant_direction", &"gas_giant_elevation_degrees")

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
	_sky_aperture = _measure_sky_aperture(origin)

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

func _body_gain(visibility: float, elevation_method: StringName) -> float:
	return clampf(visibility, 0.0, 1.0) * _horizon_factor(_sky_float(elevation_method))

## Clear direct ray: full residual. Blocked: soft fan residual, then outdoor fill floor.
func _measure_visibility(direction_method: StringName, elevation_method: StringName) -> float:
	if _horizon_factor(_sky_float(elevation_method)) <= 0.0:
		return 1.0
	var direction := _body_direction(direction_method, elevation_method)
	if not _ray_hits_solid(direction):
		return 1.0
	return _apply_shade_fill(_shade_residual(direction))

func _shade_residual(axis: Vector3) -> float:
	var count := Balance.shade_rays
	var reach := Balance.shade_radius
	if count <= 0 or reach <= 0.0:
		return 0.0
	var hits := 0
	for i in count:
		if _ray_hits_solid(_fan_around(axis, i, count), reach):
			hits += 1
	return _residual_from_fraction(float(hits) / float(count))

func _residual_from_fraction(fraction: float) -> float:
	var open_at := Balance.shade_open
	var full_at := Balance.shade_full
	if fraction <= open_at:
		return 1.0
	if full_at <= open_at or fraction >= full_at:
		return 0.0
	return 1.0 - smoothstep(open_at, full_at, fraction)

## Open-horizon fill under a pillar umbra. Closed pockets stay near zero residual.
func _apply_shade_fill(residual: float) -> float:
	var fill_min := Balance.shade_fill_min
	if fill_min <= 0.0:
		return residual
	var open_need := Balance.shade_fill_openness
	var shelter_cut := Balance.shade_fill_shelter_max
	var shelter := shelter_amount()
	if _openness <= open_need or shelter >= shelter_cut:
		return residual
	var outdoor := smoothstep(open_need, 1.0, _openness) * (1.0 - smoothstep(0.0, shelter_cut, shelter))
	var floor_vis := fill_min * outdoor
	return maxf(residual, floor_vis)

func _fan_around(axis: Vector3, index: int, count: int) -> Vector3:
	var forward := axis.normalized()
	var reference := Vector3.UP
	if absf(forward.dot(reference)) > 0.95:
		reference = Vector3.FORWARD
	var right := reference.cross(forward).normalized()
	var up := forward.cross(right).normalized()
	var angle := TAU * (float(index) + 0.5) / float(count)
	var cone := deg_to_rad(maxf(Balance.shade_cone_deg, 1.0))
	var lateral := right * cos(angle) + up * sin(angle)
	return (forward * cos(cone) + lateral * sin(cone)).normalized()

## Existing roof path. A wide ring keeps a grazing hit at surface temperature.
func _roof_blend() -> float:
	var blend := Balance.cover_blend_distance
	if blend <= 0.0:
		return 0.0
	var covered := smoothstep(0.0, blend, _cover_blocks) * clampf(_sky_cover, 0.0, 1.0)
	if _sky_cover < 0.5:
		covered *= clampf(1.0 - _openness, 0.0, 1.0)
	return clampf(covered, 0.0, 1.0)

## Tight ring × depth, reduced by sky-chimney aperture so a widened mouth vents insulation.
func _shaft_blend() -> float:
	var distance := Balance.shaft_blend_distance
	if distance <= 0.0:
		return 0.0
	var tightness := _enclosure_tightness()
	if tightness <= 0.0:
		return 0.0
	var raw := tightness * smoothstep(0.0, distance, _shaft_depth_blocks())
	return clampf(raw * (1.0 - _chimney_vent_factor()), 0.0, 1.0)

## 0 keeps full shaft insulation; 1 kills it (wide chimney / quarry mouth).
func _chimney_vent_factor() -> float:
	var closed_at := Balance.chimney_closed
	var open_at := Balance.chimney_open
	if _sky_aperture <= closed_at:
		return 0.0
	if open_at <= closed_at or _sky_aperture >= open_at:
		return 1.0
	return smoothstep(closed_at, open_at, _sky_aperture)

## Fraction of surface-grid aim points that reach the mouth without hitting shaft walls.
## Distinguishes a 1×1 chimney from a widened 2×3 (or larger) sky hole at the same depth.
func _measure_sky_aperture(origin: Vector3) -> float:
	var radius := Balance.chimney_sample_radius
	if radius < 0:
		return 0.0
	var depth := maxf(_shaft_depth_blocks(), 0.0)
	# At or above the original surface there is no underground shaft to vent.
	if depth <= 0.5:
		return 1.0
	var reach := depth + 4.0
	var clears := 0
	var total := 0
	for z in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			total += 1
			var target := origin + Vector3(float(x), depth + 1.0, float(z))
			var offset := target - origin
			if offset.length_squared() < 0.000001:
				clears += 1
				continue
			var free_dist := _ray_free_distance(offset.normalized(), reach)
			# Reaching the surface plane means this aim point sees sky through the mouth.
			if free_dist >= depth:
				clears += 1
	if total <= 0:
		return 0.0
	return float(clears) / float(total)

## Distance along a ray to the first solid voxel, or `distance` if the path stays clear.
func _ray_free_distance(direction: Vector3, distance: float) -> float:
	if direction.length_squared() < 0.000001 or distance <= 0.0:
		return 0.0
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		return 0.0
	var origin := _chest_world(player)
	var hit: VoxelRaycastResult = tool.raycast(origin, direction.normalized(), distance)
	if hit == null:
		return distance
	if int(tool.get_voxel(hit.position)) == AIR_ID:
		return distance
	var terrain := _terrain_node()
	var cell_center := Vector3(float(hit.position.x) + 0.5, float(hit.position.y) + 0.5, float(hit.position.z) + 0.5)
	var spatial := terrain as Node3D
	if spatial != null:
		cell_center = spatial.to_global(cell_center)
	return clampf(origin.distance_to(cell_center), 0.0, distance)

func _enclosure_tightness() -> float:
	var enclosure := clampf(1.0 - _openness, 0.0, 1.0)
	var start := Balance.shaft_enclosure_start
	var full := Balance.shaft_enclosure_full
	if enclosure <= start:
		return 0.0
	if full <= start:
		return 1.0
	return smoothstep(start, full, enclosure)

## Generator surface minus the chest cell. 0 at or above the original surface.
func _shaft_depth_blocks() -> float:
	var player := _player_body()
	if player == null:
		return 0.0
	var terrain := _terrain_node()
	var chest := _chest_world(player)
	var surface := _surface_height_at(terrain, chest)
	if surface < 0:
		return 0.0
	return maxf(0.0, float(surface - _world_to_voxel(terrain, chest).y))

func _surface_height_at(terrain: Node, world: Vector3) -> int:
	if terrain == null or not terrain.has_method(&"get_generator"):
		return -1
	var generator: Variant = terrain.call(&"get_generator")
	if not (generator is Object):
		return -1
	var generator_object := generator as Object
	if not generator_object.has_method(&"surface_height"):
		return -1
	var cell := _world_to_voxel(terrain, world)
	return int(generator_object.call(&"surface_height", cell.x, cell.z))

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
