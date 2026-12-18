extends Node3D
## Sun, gas giant, and starfield. Keep this node at the world origin.
## Directions are in world space. The rig is not parented to the camera.
## Day length, periods, and light energies live in balance.cfg.
## This node joins the sky_rig group. Call clock_text() for HH:MM.

## Discs sit on the orbital ray, 2500 m from the camera, so they share its horizon.
const BODY_DRAW_DISTANCE := 2500.0
## Apparent size matched a 16 m disc at 480 m. Radius scales with draw distance.
const SUN_DISC_RADIUS := BODY_DRAW_DISTANCE * (16.0 / 480.0)
## Balance.giant_radius is the size the giant had at 400 m.
const GIANT_LEGACY_DISTANCE := 400.0
## Noon sits this many degrees off straight up, toward +Z. Not a balance.cfg key.
const SUN_TILT_DEG := 8.0
## Orbital plane tilted toward the same +Z side as the sun. Not a balance.cfg key.
const GIANT_TILT_DEG := 15.0
## t=0 is about +10° on the western horizon. Angle increases, so the giant sets.
const GIANT_PHASE := -10.0 * PI / 180.0
## Mesh blocks are 32 m. The surface axis is how many of those fit inside chunk_sphere_radius.
const _MESH_BLOCK_M := 32.0
## Sky cap margin above column depth, hill amplitude, and the tallest rim. Not a balance.cfg key.
const _SKY_MARGIN_M := 2.0

var _elapsed: float = 0.0
var _clock_cycle: float = 2400.0
var _sun_dir: Vector3 = Vector3.RIGHT
var _giant_offset: Vector3 = Vector3.UP
var _was_day: bool = false
var _sun: DirectionalLight3D
var _sun_disc: MeshInstance3D
var _giant_light: DirectionalLight3D
var _giant: MeshInstance3D
var _world_env: WorldEnvironment
## One warning per lamp when that lamp's full elevation is not above its start.
static var _bad_sun_span_warned := false
static var _bad_giant_span_warned := false
const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")
var _player: Node3D
var _terrain: Node3D
var _generator: RefCounted
var _sim: Node
var _sim_has_shelter := false
var _surface_cell := Vector2i(2147483647, 0)
var _surface_y := 0
var _have_surface := false

func _ready() -> void:
	add_to_group(&"sky_rig")
	_clock_cycle = _shared_cycle()
	_build_sun()
	_build_gas_giant()
	_build_stars()
	_elapsed = 0.0
	_apply_bodies()
	_update_ambient_from_shelter()
	_was_day = is_day()

func _process(delta: float) -> void:
	var spike_t0 := Time.get_ticks_usec()
	_tick_sky(delta)
	var sky_ms := float(Time.get_ticks_usec() - spike_t0) / 1000.0
	var sun_shadow := -1
	var giant_shadow := -1
	if _sun != null:
		sun_shadow = 1 if _sun.shadow_enabled else 0
	if _giant_light != null:
		giant_shadow = 1 if _giant_light.shadow_enabled else 0
	_FrameSpikeLog.record_sky(sky_ms, sun_elevation_degrees(), sun_shadow, gas_giant_elevation_degrees(), giant_shadow)


func _tick_sky(delta: float) -> void:
	# World time stays at the start pose until the load gate opens. No catch-up.
	var step := delta if _world_clock_running() else 0.0
	if step > 0.0:
		_elapsed = fposmod(_elapsed + step, _clock_cycle)
	_apply_bodies()
	_update_ambient_from_shelter()
	if step <= 0.0:
		return
	var day_now := is_day()
	if day_now == _was_day:
		return
	_was_day = day_now
	_emit_day_night(day_now)


func _world_clock_running() -> bool:
	var player := _player_node()
	if player == null or not player.has_method(&"is_world_ready"):
		return false
	return bool(player.call(&"is_world_ready"))

func sun_elevation_degrees() -> float:
	return _elevation_degrees(_sun_dir)

func gas_giant_elevation_degrees() -> float:
	return _elevation_degrees(_giant_offset)

func sun_direction() -> Vector3:
	return _sun_dir

