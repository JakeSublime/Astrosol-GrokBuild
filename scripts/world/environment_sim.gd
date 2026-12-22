extends Node
## Radiation rate and air temperature from the sky rig, the body, and nearby voxels.
## Heat and radiation follow the lamp direction and the lamp fraction, including eclipse cover.
## A clear ray along that lamp is direct light. A blocked ray keeps a leftover from nearby ground.
## Nearby shaded ground drops that body to little or none. Nearby lit ground keeps a reflected share.
## Roof cover, tight-shaft depth, and open-pit depth versus width pull temperature toward underground_c.
## Cover walks the air gap first, then counts roof solids. A wide sky chimney vents shaft insulation.
## An open pit still cools from depth compared with wall width. Uraninite ignores the sky.
## Rates live in config and content.

const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")
const _GameLog := preload("res://scripts/debug/game_log.gd")

const URANINITE_ID := 8
const AIR_ID := 0
const OCCLUSION_DISTANCE := 64.0
const SAMPLE_INTERVAL := 0.25
const FAN_COUNT := 9
const RING_COUNT := 8
const RING_REACH := 6.0
## Same sum the generator, terrain setup, and sky rig use for the sky cap.
const _SKY_MARGIN_M := 2.0
## Horizontal samples around the player when the body ray is blocked. Closest couple of blocks.
const _NEARBY_COUNT := 8
## Uraninite cells read per frame after the player moves a block. The rest of the cube waits.
const _ORE_PER_FRAME := 96
const _SCAN_IDLE := 0
const _SCAN_SHELTER := 1
const _SCAN_ORE := 2

var _ore_spike: float = 0.0
var _sun_visibility: float = 1.0
var _giant_visibility: float = 1.0
var _sky_cover: float = 0.0
var _cover_blocks: float = 0.0
var _openness: float = 1.0
var _sky_aperture: float = 1.0
## Mean opposite-wall width from the last finished pit probe. 0 until a probe runs.
var _pit_width: float = 0.0
var _sample_wait: float = 0.0
var _sky: Node
var _player: Node3D
var _terrain: Node
var _tool: VoxelTool
var _tool_terrain: Node
var _shape: CollisionShape3D
var _shape_body: Node3D
var _generator: Object
var _generator_terrain: Node
var _sample_cell := Vector3i.ZERO
var _have_sample := false
var _scan_phase := _SCAN_IDLE
var _scan_cell := Vector3i.ZERO
var _ore_index := 0
var _ore_total := 0
var _ore_span := 0
var _ore_radius := 0
var _ore_origin := Vector3i.ZERO
var _ore_max_distance := 0.0
var _ore_max_rads := 0.0
var _ore_cap := 0.0
var _ore_accum := 0.0
## One warning when the sky rig is missing a lamp getter this sim needs.
var _lamp_getter_warned := false
## One warning when a lamp direction collapses to zero.
var _lamp_dir_warned := false
## One warning when a cover walk fails for a reason other than an unloaded span.
var _cover_walk_warned := false
## One warning when a pit wall probe fails for a reason other than an unloaded span.
var _wall_probe_warned := false

func _ready() -> void:
	add_to_group(&"environment_sim")

func _process(delta: float) -> void:
	var spike_t0 := Time.get_ticks_usec()
	_tick_environment(delta)
	_FrameSpikeLog.record_env(float(Time.get_ticks_usec() - spike_t0) / 1000.0)
	# Last of LightShell, SkyRig, and this node. The commit itself is deferred.
	_FrameSpikeLog.flush(delta)


