extends Node3D
## Sun, gas giant, and starfield. Keep this node at the world origin.
## Directions are in world space. The rig is not parented to the camera.
## Day length, periods, and light energies live in balance.cfg.
## This node joins the sky_rig group. Call clock_text() for HH:MM.

## Quads sit on the orbital ray, 2500 m from the camera, so they share its horizon.
const BODY_DRAW_DISTANCE := 2500.0
## Apparent size matched a 16 m disc at 480 m. Radius scales with draw distance.
## Drawn 5 percent larger than that match. Eclipse cover uses this same radius.
const SUN_DISC_RADIUS := BODY_DRAW_DISTANCE * (16.0 / 480.0) * 1.05
## Scale puts the sun disc at the bright corona ring, covering the dark inner fringe.
const SUN_CORONA_SCALE := 2.65
## Meters farther from the camera than the surface, so the corona draws behind it.
## The corona stays on the sun ray. The surface is then shifted onto the hole.
const SUN_CORONA_BEHIND_M := 24.0
## sun_corona.png is 1024. Hole center is near (512.3, 506.2). Image y grows downward.
const SUN_CORONA_IMAGE_PX := 1024.0
const SUN_CORONA_IMAGE_CENTER := 512.0
const SUN_CORONA_HOLE_X := 512.3
const SUN_CORONA_HOLE_Y := 506.2
## Balance.giant_radius is the size the giant had at 400 m.
const GIANT_LEGACY_DISTANCE := 400.0
## gas_giant_2.png is 1280 by 720. The planet disc on the center row is 555 px, rings excluded.
const GIANT_IMAGE_WIDTH := 1280.0
const GIANT_IMAGE_HEIGHT := 720.0
const GIANT_PLANET_PIXELS := 555.0
const STARFIELD_PATH := "res://assets/art/skybox/starry sky/starfield.png"
const SUN_SURFACE_PATH := "res://assets/art/skybox/sun/sun_surface.png"
const SUN_CORONA_PATH := "res://assets/art/skybox/sun/sun_corona.png"
const GIANT_TEXTURE_PATH := "res://assets/art/skybox/gas giant/gas_giant_2.png"
## Sun surface keeps a hard cut so black corners do not paint a square.
## Depth-tested so terrain in front of the card hides the disc.
const _SUN_SURFACE_SHADER_CODE := """shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, depth_draw_opaque, depth_test_default;

uniform sampler2D albedo_tex : source_color, filter_linear, repeat_disable;
const float BLACK_CUTOFF = 8.0 / 255.0;

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	if (tex.a < BLACK_CUTOFF || max(tex.r, max(tex.g, tex.b)) < BLACK_CUTOFF) {
		discard;
	}
	ALBEDO = tex.rgb;
}
"""
## Corona is a straight-alpha sample of sun_corona.png. RGB is color, A is coverage.
## Outer fringe near radius 470 of 512 is faded to zero before the card edge.
## Depth-tested so terrain hides the corona. Default depth write keeps the ring
## from covering the nearer sun surface, because transparent pixels do not stamp depth.
const _SUN_CORONA_SHADER_CODE := """shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, blend_mix, depth_draw_opaque, depth_test_default;

uniform sampler2D albedo_tex : source_color, filter_linear, repeat_disable;

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	float pixel_radius = length(UV - vec2(0.5)) * 1024.0;
	// Bright ring sits near radius 190-280. Fringe with leftover alpha sits near 470.
	float edge_fade = 1.0 - smoothstep(400.0, 460.0, pixel_radius);
	ALBEDO = tex.rgb;
	ALPHA = tex.a * edge_fade;
}
"""
## Giant is a straight sample of gas_giant_2.png. Color is the texture RGB; opacity is the texture alpha.
const _GAS_GIANT_SHADER_CODE := """shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, blend_mix, depth_draw_never;

uniform sampler2D albedo_tex : source_color, filter_linear, repeat_disable;

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	float lum = max(tex.r, max(tex.g, tex.b));
	ALBEDO = tex.rgb;
	ALPHA = tex.a * smoothstep(0.0, 48.0 / 255.0, lum);
}
"""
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
## Camera-to-drawn-disc aim the lamp last used. Exposure and glare follow this, not the orbital ray.
var _sun_lamp_dir: Vector3 = Vector3.RIGHT
var _giant_lamp_dir: Vector3 = Vector3.UP
## Last lamp fraction, including eclipse cover on the sun. 0 is dark, 1 is full.
var _sun_lamp_fraction := 0.0
var _giant_lamp_fraction := 0.0
## Surface elevation the lamp last used. Dust timing reads this, not the orbital ray.
var _sun_surface_elev := NAN
var _giant_surface_elev := NAN
var _sun_surface_elev_prev := NAN
var _giant_surface_elev_prev := NAN
## Clock step of the sky update now running. Dust rise and clear use this.
var _dust_clock_delta := 0.0
var _was_day: bool = false
var _sun: DirectionalLight3D
var _sun_surface: MeshInstance3D
var _sun_corona: MeshInstance3D
var _giant_light: DirectionalLight3D
var _giant: MeshInstance3D
var _world_env: WorldEnvironment
var _star_material: ShaderMaterial
var _sun_glare: CanvasLayer
var _terrain_bloom: Node
## Last daylight wash written on the terrain. -1 forces the first write.
var _daylight_wash := -1.0
## One warning when the glare overlay cannot be built or driven.
var _sun_glare_warned := false
## One warning when the terrain bloom overlay cannot be built or driven.
var _terrain_bloom_warned := false
## One warning when daylight wash cannot write the terrain.
var _daylight_wash_warned := false
var _terrain_setup: Node
## One Shader per card kind, built once when that card's material is first made.
var _sky_card_shaders := {}
## One warning when a card asks for a mode this rig does not know.
var _card_mode_warned := false
## One warning per missing sky texture. Not logged again on later frames.
var _texture_warned := {}
## One warning when the sun cannot be seated in the corona hole.
var _sun_seat_warned := false
## One warning per lamp when that lamp's full elevation is not above its start.
static var _bad_sun_span_warned := false
static var _bad_giant_span_warned := false
const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")
const _DustFog := preload("res://scripts/world/dust_fog.gd")
const _SunGlare := preload("res://scripts/ui/sun_glare.gd")
const _TerrainBloom := preload("res://scripts/ui/terrain_bloom.gd")
var _player: Node3D
var _terrain: Node3D
var _generator: RefCounted
var _sim: Node
var _sim_has_shelter := false
var _surface_cell := Vector2i(2147483647, 0)
var _surface_y := 0
var _have_surface := false
var _dust_fog: Node

