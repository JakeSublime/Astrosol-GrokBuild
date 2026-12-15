extends Node3D
## Sun, gas giant, and starfield. Keep this node at the world origin.
## Directions are in world space. The rig is not parented to the camera.

const DAY_LENGTH := 480.0
const GIANT_PERIOD := 1200.0
## 480 and 1200 share a 2400s cycle, so wrapping the clock keeps both phases exact.
const CLOCK_CYCLE := 2400.0
const SUN_START_ELEV_DEG := -6.0
const SUN_DAY_ENERGY := 1.1
## Full strength once the body is clearly up; zero this far below the horizon.
const SUN_CLEAR_ELEV_DEG := 4.0
const TWILIGHT_DEPTH_DEG := 8.0
const SUN_DISTANCE := 480.0
const SUN_DISC_RADIUS := 16.0
const SHADOW_DISTANCE := 100.0
const SHADOW_BIAS := 0.06
const SHADOW_NORMAL_BIAS := 2.0
const GIANT_RADIUS := 40.0
const GIANT_DISTANCE := 400.0
const GIANT_TILT_DEG := 25.0
const GIANT_LIGHT_ENERGY := 0.30
## t=0 is about +10° on the western horizon. Angle increases, so the giant sets.
const GIANT_PHASE := -10.0 * PI / 180.0

var _elapsed: float = 0.0
var _sun_dir: Vector3 = Vector3.RIGHT
var _giant_offset: Vector3 = Vector3.UP
var _was_day: bool = false
var _sun: DirectionalLight3D
var _giant_light: DirectionalLight3D
var _giant: MeshInstance3D

func _ready() -> void:
	add_to_group(&"sky_rig")
	_build_sun()
	_build_gas_giant()
	_build_stars()
	_elapsed = 0.0
	_apply_bodies()
	_was_day = is_day()

func _process(delta: float) -> void:
	_elapsed = fposmod(_elapsed + delta, CLOCK_CYCLE)
	_apply_bodies()
	var day_now := is_day()
	if day_now == _was_day:
		return
	_was_day = day_now
	_emit_day_night(day_now)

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

func _build_sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = SUN_DAY_ENERGY
	_configure_shadows(sun)
	add_child(sun)
	_sun = sun

	var sphere := SphereMesh.new()
	sphere.radius = SUN_DISC_RADIUS
	sphere.height = SUN_DISC_RADIUS * 2.0
	sphere.radial_segments = 24
	sphere.rings = 12

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.95, 0.82)

	# Sits on the light's +Z, which is the direction toward the sun.
	# The light itself shines along -Z. The mesh is not a light and has no collision.
	var disc := MeshInstance3D.new()
	disc.name = "SunDisc"
	disc.mesh = sphere
	disc.material_override = material
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	disc.position = Vector3(0.0, 0.0, SUN_DISTANCE)
	sun.add_child(disc)

func _build_gas_giant() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = GIANT_RADIUS
	sphere.height = GIANT_RADIUS * 2.0
	sphere.radial_segments = 32
	sphere.rings = 16

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.35, 0.75, 0.55)

	var giant := MeshInstance3D.new()
	giant.name = "GasGiant"
	giant.mesh = sphere
	giant.material_override = material
	giant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	giant.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(giant)
	_giant = giant

	var light := DirectionalLight3D.new()
	light.name = "GasGiantLight"
	light.light_color = Color(0.40, 0.82, 0.58)
	light.light_energy = GIANT_LIGHT_ENERGY
	_configure_shadows(light)
	add_child(light)
	_giant_light = light

func _build_stars() -> void:
	var panorama := PanoramaSkyMaterial.new()
	panorama.panorama = _make_star_texture()
	panorama.energy_multiplier = 1.0

	var sky := Sky.new()
	sky.sky_material = panorama

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.18, 0.22, 0.34)
	environment.ambient_light_energy = 0.03
	environment.ambient_light_sky_contribution = 0.0

	var world_env := WorldEnvironment.new()
	world_env.name = "Stars"
	world_env.environment = environment
	add_child(world_env)