func _tick_environment(delta: float) -> void:
	if _scan_phase == _SCAN_ORE:
		if _step_ore():
			_finish_scan()
		return
	if _scan_phase == _SCAN_SHELTER:
		_refresh_shelter()
		_refresh_occlusion()
		_begin_ore(_scan_cell)
		_scan_phase = _SCAN_ORE
		if _step_ore():
			_finish_scan()
		return
	_sample_wait += delta
	if _sample_wait < SAMPLE_INTERVAL:
		return
	_sample_wait = 0.0
	var cell := _chest_cell()
	if cell.x == 1 << 30:
		return
	var tool := _voxel_tool()
	if tool == null or not _cell_loaded(tool, cell):
		return
	# Same voxel as the last finished sample: the cube and the rays would repeat.
	if _have_sample and cell == _sample_cell:
		return
	_scan_cell = cell
	_scan_phase = _SCAN_SHELTER

func rads_per_sec() -> float:
	return Balance.sun_rads * _body_gain(_sun_visibility, _sky_lamp_fraction(&"sun_lamp_fraction", &"sun")) + Balance.giant_rads * _body_gain(_giant_visibility, _sky_lamp_fraction(&"giant_lamp_fraction", &"giant")) + _ore_spike

## Surface air is night lerped toward sunlit by the sun lamp fraction and the body's light.
## Nearby leftover scales heat the same way it scales rads. Giant warmth is the same idea.
## Roof cover, a tight shaft, and an open pit then ease that toward underground_c. The strongest blend wins.
func exposure_celsius() -> float:
	var exposure := lerpf(Balance.night_c, Balance.sunlit_c, _body_gain(_sun_visibility, _sky_lamp_fraction(&"sun_lamp_fraction", &"sun")))
	exposure += Balance.giant_warmth * _body_gain(_giant_visibility, _sky_lamp_fraction(&"giant_lamp_fraction", &"giant"))
	return lerpf(exposure, Balance.underground_c, shelter_amount())

## Cover blend used for temperature, from 0 (surface air) to 1 (underground_c).
func shelter_amount() -> float:
	return clampf(maxf(_roof_blend(), maxf(_shaft_blend(), _pit_blend())), 0.0, 1.0)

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

func _finish_scan() -> void:
	_ore_spike = _ore_accum
	_sample_cell = _scan_cell
	_have_sample = true
	_scan_phase = _SCAN_IDLE

func _chest_cell() -> Vector3i:
	var player := _player_body()
	if player == null:
		return Vector3i(1 << 30, 0, 0)
	return _world_to_voxel(_terrain_node(), _chest_world(player))

func _refresh_occlusion() -> void:
	var sun := _measure_visibility(&"sun_lamp_direction", &"sun_lamp_fraction", &"sun_direction", &"sun_elevation_degrees", &"sun")
	if sun >= 0.0:
		_sun_visibility = sun
	var giant := _measure_visibility(&"giant_lamp_direction", &"giant_lamp_fraction", &"gas_giant_direction", &"gas_giant_elevation_degrees", &"giant")
	if giant >= 0.0:
		_giant_visibility = giant

func _refresh_shelter() -> void:
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		if player != null and tool == null:
			_warn_cover_walk_once("Environment sim cover walk failed: voxel tool is missing. Previous shelter reading stays.")
		return
	var origin := _chest_world(player)
	var cover_limit := int(ceil(maxf(Balance.cover_blend_distance, 1.0)))
	# Straight up decides whether the sky is open. Crater walls must not read as a roof.
	# Air under the roof does not spend cover_blend_distance. After the chest climbs out, open air above the local surface ends the walk.
	var overhead := _cover_thickness(tool, origin, Vector3.UP, cover_limit)
	if overhead < 0:
		return
	var hits := 0
	if overhead > 0:
		hits = 1
		for i in range(1, FAN_COUNT):
			var fan_dir := _fan_direction(i)
			var thick := _cover_thickness(tool, origin, fan_dir, cover_limit)
			if thick < 0:
				return
			if thick > 0:
				hits += 1
	var open_rays := 0
	for i in RING_COUNT:
		var angle := TAU * float(i) / float(RING_COUNT)
		var dir := Vector3(sin(angle), 0.0, cos(angle))
		var blocked := _ray_state(dir, RING_REACH)
		if blocked < 0:
			return
		if blocked == 0:
			open_rays += 1
	var aperture := _measure_sky_aperture(origin)
	if aperture < 0.0:
		return
	var sky_cover := float(hits) / float(FAN_COUNT)
	var cover_blocks := float(overhead)
	var openness := float(open_rays) / float(RING_COUNT)
	var roof := _roof_blend_from(cover_blocks, sky_cover, openness)
	var pit_width := _pit_width
	var depth := _shaft_depth_blocks()
	# Wall probes measure pit width. Skip them on the surface, or when the roof is already full.
	if depth > 0.0 and roof < 1.0:
		var measured := _measure_pit_width(tool, origin)
		if measured < 0.0:
			return
		pit_width = measured
	_sky_cover = sky_cover
	_cover_blocks = cover_blocks
	_openness = openness
	_sky_aperture = aperture
	_pit_width = pit_width