func _ready() -> void:
	add_to_group(&"sky_rig")
	_clock_cycle = _shared_cycle()
	_build_sun()
	_build_gas_giant()
	_build_stars()
	_build_dust_fog()
	_build_sun_glare()
	_build_terrain_bloom()
	_elapsed = 0.0
	var camera := _tick_camera()
	_apply_bodies(camera)
	_update_ambient_from_shelter()
	_dust_clock_delta = 0.0
	_update_dust_fog(camera)
	_update_daylight_wash_and_glare(camera)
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
	var camera := _tick_camera()
	_apply_bodies(camera)
	_update_ambient_from_shelter()
	_dust_clock_delta = step
	_update_dust_fog(camera)
	_update_daylight_wash_and_glare(camera)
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

## Surface elevation the sun lamp last used. NAN when that point cannot be read.
func sun_surface_elevation_degrees() -> float:
	return _sun_surface_elev

## Surface elevation the giant lamp last used. NAN when that point cannot be read.
func giant_surface_elevation_degrees() -> float:
	return _giant_surface_elev

## True when the sun surface elevation rose since the previous sky update.
func sun_is_rising() -> bool:
	if is_nan(_sun_surface_elev) or is_nan(_sun_surface_elev_prev):
		return false
	return _sun_surface_elev > _sun_surface_elev_prev + 0.0001