func _make_star_texture() -> ImageTexture:
	var width := 256
	var height := 128
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.008, 0.01, 0.026, 1.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xA570501
	for _star in 420:
		var x := rng.randi_range(0, width - 1)
		var y := rng.randi_range(0, height - 1)
		var bright := rng.randf_range(0.55, 1.0)
		var tint := rng.randf()
		var color := Color(bright, bright, bright)
		if tint > 0.84:
			color = Color(bright, bright * 0.9, bright * 0.72)
		elif tint < 0.1:
			color = Color(bright * 0.72, bright * 0.84, bright)
		image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)

func _apply_bodies() -> void:
	var sun_angle := deg_to_rad(SUN_START_ELEV_DEG) + TAU * (_elapsed / DAY_LENGTH)
	# Eastern horizon is +X. Negative elevation sits just under that horizon.
	_sun_dir = Vector3(cos(sun_angle), sin(sun_angle), 0.0).normalized()
	_orient_light(_sun, _sun_dir)
	_sun.light_energy = SUN_DAY_ENERGY * _horizon_gain(sun_elevation_degrees())

	_giant_offset = _gas_giant_offset(_elapsed)
	_giant.global_position = _giant_offset
	_orient_light(_giant_light, gas_giant_direction())
	_giant_light.light_energy = GIANT_LIGHT_ENERGY * _horizon_gain(gas_giant_elevation_degrees())

func _horizon_gain(elev_deg: float) -> float:
	if elev_deg >= SUN_CLEAR_ELEV_DEG:
		return 1.0
	if elev_deg <= -TWILIGHT_DEPTH_DEG:
		return 0.0
	var span := SUN_CLEAR_ELEV_DEG + TWILIGHT_DEPTH_DEG
	var t := clampf((elev_deg + TWILIGHT_DEPTH_DEG) / span, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

func _configure_shadows(light: DirectionalLight3D) -> void:
	light.shadow_enabled = true
	light.directional_shadow_max_distance = SHADOW_DISTANCE
	light.shadow_bias = SHADOW_BIAS
	light.shadow_normal_bias = SHADOW_NORMAL_BIAS

func _orient_light(light: DirectionalLight3D, direction_to_body: Vector3) -> void:
	# DirectionalLight3D emits along -Z. Point +Z at the body so rays travel inward.
	var z := direction_to_body.normalized()
	var reference := Vector3.UP
	if absf(z.dot(reference)) > 0.999:
		reference = Vector3.FORWARD
	var x := reference.cross(z).normalized()
	var y := z.cross(x).normalized()
	light.global_basis = Basis(x, y, z)
	light.position = Vector3.ZERO

func _gas_giant_offset(elapsed: float) -> Vector3:
	var tilt := deg_to_rad(GIANT_TILT_DEG)
	# Sun's rotation axis is world Z. Tilt the giant's orbital axis 25° toward +X.
	var axis := Vector3(sin(tilt), 0.0, cos(tilt)).normalized()
	var u := axis.cross(Vector3.UP)
	if u.length_squared() < 0.000001:
		u = axis.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := axis.cross(u).normalized()
	var angle := GIANT_PHASE + TAU * (elapsed / GIANT_PERIOD)
	return (u * cos(angle) + v * sin(angle)) * GIANT_DISTANCE

func _elevation_degrees(direction: Vector3) -> float:
	if direction.length_squared() < 0.000001:
		return 0.0
	return rad_to_deg(asin(clampf(direction.normalized().y, -1.0, 1.0)))

func _emit_day_night(day: bool) -> void:
	var events := get_node_or_null(^"/root/GameEvents")
	if events == null or not events.has_signal(&"day_night_changed"):
		return
	events.emit_signal(&"day_night_changed", day)