func _fan_direction(index: int) -> Vector3:
	if index <= 0:
		return Vector3.UP
	var angle := TAU * float(index - 1) / float(FAN_COUNT - 1)
	return Vector3(sin(angle) * 0.45, 1.0, cos(angle) * 0.45).normalized()

## Solid roof blocks after the air gap. Open sky returns 0.
## Air under the roof does not spend cover_limit.
## Once the chest has climbed from below the local surface, open air above that surface ends the walk.
## A chest already at or above the surface still walks the air gap so a roof can be found.
## The sky cap stays as a backstop.
## Returns -1 when a needed cell is not loaded, without reading it.
func _cover_thickness(tool: VoxelTool, origin: Vector3, direction: Vector3, cover_limit: int) -> int:
	var terrain := _terrain_node()
	if tool == null or terrain == null:
		_warn_cover_walk_once("Environment sim cover walk failed: voxel tool or terrain is missing. Previous shelter reading stays.")
		return -1
	if direction.length_squared() < 0.000001:
		_warn_cover_walk_once("Environment sim cover walk failed: direction collapsed. Previous shelter reading stays.")
		return -1
	var solids := 0
	var air_run := 0
	var origin_cell := _world_to_voxel(terrain, origin)
	var origin_surface := _surface_height_at(terrain, origin)
	var last := Vector3i(1_000_000, 1_000_000, 1_000_000)
	var cap_y := _sky_cap_y()
	var dir := direction.normalized()
	var local_origin := origin
	var spatial := terrain as Node3D
	if spatial != null:
		local_origin = spatial.to_local(origin)
	var max_steps := cover_limit + 2
	if dir.y > 0.000001:
		var rise := cap_y - local_origin.y
		if rise > 0.0:
			max_steps = int(ceil(rise / dir.y)) + cover_limit + 2
	max_steps = maxi(max_steps, 1)
	for step in range(1, max_steps + 1):
		var sample := origin + dir * float(step)
		var local_sample := sample
		if spatial != null:
			local_sample = spatial.to_local(sample)
		if local_sample.y > cap_y:
			return solids
		var cell := _world_to_voxel(terrain, sample)
		if cell == last:
			continue
		last = cell
		if float(cell.y) > cap_y:
			return solids
		if not _cell_loaded(tool, cell):
			return -1
		if int(tool.get_voxel(cell)) == AIR_ID:
			if solids > 0:
				air_run += 1
				if air_run >= 2:
					return solids
			# Open sky above the local generator surface. Cave and pit air stays below that height.
			# A chest already at or above the surface still walks the air gap so a roof can be found.
			var surface := _surface_height_at(terrain, sample)
			if surface >= 0 and cell.y >= surface:
				if solids > 0:
					return solids
				if origin_surface >= 0 and origin_cell.y < origin_surface:
					return solids
			continue
		# A solid beside the body is a wall, not a roof. Open quarries stay uncovered.
		if cell.y <= origin_cell.y and solids == 0:
			return 0
		solids += 1
		air_run = 0
		if solids >= cover_limit:
			return solids
	return solids

func _body_gain(visibility: float, lamp_fraction: float) -> float:
	return clampf(visibility, 0.0, 1.0) * clampf(lamp_fraction, 0.0, 1.0)