## True when the giant surface elevation rose since the previous sky update.
func giant_is_rising() -> bool:
	if is_nan(_giant_surface_elev) or is_nan(_giant_surface_elev_prev):
		return false
	return _giant_surface_elev > _giant_surface_elev_prev + 0.0001

## Sky clock seconds. Dust rise prefers this clock over hardcoded span seconds.
func sky_elapsed() -> float:
	return _elapsed

func sun_direction() -> Vector3:
	return _sun_dir

func gas_giant_direction() -> Vector3:
	if _giant_offset.length_squared() < 0.000001:
		return Vector3.UP
	return _giant_offset.normalized()

## Camera-to-drawn-sun ray the sun lamp aims along. Orbital ray if that aim is missing.
func sun_lamp_direction() -> Vector3:
	if _sun_lamp_dir.length_squared() < 0.000001:
		return _sun_dir
	return _sun_lamp_dir

## Camera-to-drawn-giant ray the giant lamp aims along.
func giant_lamp_direction() -> Vector3:
	if _giant_lamp_dir.length_squared() < 0.000001:
		return gas_giant_direction()
	return _giant_lamp_dir

## Horizon span times eclipse cover. Same fraction the sun lamp energy uses.
func sun_lamp_fraction() -> float:
	return _sun_lamp_fraction

## Horizon span the giant lamp energy uses. The giant has no eclipse cover.
func giant_lamp_fraction() -> float:
	return _giant_lamp_fraction

## Surface height the lamp elevation already caches under the player. No new sample.
func cached_surface_height() -> float:
	return float(_surface_y)

func has_cached_surface() -> bool:
	return _have_surface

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

	# Sibling of the lamp, so hiding the light does not hide the quads.
	# Corona is the larger card. The surface matches the drawn disc diameter.
	var surface_size := Vector2(SUN_DISC_RADIUS, SUN_DISC_RADIUS) * 2.0
	_sun_corona = _make_sky_card("SunCorona", SUN_CORONA_PATH, "sun corona", surface_size * SUN_CORONA_SCALE, &"SunCorona")
	_sun_surface = _make_sky_card("SunSurface", SUN_SURFACE_PATH, "sun surface", surface_size, &"SunSurface")

func _build_gas_giant() -> void:
	var legacy_radius := _balance_float(&"giant_radius", 120.0)
	var sphere_radius := legacy_radius * (BODY_DRAW_DISTANCE / GIANT_LEGACY_DISTANCE)
	# The planet disc matches the old sphere's diameter. The quad is wider
	# because the picture includes the rings.
	var planet_diameter := sphere_radius * 2.0
	var quad_width := planet_diameter * (GIANT_IMAGE_WIDTH / GIANT_PLANET_PIXELS)
	var quad_height := quad_width * (GIANT_IMAGE_HEIGHT / GIANT_IMAGE_WIDTH)
	_giant = _make_sky_card("GasGiant", GIANT_TEXTURE_PATH, "gas giant", Vector2(quad_width, quad_height), &"GasGiant")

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
	# The starfield turns with the sun. One basis uniform, set where the sun
	# direction is written. A missing texture keeps the flat night color.
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/world/star_sky.gdshader")
	_star_material = material
	material.set_shader_parameter(&"star_lock", Basis.IDENTITY)
	var starfield := _load_sky_texture(STARFIELD_PATH, "starfield")
	if starfield == null:
		material.set_shader_parameter(&"has_starfield", false)
	else:
		material.set_shader_parameter(&"starfield", starfield)
		material.set_shader_parameter(&"has_starfield", true)
		var starfield_height := starfield.get_height()
		if starfield_height == 0:
			starfield_height = 4096
		material.set_shader_parameter(&"starfield_height", float(starfield_height))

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


func _build_dust_fog() -> void:
	var fog := _DustFog.new()
	fog.name = "DustFog"
	add_child(fog)
	_dust_fog = fog
	fog.build(_world_env)