func gas_giant_direction() -> Vector3:
	if _giant_offset.length_squared() < 0.000001:
		return Vector3.UP
	return _giant_offset.normalized()

func is_day() -> bool:
	return sun_elevation_degrees() > 0.0

## HH:MM. One day is Balance.day_length. 06:00 is sunrise, when sun elevation
## crosses up through 0. 18:00 is sunset, half a day later.
func clock_text() -> String:
	var day_length := maxf(Balance.day_length, 0.001)
	var sun_angle := deg_to_rad(Balance.sun_start_elevation) + TAU * (_elapsed / day_length)
	var day_phase := fposmod(sun_angle, TAU) / TAU
	var minute_of_day := int(floor(fposmod(6.0 + day_phase * 24.0, 24.0) * 60.0 + 0.0001))
	minute_of_day = posmod(minute_of_day, 24 * 60)
	return "%02d:%02d" % [minute_of_day / 60, minute_of_day % 60]

## Far corner of the full surface box, so the lit rim of the surface reach stays in the map.
## Set when the light is built, not from a walk of the world. The horizontal axis is not shortened.
## Splits, bias, and pancake stay on the engine defaults, so normal bias stays 2 and depth bias stays 0.1.
## The directional shadow map is 16384. Shadow blur is 0.4, set once when each light is built.
func _directional_shadow_distance() -> float:
	var horizontal := _surface_axis_m()
	var vertical := _sky_cap_m()
	return sqrt(horizontal * horizontal + vertical * vertical + horizontal * horizontal)


## Same axis the surface viewer uses: the cube of 32 m blocks that still fits in the sphere.
func _surface_axis_m() -> float:
	var sphere := maxi(Balance.chunk_sphere_radius, int(_MESH_BLOCK_M))
	var blocks := int(floor(float(sphere) / (_MESH_BLOCK_M * sqrt(3.0))))
	blocks = maxi(blocks, 1)
	return float(blocks) * _MESH_BLOCK_M


## Column depth, plus hill amplitude, plus the tallest crater rim, plus the 2 m margin.
func _sky_cap_m() -> float:
	return (
		float(Balance.column_depth)
		+ float(Balance.hill_amplitude)
		+ float(Balance.crater_rim_height_max)
		+ _SKY_MARGIN_M
	)


func _build_sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = 0.0
	sun.directional_shadow_max_distance = _directional_shadow_distance()
	sun.shadow_blur = 0.4
	sun.shadow_enabled = false
	sun.visible = false
	add_child(sun)
	_sun = sun

	# Sibling of the lamp, so hiding the light does not hide the disc.
	# The mesh is not a light and has no collision.
	var disc := MeshInstance3D.new()
	disc.name = "SunDisc"
	disc.mesh = _sphere(SUN_DISC_RADIUS, 24, 12)
	disc.material_override = _unshaded(Color(1.0, 0.95, 0.82))
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(disc)
	_sun_disc = disc

func _build_gas_giant() -> void:
	var giant := MeshInstance3D.new()
	giant.name = "GasGiant"
	var legacy_radius := _balance_float(&"giant_radius", 120.0)
	giant.mesh = _sphere(legacy_radius * (BODY_DRAW_DISTANCE / GIANT_LEGACY_DISTANCE), 32, 16)
	giant.material_override = _unshaded(_balance_color(&"giant_disc_color", Color(0.10, 0.28, 0.18, 1.0)))
	giant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	giant.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(giant)
	_giant = giant

	var light := DirectionalLight3D.new()
	light.name = "GasGiantLight"
	light.light_color = _balance_color(&"giant_light_color", Color(0.16, 0.34, 0.24, 1.0))
	light.light_energy = 0.0
	light.directional_shadow_max_distance = _directional_shadow_distance()
	light.shadow_blur = 0.4
	light.shadow_enabled = false
	light.visible = false
	add_child(light)
	_giant_light = light