## Clear lamp ray: direct light. Blocked: leftover from the closest nearby blocks.
func _measure_visibility(lamp_dir_method: StringName, lamp_frac_method: StringName, fallback_dir_method: StringName, fallback_elev_method: StringName, lamp_name: StringName) -> float:
	if _sky_lamp_fraction(lamp_frac_method, lamp_name) <= 0.0:
		return 1.0
	var direction := _lamp_direction(lamp_dir_method, fallback_dir_method, fallback_elev_method, lamp_name)
	if direction.length_squared() < 0.000001:
		_warn_lamp_dir_once(lamp_name)
		return -1.0
	if not _span_loaded(direction, OCCLUSION_DISTANCE):
		return -1.0
	if not _ray_hits_solid(direction):
		return 1.0
	return _nearby_leftover(direction)

## Body is shaded. Nearby lit ground keeps a reflected share. Nearby shade drops to none.
func _nearby_leftover(lamp_dir: Vector3) -> float:
	var lit := _nearby_lit_fraction(lamp_dir)
	if lit < 0.0:
		return -1.0
	if lit <= 0.0:
		return 0.0
	return clampf(Balance.shade_reflect, 0.0, 1.0) * lit

## Fraction of nearby open samples whose lamp ray is clear. -1 when every sample is unloaded.
func _nearby_lit_fraction(lamp_dir: Vector3) -> float:
	var player := _player_body()
	var tool := _voxel_tool()
	var terrain := _terrain_node()
	if player == null or tool == null or terrain == null:
		return -1.0
	var reach := Balance.shade_nearby_reach
	if reach <= 0.0:
		return 0.0
	var origin := _chest_world(player)
	var sampled := 0
	var lit := 0
	for i in _NEARBY_COUNT:
		var angle := TAU * float(i) / float(_NEARBY_COUNT)
		var point := origin + Vector3(sin(angle), 0.0, cos(angle)) * reach
		var cell := _world_to_voxel(terrain, point)
		if not _cell_loaded(tool, cell):
			continue
		sampled += 1
		if int(tool.get_voxel(cell)) != AIR_ID:
			continue
		if not _span_loaded_from(point, lamp_dir, OCCLUSION_DISTANCE):
			sampled -= 1
			continue
		if not _ray_hits_solid_from(point, lamp_dir, OCCLUSION_DISTANCE):
			lit += 1
	if sampled <= 0:
		return -1.0
	return float(lit) / float(sampled)

## Existing roof path. A wide ring keeps a grazing hit at surface temperature.
func _roof_blend() -> float:
	return _roof_blend_from(_cover_blocks, _sky_cover, _openness)

func _roof_blend_from(cover_blocks: float, sky_cover: float, openness: float) -> float:
	var blend := Balance.cover_blend_distance
	if blend <= 0.0:
		return 0.0
	var covered := smoothstep(0.0, blend, cover_blocks) * clampf(sky_cover, 0.0, 1.0)
	if sky_cover < 0.5:
		covered *= clampf(1.0 - openness, 0.0, 1.0)
	return clampf(covered, 0.0, 1.0)

## Open pit: depth compared with hole width. Depth 0 stays at the surface.
## At pit_full_depth the pit is fully underground even when the mouth is wide.
func _pit_blend() -> float:
	var depth := _shaft_depth_blocks()
	if depth <= 0.0:
		return 0.0
	var full_depth := Balance.pit_full_depth
	if full_depth > 0.0 and depth >= full_depth:
		return 1.0
	var width := _pit_width
	if width <= 0.0:
		return 0.0
	var aspect := depth / width
	var start := Balance.pit_aspect_start
	var full := Balance.pit_aspect_full
	if aspect <= start:
		return 0.0
	if full <= start:
		return 1.0
	return clampf(smoothstep(start, full, aspect), 0.0, 1.0)