func _build_sun_glare() -> void:
	if _sun_glare != null:
		return
	var glare := CanvasLayer.new()
	glare.set_script(_SunGlare)
	add_child(glare)
	_sun_glare = glare
	if not _sun_glare.has_method(&"apply_sun_glare"):
		_warn_sun_glare_once("Sky sun glare overlay is missing apply_sun_glare.")


func _build_terrain_bloom() -> void:
	if _terrain_bloom != null:
		return
	var bloom := Node.new()
	bloom.set_script(_TerrainBloom)
	add_child(bloom)
	_terrain_bloom = bloom
	if not _terrain_bloom.has_method(&"apply_terrain_bloom"):
		_warn_terrain_bloom_once("Sky terrain bloom overlay is missing apply_terrain_bloom.")


func _tick_camera() -> Camera3D:
	var viewport := get_viewport()
	if viewport == null:
		return null
	return viewport.get_camera_3d()


func _apply_bodies(camera: Camera3D) -> void:
	_sun_surface_elev_prev = _sun_surface_elev
	_giant_surface_elev_prev = _giant_surface_elev
	var day_length := maxf(Balance.day_length, 0.001)
	var sun_angle := deg_to_rad(Balance.sun_start_elevation) + TAU * (_elapsed / day_length)
	# Eastern horizon is +X. The path leans toward +Z, so noon is SUN_TILT_DEG off straight up.
	var sun_tilt := deg_to_rad(SUN_TILT_DEG)
	var sun_sin := sin(sun_angle)
	_sun_dir = Vector3(cos(sun_angle), sun_sin * cos(sun_tilt), sun_sin * sin(sun_tilt)).normalized()
	# Same day angle as the sun direction. One uniform, not a walk of the world.
	if _star_material != null:
		_star_material.set_shader_parameter(&"star_lock", _star_lock_basis(sun_angle, sun_tilt))
	_giant_offset = _gas_giant_offset(_elapsed)

	var giant_dir := gas_giant_direction()
	_place_sky_quad(_sun_corona, camera, _sun_dir, SUN_CORONA_BEHIND_M)
	_place_sky_quad(_sun_surface, camera, _sun_dir, 0.0)
	_seat_sun_surface_in_corona_hole(camera)
	_place_sky_quad(_giant, camera, giant_dir, 0.0)

	var sun_cover := _sun_cover_factor(_sun_dir, giant_dir)
	_drive_visible_light(_sun, _sun_surface.global_position, _sun_dir, Balance.sun_light_energy, camera, &"sun", sun_cover)
	_drive_visible_light(_giant_light, _giant.global_position, giant_dir, Balance.giant_light_energy, camera, &"giant", 1.0)

func _drive_visible_light(light: DirectionalLight3D, disc_global: Vector3, orbital_dir: Vector3, full_energy: float, camera: Camera3D, lamp_name: StringName, cover_factor: float) -> void:
	# The disc stays on the live orbital ray. Lamp energy uses that drawn disc's surface elevation.
	# Aim is the camera-to-disc ray. Fog, glare, heat, and radiation read that same aim and this lamp fraction.
	# The sun cover factor is how much of the sun disc is still outside the giant.
	var aim := orbital_dir
	if camera != null:
		aim = disc_global - camera.global_position
	var elev := _surface_elevation_degrees(disc_global)
	_store_surface_elevation(lamp_name, elev)
	var fraction := 0.0
	if not is_nan(elev):
		fraction = _lamp_fraction(elev, lamp_name)
	fraction *= cover_factor
	_store_lamp_aim(lamp_name, aim, orbital_dir, fraction)
	# Energy is the configured value times the elevation fraction and the cover factor.
	_drive_light(light, aim, full_energy, fraction)
	var energy := light.light_energy
	light.visible = energy > 0.0
	light.shadow_enabled = energy > 0.0