func _build_stars() -> void:
	# Equirectangular panoramas pinch at both poles, and straight up sits on one.
	# A sky shader colors EYEDIR, so the zenith is just another patch of sky.
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/world/star_sky.gdshader")

	var sky := Sky.new()
	sky.sky_material = material

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.18, 0.22, 0.34)
	environment.ambient_light_energy = Balance.ambient_energy
	environment.ambient_light_sky_contribution = 0.0

	var world_env := WorldEnvironment.new()
	world_env.name = "Stars"
	world_env.environment = environment
	add_child(world_env)
	_world_env = world_env

func _apply_bodies() -> void:
	var day_length := maxf(Balance.day_length, 0.001)
	var sun_angle := deg_to_rad(Balance.sun_start_elevation) + TAU * (_elapsed / day_length)
	# Eastern horizon is +X. The path leans toward +Z, so noon is SUN_TILT_DEG off straight up.
	var sun_tilt := deg_to_rad(SUN_TILT_DEG)
	var sun_sin := sin(sun_angle)
	_sun_dir = Vector3(cos(sun_angle), sun_sin * cos(sun_tilt), sun_sin * sin(sun_tilt)).normalized()
	_giant_offset = _gas_giant_offset(_elapsed)

	var camera := get_viewport().get_camera_3d()
	var giant_dir := gas_giant_direction()
	_sun_disc.global_position = _draw_position(camera, _sun_dir)
	_giant.global_position = _draw_position(camera, giant_dir)

	var sun_cover := _sun_cover_factor(_sun_dir, giant_dir)
	_drive_visible_light(_sun, _sun_disc.global_position, _sun_dir, Balance.sun_light_energy, camera, &"sun", sun_cover)
	_drive_visible_light(_giant_light, _giant.global_position, giant_dir, Balance.giant_light_energy, camera, &"giant", 1.0)

func _draw_position(camera: Camera3D, orbital_dir: Vector3) -> Vector3:
	var direction := orbital_dir
	if direction.length_squared() < 0.000001:
		direction = Vector3.UP
	else:
		direction = direction.normalized()
	if camera == null:
		return direction * BODY_DRAW_DISTANCE
	return camera.global_position + direction * BODY_DRAW_DISTANCE

func _drive_visible_light(light: DirectionalLight3D, disc_global: Vector3, orbital_dir: Vector3, full_energy: float, camera: Camera3D, lamp_name: StringName, cover_factor: float) -> void:
	# The disc stays on the live orbital ray. Lamp energy uses that ray's elevation.
	# Exposure, heat, and radiation keep using orbital elevation, not this lamp fraction.
	# The sun cover factor is how much of the sun disc is still outside the giant.
	var aim := orbital_dir
	if camera != null:
		aim = disc_global - camera.global_position
	var elev := _surface_elevation_degrees(disc_global)
	var fraction := 0.0
	if not is_nan(elev):
		fraction = _lamp_fraction(elev, lamp_name)
	fraction *= cover_factor
	# Energy is the configured value times the elevation fraction and the cover factor.
	_drive_light(light, aim, full_energy, fraction)
	var energy := light.light_energy
	light.visible = energy > 0.0
	light.shadow_enabled = energy > 0.0


## Degrees above the horizontal plane through the terrain surface under the player.
## The surface point is (player.x, surface_height, player.z). NAN when that point cannot be read.
func _surface_elevation_degrees(disc_global: Vector3) -> float:
	var player := _player_node()
	var terrain := _terrain_node()
	var generator := _moon_generator()
	if player == null or terrain == null or generator == null:
		return NAN
	var local := terrain.to_local(player.global_position)
	var cell := Vector2i(floori(local.x), floori(local.z))
	if not _have_surface or cell != _surface_cell:
		_surface_y = generator.surface_height(cell.x, cell.y)
		_surface_cell = cell
		_have_surface = true
	var height := float(_surface_y)
	var surface := Vector3(player.global_position.x, height, player.global_position.z)
	var delta := disc_global - surface
	if delta.length_squared() < 0.000001:
		return 0.0
	return rad_to_deg(asin(clampf(delta.normalized().y, -1.0, 1.0)))