## Mean of the four opposite wall-to-wall widths. -1 when a needed span is not loaded.
func _measure_pit_width(tool: VoxelTool, origin: Vector3) -> float:
	var reach := maxf(Balance.pit_wall_reach, 1.0)
	if tool == null:
		_warn_wall_probe_once("Environment sim pit wall probe failed: voxel tool is missing. Previous shelter reading stays.")
		return -1.0
	var distances: Array[float] = []
	distances.resize(RING_COUNT)
	for i in RING_COUNT:
		var angle := TAU * float(i) / float(RING_COUNT)
		var dir := Vector3(sin(angle), 0.0, cos(angle))
		if not _span_loaded_from(origin, dir, reach):
			return -1.0
		var dist := _wall_distance(tool, origin, dir, reach)
		if dist < 0.0:
			return -1.0
		distances[i] = dist
	var width_sum := 0.0
	var pairs := RING_COUNT / 2
	for i in pairs:
		width_sum += distances[i] + distances[i + pairs]
	if pairs <= 0:
		_warn_wall_probe_once("Environment sim pit wall probe failed: ring pair count is 0. Previous shelter reading stays.")
		return -1.0
	return width_sum / float(pairs)

## Meters to the first wall, or reach when no wall sits inside the probe.
## Voxel walk. Unloaded cells are not read. Returns -1 when a needed cell is not loaded.
func _wall_distance(tool: VoxelTool, origin: Vector3, direction: Vector3, reach: float) -> float:
	var terrain := _terrain_node()
	if tool == null or terrain == null:
		_warn_wall_probe_once("Environment sim pit wall probe failed: voxel tool or terrain is missing. Previous shelter reading stays.")
		return -1.0
	if direction.length_squared() < 0.000001 or reach <= 0.0:
		_warn_wall_probe_once("Environment sim pit wall probe failed: direction or reach collapsed. Previous shelter reading stays.")
		return -1.0
	var dir := direction.normalized()
	var last := Vector3i(1_000_000, 1_000_000, 1_000_000)
	var steps := int(ceil(reach))
	for step in range(1, steps + 1):
		var dist := minf(float(step), reach)
		var cell := _world_to_voxel(terrain, origin + dir * dist)
		if cell == last:
			continue
		last = cell
		if not _cell_loaded(tool, cell):
			return -1.0
		if int(tool.get_voxel(cell)) != AIR_ID:
			return dist
	return reach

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
			if free_dist < 0.0:
				return -1.0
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
	if not _span_loaded(direction, distance):
		return -1.0
	var player := _player_body()
	var tool := _voxel_tool()
	if player == null or tool == null:
		return 0.0
	var origin := _chest_world(player)
	var hit: VoxelRaycastResult = tool.raycast(origin, direction.normalized(), distance)
	if hit == null:
		return distance
	if not _cell_loaded(tool, hit.position):
		return -1.0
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
	var generator_object := _terrain_generator(terrain)
	if generator_object == null:
		return -1
	var cell := _world_to_voxel(terrain, world)
	return int(generator_object.call(&"surface_height", cell.x, cell.z))

## -1 when the path is not loaded, 0 when it stays clear, 1 when it hits solid.
## Unloaded paths are not raycast. A raycast can sync-generate.
func _ray_state(direction: Vector3, distance: float = OCCLUSION_DISTANCE) -> int:
	if direction.length_squared() < 0.000001:
		return 0
	if not _span_loaded(direction, distance):
		return -1
	return 1 if _ray_hits_solid(direction, distance) else 0

func _ray_hits_solid(direction: Vector3, distance: float = OCCLUSION_DISTANCE) -> bool:
	var player := _player_body()
	if player == null:
		return false
	return _ray_hits_solid_from(_chest_world(player), direction, distance)

func _ray_hits_solid_from(origin: Vector3, direction: Vector3, distance: float) -> bool:
	if direction.length_squared() < 0.000001:
		return false
	if not _span_loaded_from(origin, direction, distance):
		return false
	var tool := _voxel_tool()
	if tool == null:
		return false
	var hit: VoxelRaycastResult = tool.raycast(origin, direction.normalized(), distance)
	if hit == null:
		return false
	if not _cell_loaded(tool, hit.position):
		return false
	return int(tool.get_voxel(hit.position)) != AIR_ID