## Keep the aim and fraction the lamp just used, so fog, glare, heat, and radiation can read the same light.
func _store_lamp_aim(lamp_name: StringName, aim: Vector3, orbital_dir: Vector3, fraction: float) -> void:
	var stored := aim
	if stored.length_squared() < 0.000001:
		stored = orbital_dir
	if stored.length_squared() < 0.000001:
		stored = Vector3.RIGHT if lamp_name == &"sun" else Vector3.UP
	else:
		stored = stored.normalized()
	if lamp_name == &"sun":
		_sun_lamp_dir = stored
		_sun_lamp_fraction = clampf(fraction, 0.0, 1.0)
	elif lamp_name == &"giant":
		_giant_lamp_dir = stored
		_giant_lamp_fraction = clampf(fraction, 0.0, 1.0)


func _store_surface_elevation(lamp_name: StringName, elev: float) -> void:
	if lamp_name == &"sun":
		_sun_surface_elev = elev
	elif lamp_name == &"giant":
		_giant_surface_elev = elev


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


func _quad(size: Vector2) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = size
	return quad


func _make_sky_card(node_name: String, path: String, label: String, size: Vector2, mode: StringName) -> MeshInstance3D:
	var body := MeshInstance3D.new()
	body.name = node_name
	body.mesh = _quad(size)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var texture := _load_sky_texture(path, label)
	if texture == null:
		body.visible = false
	else:
		body.material_override = _sky_card_material(texture, mode)
	add_child(body)
	return body


func _sky_card_material(texture: Texture2D, mode: StringName) -> ShaderMaterial:
	var shader: Shader = _sky_card_shaders.get(mode) as Shader
	if shader == null:
		shader = Shader.new()
		shader.code = _sky_card_shader_code(mode)
		_sky_card_shaders[mode] = shader
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter(&"albedo_tex", texture)
	return material


func _sky_card_shader_code(mode: StringName) -> String:
	if mode == &"SunSurface":
		return _SUN_SURFACE_SHADER_CODE
	if mode == &"SunCorona":
		return _SUN_CORONA_SHADER_CODE
	if mode == &"GasGiant":
		return _GAS_GIANT_SHADER_CODE
	_warn_sky_card_mode(mode)
	return _SUN_SURFACE_SHADER_CODE