## Same line rising and setting. No timer and no ease.
## The sun's own pair is -4 to 4. The gas giant's own pair is -8 to 8.
## A span that does not rise warns once, names that lamp, and uses that lamp's own pair.
func _lamp_fraction(elev: float, lamp_name: StringName) -> float:
	var sun := lamp_name == &"sun"
	var own_start := -4.0 if sun else -8.0
	var own_full := 4.0 if sun else 8.0
	var start_key := &"sun_horizon_light_start_deg" if sun else &"giant_horizon_light_start_deg"
	var full_key := &"sun_horizon_light_full_deg" if sun else &"giant_horizon_light_full_deg"
	var start := _balance_float(start_key, own_start)
	var full := _balance_float(full_key, own_full)
	if full <= start:
		if sun:
			if not _bad_sun_span_warned:
				_bad_sun_span_warned = true
				push_warning(
					"Sky sun lamp span does not rise: sun_horizon_light_full_deg (%s) is not above sun_horizon_light_start_deg (%s). Using -4 and 4."
					% [full, start]
				)
		elif not _bad_giant_span_warned:
			_bad_giant_span_warned = true
			push_warning(
				"Sky gas giant lamp span does not rise: giant_horizon_light_full_deg (%s) is not above giant_horizon_light_start_deg (%s). Using -8 and 8."
				% [full, start]
			)
		start = own_start
		full = own_full
	if elev <= start:
		return 0.0
	if elev >= full:
		return 1.0
	return (elev - start) / (full - start)


## 1 when the sun disc is outside the giant, 0 when it sits fully inside.
## Between those edges the factor moves in a straight line across the overlap.
## The giant lamp does not use this factor.
func _sun_cover_factor(sun_dir: Vector3, giant_dir: Vector3) -> float:
	if sun_dir.length_squared() < 0.000001 or giant_dir.length_squared() < 0.000001:
		return 1.0
	var separation := acos(clampf(sun_dir.normalized().dot(giant_dir.normalized()), -1.0, 1.0))
	var scaled_giant_radius := _balance_float(&"giant_radius", 120.0) * (BODY_DRAW_DISTANCE / GIANT_LEGACY_DISTANCE)
	var giant_ang := atan(scaled_giant_radius / BODY_DRAW_DISTANCE)
	var sun_ang := atan(SUN_DISC_RADIUS / BODY_DRAW_DISTANCE)
	var inner := giant_ang - sun_ang
	var outer := giant_ang + sun_ang
	if separation <= inner:
		return 0.0
	if separation >= outer:
		return 1.0
	var width := outer - inner
	if width <= 0.000001:
		return 1.0
	return (separation - inner) / width

func _drive_light(light: DirectionalLight3D, direction: Vector3, full_energy: float, gain: float) -> void:
	# The light faces the live direction. Energy is the configured value times the passed-in gain.
	_orient_light(light, direction)
	light.light_energy = full_energy * gain


func _sphere(radius: float, radial_segments: int, rings: int) -> SphereMesh:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = radial_segments
	sphere.rings = rings
	return sphere