func _begin_ore(origin: Vector3i) -> void:
	_ore_max_distance = Balance.uraninite_max_distance
	_ore_max_rads = Balance.uraninite_max_rads
	_ore_cap = Balance.uraninite_cap
	_ore_origin = origin
	_ore_accum = 0.0
	_ore_index = 0
	if _ore_max_distance <= 0.0 or _ore_max_rads <= 0.0 or _ore_cap <= 0.0:
		_ore_radius = 0
		_ore_span = 0
		_ore_total = 0
		return
	_ore_radius = int(ceil(_ore_max_distance))
	_ore_span = _ore_radius * 2 + 1
	_ore_total = _ore_span * _ore_span * _ore_span

## True when this frame finishes the cube. Unloaded cells are skipped, not generated.
func _step_ore() -> bool:
	if _ore_total <= 0:
		return true
	var tool := _voxel_tool()
	if tool == null:
		_ore_accum = 0.0
		return true
	var budget := _ORE_PER_FRAME
	var span := _ore_span
	var radius := _ore_radius
	var max_distance := _ore_max_distance
	var max_rads := _ore_max_rads
	var cap := _ore_cap
	var limit_sq := max_distance * max_distance
	while _ore_index < _ore_total and budget > 0:
		var index := _ore_index
		_ore_index += 1
		budget -= 1
		var x := (index % span) - radius
		var y := (int(index / span) % span) - radius
		var z := int(index / (span * span)) - radius
		var dist_sq := float(x * x + y * y + z * z)
		if dist_sq >= limit_sq:
			continue
		var cell := _ore_origin + Vector3i(x, y, z)
		if not _cell_loaded(tool, cell):
			continue
		if int(tool.get_voxel(cell)) != URANINITE_ID:
			continue
		var dist := sqrt(dist_sq)
		_ore_accum += max_rads * (1.0 - dist / max_distance)
		if _ore_accum >= cap:
			_ore_accum = cap
			return true
	return _ore_index >= _ore_total

func _span_loaded(direction: Vector3, distance: float) -> bool:
	var player := _player_body()
	if player == null:
		return false
	return _span_loaded_from(_chest_world(player), direction, distance)

func _span_loaded_from(origin: Vector3, direction: Vector3, distance: float) -> bool:
	var tool := _voxel_tool()
	var terrain := _terrain_node()
	if tool == null or terrain == null:
		return false
	if direction.length_squared() < 0.000001 or distance <= 0.0:
		return false
	var end := origin + direction.normalized() * distance
	var start_cell := Vector3(_world_to_voxel(terrain, origin))
	var end_cell := Vector3(_world_to_voxel(terrain, end))
	var box := AABB(start_cell, Vector3.ONE)
	box = box.expand(end_cell)
	box = box.expand(end_cell + Vector3.ONE)
	return tool.is_area_editable(box)

func _cell_loaded(tool: VoxelTool, cell: Vector3i) -> bool:
	return tool.is_area_editable(AABB(Vector3(cell), Vector3.ONE))

func _lamp_direction(lamp_dir_method: StringName, fallback_dir_method: StringName, fallback_elev_method: StringName, lamp_name: StringName) -> Vector3:
	var sky := _sky_rig()
	if sky == null:
		return _direction_from_elevation(_sky_float(fallback_elev_method))
	if sky.has_method(lamp_dir_method):
		var value: Variant = sky.call(lamp_dir_method)
		if value is Vector3:
			var dir := value as Vector3
			if dir.length_squared() > 0.000001:
				return dir.normalized()
	_warn_lamp_getter_once(lamp_dir_method, lamp_name)
	if sky.has_method(fallback_dir_method):
		var fallback: Variant = sky.call(fallback_dir_method)
		if fallback is Vector3:
			var fallback_dir := fallback as Vector3
			if fallback_dir.length_squared() > 0.000001:
				return fallback_dir.normalized()
	return _direction_from_elevation(_sky_float(fallback_elev_method))