func _warn_sky_card_mode(mode: StringName) -> void:
	if _card_mode_warned:
		return
	_card_mode_warned = true
	var message := "Sky card shader mode %s is not SunSurface, SunCorona, or GasGiant. Using the sun surface cut." % mode
	push_warning(message)
	var file := FileAccess.open("res://temp/game.log", FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open("res://temp/game.log", FileAccess.WRITE)
	else:
		file.seek_end()
	if file == null:
		return
	file.store_line(message)
	file.close()


func _load_sky_texture(path: String, label: String) -> Texture2D:
	var image := Image.new()
	var err := image.load(path)
	if err != OK:
		_warn_texture_once(path, label, err)
		return null
	return ImageTexture.create_from_image(image)


func _warn_texture_once(path: String, label: String, err: Error) -> void:
	if _texture_warned.has(path):
		return
	_texture_warned[path] = true
	if label == "starfield":
		push_warning("Sky starfield failed to load (%s), error %d. Using a flat night color." % [path, err])
	else:
		push_warning("Sky %s failed to load (%s), error %d. That card stays hidden." % [label, path, err])


## Inverse of the sun's day rotation. The live sun direction lands on +X,
## which is one fixed starfield UV, so the field turns with the sun.
func _star_lock_basis(sun_angle: float, sun_tilt: float) -> Basis:
	var axis := Vector3(0.0, -sin(sun_tilt), cos(sun_tilt))
	if axis.length_squared() < 0.000001:
		axis = Vector3.UP
	else:
		axis = axis.normalized()
	return Basis(axis, -sun_angle)


func _place_sky_quad(body: MeshInstance3D, camera: Camera3D, orbital_dir: Vector3, extra_distance: float) -> void:
	if body == null:
		return
	var direction := orbital_dir
	if direction.length_squared() < 0.000001:
		direction = Vector3.UP
	else:
		direction = direction.normalized()
	var distance := BODY_DRAW_DISTANCE + extra_distance
	if camera == null:
		body.global_position = direction * distance
		return
	body.global_position = camera.global_position + direction * distance
	_face_camera(body, camera)


## QuadMesh faces +Z. Model-front look_at points that face at the camera.
## The up axis swaps only when it would lie on the look direction.
func _face_camera(body: Node3D, camera: Camera3D) -> void:
	var to_camera := camera.global_position - body.global_position
	if to_camera.length_squared() < 0.000001:
		return
	var up := Vector3.UP
	if absf(to_camera.normalized().dot(up)) > 0.9999:
		up = Vector3.FORWARD
	body.look_at(camera.global_position, up, true)


## After both sun cards face the camera, move the surface onto the corona hole.
## Uses the corona card's local up and right, so the seat holds while the sun rises.
## Runs with the sky cards because those axes are only known after they face the camera.
func _seat_sun_surface_in_corona_hole(camera: Camera3D) -> void:
	if camera == null:
		return
	if _sun_surface == null or _sun_corona == null:
		_warn_sun_seat_once("Sky sun seat skipped: sun surface or corona card is missing.")
		return
	var corona_quad := _sun_corona.mesh as QuadMesh
	if corona_quad == null:
		_warn_sun_seat_once("Sky sun seat skipped: corona mesh is not a QuadMesh.")
		return
	var card_up := _sun_corona.global_transform.basis.y
	var card_right := _sun_corona.global_transform.basis.x
	if card_up.length_squared() < 0.000001 or card_right.length_squared() < 0.000001:
		_warn_sun_seat_once("Sky sun seat skipped: corona card axes collapsed after facing the camera.")
		return
	card_up = card_up.normalized()
	card_right = card_right.normalized()
	var hole_up := (SUN_CORONA_IMAGE_CENTER - SUN_CORONA_HOLE_Y) / SUN_CORONA_IMAGE_PX
	var hole_right := (SUN_CORONA_HOLE_X - SUN_CORONA_IMAGE_CENTER) / SUN_CORONA_IMAGE_PX
	_sun_surface.global_position += card_up * (hole_up * corona_quad.size.y) + card_right * (hole_right * corona_quad.size.x)


func _warn_sun_seat_once(message: String) -> void:
	if _sun_seat_warned:
		return
	_sun_seat_warned = true
	push_warning(message)
	var file := FileAccess.open("res://temp/game.log", FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open("res://temp/game.log", FileAccess.WRITE)
	else:
		file.seek_end()
	if file == null:
		return
	file.store_line(message)
	file.close()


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
	_terrain_setup = null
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


## Dust amount rides the sky update. Target is sky radiation from the lamp
## fractions, including eclipse cover. The player's body rads are not used.
func _update_dust_fog(camera: Camera3D) -> void:
	if _dust_fog == null or not _dust_fog.has_method(&"update_fog"):
		return
	_dust_fog.call(
		&"update_fog",
		_sun_lamp_fraction,
		_giant_lamp_fraction,
		sun_lamp_direction(),
		giant_lamp_direction(),
		_dust_clock_delta,
		camera
	)


## Daylight wash and look-at-sun glare. Same sky update as the lamps. No world walk.
## Wash follows the sun lamp fraction and fades with shelter so a cave stays dark.
## The wash is written on the terrain. Shared glow and adjustment stay off so the
## skybox, stars, sun cards, corona, and gas giant keep their own color.
func _update_daylight_wash_and_glare(camera: Camera3D) -> void:
	var shelter := 0.0
	var sim := _environment_sim()
	if sim != null and _sim_has_shelter:
		shelter = clampf(float(sim.call(&"shelter_amount")), 0.0, 1.0)
	_apply_daylight_wash(_sun_lamp_fraction, shelter)
	var wash := clampf(_sun_lamp_fraction, 0.0, 1.0) * (1.0 - clampf(shelter, 0.0, 1.0))
	_apply_terrain_bloom(camera, wash)
	if _sun_glare == null:
		_warn_sun_glare_once("Sky sun glare overlay was not built.")
		return
	if not _sun_glare.has_method(&"apply_sun_glare"):
		_warn_sun_glare_once("Sky sun glare overlay is missing apply_sun_glare.")
		return
	# Aura hide is the overlay's drawn-depth test at the sun. No voxel ray.
	_sun_glare.call(&"apply_sun_glare", camera, sun_lamp_direction(), _sun_lamp_fraction, shelter)


## Faint aura around sunlit faces. Same wash as the terrain. Headless does not build the overlay.
func _apply_terrain_bloom(camera: Camera3D, wash: float) -> void:
	if _terrain_bloom == null:
		_warn_terrain_bloom_once("Sky terrain bloom overlay was not built.")
		return
	if not _terrain_bloom.has_method(&"apply_terrain_bloom"):
		_warn_terrain_bloom_once("Sky terrain bloom overlay is missing apply_terrain_bloom.")
		return
	_terrain_bloom.call(&"apply_terrain_bloom", camera, wash)


## Harsh daylight while the sun lamp is up: sunlit ground brighter, ice brighter still,
## shadows still dark. Sun light energy stays Balance.sun_light_energy.
## The gas giant does not drive this wash. Night and full shelter restore the unwashed ground.
func _apply_daylight_wash(lamp_fraction: float, shelter: float) -> void:
	_keep_frame_wash_off()
	var wash := clampf(lamp_fraction, 0.0, 1.0) * (1.0 - clampf(shelter, 0.0, 1.0))
	if is_equal_approx(_daylight_wash, wash):
		return
	var setup := _terrain_setup_node()
	if setup == null or not setup.has_method(&"set_terrain_wash"):
		_warn_daylight_wash_once("Sky daylight wash skipped: TerrainSetup cannot take the ground wash.")
		return
	_daylight_wash = wash
	setup.call(&"set_terrain_wash", wash)


## Glow and adjustment wash the whole frame, including the sky. Keep both off.
## Skip a field that already holds the off value.
func _keep_frame_wash_off() -> void:
	if _world_env == null or _world_env.environment == null:
		return
	var environment := _world_env.environment
	if environment.glow_enabled:
		environment.glow_enabled = false
	if environment.adjustment_enabled:
		environment.adjustment_enabled = false
	if not is_equal_approx(environment.adjustment_brightness, 1.0):
		environment.adjustment_brightness = 1.0
	if not is_equal_approx(environment.adjustment_contrast, 1.0):
		environment.adjustment_contrast = 1.0
	if not is_equal_approx(environment.adjustment_saturation, 1.0):
		environment.adjustment_saturation = 1.0
	if not is_equal_approx(environment.glow_intensity, 0.8):
		environment.glow_intensity = 0.8
	if not is_equal_approx(environment.glow_bloom, 0.0):
		environment.glow_bloom = 0.0
	if not is_equal_approx(environment.glow_hdr_threshold, 1.0):
		environment.glow_hdr_threshold = 1.0
	if not is_equal_approx(environment.glow_hdr_scale, 2.0):
		environment.glow_hdr_scale = 2.0
	if not is_equal_approx(environment.glow_strength, 1.0):
		environment.glow_strength = 1.0


func _terrain_setup_node() -> Node:
	if is_instance_valid(_terrain_setup):
		return _terrain_setup
	_terrain_setup = null
	var terrain := _terrain_node()
	if terrain == null:
		return null
	_terrain_setup = terrain.get_node_or_null(^"TerrainSetup")
	return _terrain_setup


func _warn_terrain_bloom_once(message: String) -> void:
	if _terrain_bloom_warned:
		return
	_terrain_bloom_warned = true
	push_warning(message)
	_append_game_log(message)


func _warn_sun_glare_once(message: String) -> void:
	if _sun_glare_warned:
		return
	_sun_glare_warned = true
	push_warning(message)
	_append_game_log(message)


func _warn_daylight_wash_once(message: String) -> void:
	if _daylight_wash_warned:
		return
	_daylight_wash_warned = true
	push_warning(message)
	_append_game_log(message)


func _append_game_log(message: String) -> void:
	var file := FileAccess.open("res://temp/game.log", FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open("res://temp/game.log", FileAccess.WRITE)
	else:
		file.seek_end()
	if file == null:
		return
	file.store_line(message)
	file.close()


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