func _unshaded(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material

func _balance_float(key: StringName, fallback: float) -> float:
	var value: Variant = Balance.get(key)
	if value == null:
		return fallback
	return float(value)

func _balance_color(key: StringName, fallback: Color) -> Color:
	var value: Variant = Balance.get(key)
	if value is Color:
		return value
	return fallback

func _player_node() -> Node3D:
	if is_instance_valid(_player) and _player.is_in_group(&"player"):
		return _player
	_player = null
	var tree := get_tree()
	if tree == null:
		return null
	_player = tree.get_first_node_in_group(&"player") as Node3D
	return _player


func _terrain_node() -> Node3D:
	if is_instance_valid(_terrain) and _terrain.is_in_group(&"voxel_terrain"):
		return _terrain
	_terrain = null
	_generator = null
	_have_surface = false
	var tree := get_tree()
	if tree == null:
		return null
	_terrain = tree.get_first_node_in_group(&"voxel_terrain") as Node3D
	return _terrain


func _moon_generator() -> _MoonGenerator:
	if _generator != null and is_instance_valid(_generator):
		return _generator as _MoonGenerator
	_generator = null
	_have_surface = false
	var terrain := _terrain_node()
	if terrain == null or not terrain.has_method(&"get_generator"):
		return null
	var found: Variant = terrain.call(&"get_generator")
	if found is _MoonGenerator:
		_generator = found
		return _generator as _MoonGenerator
	return null


func _environment_sim() -> Node:
	if is_instance_valid(_sim) and _sim.is_in_group(&"environment_sim"):
		return _sim
	_sim = null
	_sim_has_shelter = false
	var tree := get_tree()
	if tree == null:
		return null
	var found := tree.get_first_node_in_group(&"environment_sim")
	if found == null:
		return null
	_sim = found
	_sim_has_shelter = found.has_method(&"shelter_amount")
	return _sim


func _update_ambient_from_shelter() -> void:
	# Constant ambient washes cave corners while shadowed faces stay dark.
	# Lerp toward a cave floor as shelter rises; open surface keeps Balance.ambient_energy.
	if _world_env == null or _world_env.environment == null:
		return
	var shelter := 0.0
	var sim := _environment_sim()
	if sim != null and _sim_has_shelter:
		shelter = clampf(float(sim.call(&"shelter_amount")), 0.0, 1.0)
	var energy := lerpf(Balance.ambient_energy, Balance.ambient_cave_energy, shelter)
	if not is_equal_approx(_world_env.environment.ambient_light_energy, energy):
		_world_env.environment.ambient_light_energy = energy

func _orient_light(light: DirectionalLight3D, direction_to_body: Vector3) -> void:
	# DirectionalLight3D emits along -Z. Point +Z at the body so rays travel inward.
	var z := direction_to_body
	if z.length_squared() < 0.000001:
		z = Vector3.FORWARD
	else:
		z = z.normalized()
	# Replace the side axis only when the cross with up would collapse.
	var reference := Vector3.UP
	var x := reference.cross(z)
	if x.length_squared() < 0.000001:
		reference = Vector3.FORWARD
		x = reference.cross(z)
	if x.length_squared() < 0.000001:
		x = Vector3.RIGHT
		if absf(z.dot(x)) > 0.99:
			x = Vector3.FORWARD
	else:
		x = x.normalized()
	var y := z.cross(x)
	if y.length_squared() < 0.000001:
		y = Vector3.UP
		if absf(z.dot(y)) > 0.99:
			y = Vector3.RIGHT
	else:
		y = y.normalized()
	light.global_basis = Basis(x, y, z)
	light.position = Vector3.ZERO

func _gas_giant_offset(elapsed: float) -> Vector3:
	var tilt := deg_to_rad(GIANT_TILT_DEG)
	# Tilt the orbital axis from +Z toward -Y, so the high point is 15° off straight up toward +Z.
	var axis := Vector3(0.0, -sin(tilt), cos(tilt)).normalized()
	var u := axis.cross(Vector3.UP)
	if u.length_squared() < 0.000001:
		u = axis.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := axis.cross(u).normalized()
	var period := maxf(Balance.giant_period, 0.001)
	var angle := GIANT_PHASE + TAU * (elapsed / period)
	# Orbital direction only. The mesh is placed on the camera ray at BODY_DRAW_DISTANCE.
	return u * cos(angle) + v * sin(angle)

func _elevation_degrees(direction: Vector3) -> float:
	if direction.length_squared() < 0.000001:
		return 0.0
	return rad_to_deg(asin(clampf(direction.normalized().y, -1.0, 1.0)))

func _shared_cycle() -> float:
	# Wrapping on a common multiple keeps both orbital phases exact.
	var day := maxi(1, roundi(Balance.day_length))
	var giant := maxi(1, roundi(Balance.giant_period))
	return float(day / _gcd(day, giant) * giant)

func _gcd(a: int, b: int) -> int:
	var x := absi(a)
	var y := absi(b)
	while y != 0:
		var next := x % y
		x = y
		y = next
	return maxi(1, x)

func _emit_day_night(day: bool) -> void:
	var events := get_node_or_null(^"/root/GameEvents")
	if events == null or not events.has_signal(&"day_night_changed"):
		return
	events.emit_signal(&"day_night_changed", day)