## Lamp fraction the sky already computed. Missing getter is a surprise: log once and treat as dark.
func _sky_lamp_fraction(method_name: StringName, lamp_name: StringName) -> float:
	var sky := _sky_rig()
	if sky == null:
		return 0.0
	if sky.has_method(method_name):
		return clampf(float(sky.call(method_name)), 0.0, 1.0)
	_warn_lamp_getter_once(method_name, lamp_name)
	return 0.0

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
	if _shape_body != body or not is_instance_valid(_shape):
		_shape_body = body
		_shape = body.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	if _shape == null or _shape.disabled or _shape.shape == null:
		return null
	return _shape

func _world_to_voxel(terrain: Node, world: Vector3) -> Vector3i:
	var local := world
	var spatial := terrain as Node3D
	if spatial != null:
		local = spatial.to_local(world)
	return Vector3i(floori(local.x), floori(local.y), floori(local.z))

func _voxel_tool() -> VoxelTool:
	var terrain := _terrain_node()
	if terrain == null or not terrain.has_method(&"get_voxel_tool"):
		_tool = null
		_tool_terrain = null
		return null
	if _tool != null and is_instance_valid(_tool) and _tool_terrain == terrain:
		_tool.channel = VoxelBuffer.CHANNEL_TYPE
		return _tool
	var tool := terrain.call(&"get_voxel_tool") as VoxelTool
	if tool == null:
		_tool = null
		_tool_terrain = null
		return null
	tool.channel = VoxelBuffer.CHANNEL_TYPE
	_tool = tool
	_tool_terrain = terrain
	return _tool

func _sky_float(method_name: StringName) -> float:
	var sky := _sky_rig()
	if sky == null or not sky.has_method(method_name):
		return 0.0
	return float(sky.call(method_name))

func _warn_lamp_getter_once(method_name: StringName, lamp_name: StringName) -> void:
	if _lamp_getter_warned:
		return
	_lamp_getter_warned = true
	_log_surprise("Environment sim lamp getter missing: %s for %s. Heat and radiation cannot follow that lamp until the sky rig exposes it." % [method_name, lamp_name])

func _warn_lamp_dir_once(lamp_name: StringName) -> void:
	if _lamp_dir_warned:
		return
	_lamp_dir_warned = true
	_log_surprise("Environment sim lamp direction collapsed for %s. Shade sample skipped that body." % lamp_name)

func _warn_cover_walk_once(message: String) -> void:
	if _cover_walk_warned:
		return
	_cover_walk_warned = true
	_log_surprise(message)

func _warn_wall_probe_once(message: String) -> void:
	if _wall_probe_warned:
		return
	_wall_probe_warned = true
	_log_surprise(message)

## Column depth, plus hill amplitude, plus the tallest crater rim, plus the 2 m margin.
func _sky_cap_y() -> float:
	return (
		float(Balance.column_depth)
		+ float(Balance.hill_amplitude)
		+ float(Balance.crater_rim_height_max)
		+ _SKY_MARGIN_M
	)

## Failure or surprise only. Ordinary success is not logged.
func _log_surprise(message: String) -> void:
	push_warning(message)
	_GameLog.append_line(message)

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
	_generator = null
	_generator_terrain = null
	return _terrain

func _terrain_generator(terrain: Node) -> Object:
	if terrain == null:
		return null
	if _generator != null and is_instance_valid(_generator) and _generator_terrain == terrain:
		return _generator
	_generator = null
	_generator_terrain = null
	if not terrain.has_method(&"get_generator"):
		return null
	var generator: Variant = terrain.call(&"get_generator")
	if not (generator is Object):
		return null
	var generator_object := generator as Object
	if not generator_object.has_method(&"surface_height"):
		return null
	_generator = generator_object
	_generator_terrain = terrain
	return _generator

func _first_in_group(group_name: StringName) -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group(group_name)
