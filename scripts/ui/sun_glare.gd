extends CanvasLayer
## Screen glare when the camera looks at the drawn sun.
## The sky update calls apply_sun_glare. This node does not walk the world.
## The sunshade fade amount scales the glare cut. Parked up keeps the current glare.
## Fully down multiplies strength by 0.2. During the slide the cut follows that amount.
## Godot 4.8 canvas_item shaders cannot sample hint_depth_texture, so a window
## draws the same aura on a spatial overlay that reads the frame depth at 30
## points around the rim of the drawn sun disc.
## The headless dummy renderer access-violates on that depth sample, so the
## headless check keeps the canvas overlay and does not build the spatial pass.
## Godot 4.8 rejects return in fragment(). A return there failed to compile the
## look-at-sun depth shader, and looking toward the sun blacked the view. Keep
## that return out. The skip of the 30 rim samples uses if/else.

const _GameLog := preload("res://scripts/debug/game_log.gd")
## Drawn disc sits this far along the look ray, matching the sky cards.
const _SUN_DRAW_DISTANCE := 2500.0
## Same drawn disc radius as sky_rig SUN_DISC_RADIUS. Glow uses the disc, not the corona.
const _SUN_DISC_RADIUS := _SUN_DRAW_DISTANCE * (16.0 / 480.0) * 1.05
## Hide when drawn geometry is nearer than the sun card by more than this.
const _DEPTH_MARGIN_M := 8.0
## Full glare cut while the sunshade is fully down. Shade up keeps the current glare.
const _SUNSHADE_GLARE_FACTOR := 0.2

const _GLARE_SHADER_CODE := """shader_type canvas_item;
render_mode blend_mix;

uniform vec2 sun_uv = vec2(0.5, 0.5);
uniform float strength = 0.0;
uniform float aspect = 1.777;

void fragment() {
	vec2 delta = UV - sun_uv;
	delta.x *= aspect;
	float radius = length(delta);
	float core = exp(-radius * radius * 28.0);
	float halo = exp(-radius * 8.0);
	float alpha = clamp(strength * (core * 1.15 + halo * 0.62) * (2.0 / 3.0), 0.0, 0.94 * (2.0 / 3.0));
	COLOR = vec4(1.0, 0.97, 0.90, alpha);
}
"""

## Same aura look as the canvas overlay. Depth at 30 rim points scales the glow.
## INV_PROJECTION_MATRIX and SCREEN_UV are valid only in fragment(), so the 30-point
## loop and the drawn-depth reconstruction stay there. No helper names that builtin.
## Godot 4.8 rejects return in fragment(). A return there failed to compile the
## look-at-sun depth shader, and looking toward the sun blacked the view. Keep
## that return out. The skip of the 30 rim samples uses if/else.
const _DEPTH_GLARE_SHADER_CODE := """shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled, blend_mix, depth_draw_never, depth_test_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec2 sun_uv = vec2(0.5, 0.5);
uniform float sun_radius_uv = 0.05;
uniform float strength = 0.0;
uniform float aspect = 1.777;
uniform float sun_card_m = 2500.0;
uniform float camera_near = 0.05;
uniform float camera_far = 4000.0;
uniform float depth_margin_m = 8.0;

void fragment() {
	vec2 delta = SCREEN_UV - sun_uv;
	delta.x *= aspect;
	float radius = length(delta);
	float core = exp(-radius * radius * 28.0);
	float halo = exp(-radius * 8.0);
	float glow = (core * 1.15 + halo * 0.62) * (2.0 / 3.0);
	// Godot 4.8 rejects return in fragment(). A return there failed to compile
	// the look-at-sun depth shader, and looking toward the sun blacked the view.
	// Keep that return out. The skip of the 30 rim samples uses if/else.
	// Full 30-point glow still cannot light this pixel. Skip the rim depth samples.
	if (strength * glow < 0.00001) {
		ALBEDO = vec3(1.0, 0.97, 0.90);
		ALPHA = 0.0;
	} else {
		float visible_points = 0.0;
		float near_m = max(camera_near, 0.0001);
		float far_m = max(camera_far, near_m + 0.0001);
		float reverse_scale = near_m * far_m;
		float reverse_span = far_m - near_m;
		for (int i = 0; i < 30; i++) {
			float angle = float(i) * 6.28318530718 / 30.0;
			vec2 sample_uv = sun_uv + vec2(cos(angle) * sun_radius_uv / max(aspect, 0.01), sin(angle) * sun_radius_uv);
			if (sample_uv.x >= 0.0 && sample_uv.x <= 1.0 && sample_uv.y >= 0.0 && sample_uv.y <= 1.0) {
				float raw_depth = texture(depth_texture, sample_uv).x;
				vec3 ndc = vec3(sample_uv * 2.0 - 1.0, raw_depth);
				vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
				view.xyz /= view.w;
				float drawn_m = length(view.xyz);
				if (drawn_m <= 0.0) {
					drawn_m = reverse_scale / (near_m + raw_depth * reverse_span);
				}
				if (drawn_m + depth_margin_m >= sun_card_m) {
					visible_points += 1.0;
				}
			}
		}
		float aura = strength * (visible_points / 30.0);
		float alpha = clamp(aura * glow, 0.0, 0.94 * (2.0 / 3.0));
		ALBEDO = vec3(1.0, 0.97, 0.90);
		ALPHA = alpha;
	}
}
"""

var _overlay: ColorRect
var _material: ShaderMaterial
var _depth_overlay: MeshInstance3D
var _depth_material: ShaderMaterial
var _depth_quad: QuadMesh
var _placed_camera: Camera3D
var _placed_fov := -1.0
var _placed_near := -1.0
var _placed_aspect := -1.0
var _last_sun_uv := Vector2(-1.0, -1.0)
var _last_strength := -1.0
var _last_aspect := -1.0
var _last_depth_sun_uv := Vector2(-1.0, -1.0)
var _last_sun_radius_uv := -1.0
var _last_depth_strength := -1.0
var _last_depth_aspect := -1.0
var _last_near := -1.0
var _last_far := -1.0
## One warning when the overlay cannot be built.
var _build_warned := false
## One warning when a glare apply is missing the camera or the sun direction.
var _apply_warned := false
## One warning when the window depth overlay cannot be built.
var _depth_warned := false
## Cached player from group player. Looked up again only when the cache is gone.
var _player: Node


func _ready() -> void:
	name = "SunGlare"
	layer = 4
	follow_viewport_enabled = false
	_build_overlay()
	if _can_sample_scene_depth():
		_build_depth_overlay()


## camera look against the drawn sun. lamp_fraction already includes eclipse cover.
## shelter 1 hides the glare so a closed cave is not blinded through rock.
func apply_sun_glare(camera: Camera3D, sun_dir: Vector3, lamp_fraction: float, shelter: float) -> void:
	if _overlay == null or _material == null:
		_warn_once("Sun glare overlay is missing, so the look-at-sun wash cannot draw.", true)
		return
	var lamp := clampf(lamp_fraction, 0.0, 1.0)
	var cover := clampf(shelter, 0.0, 1.0)
	if camera == null or lamp <= 0.001 or cover >= 0.999:
		_hide_overlay()
		if camera == null and lamp > 0.001:
			_warn_apply_once("Sun glare skipped: no camera while the sun lamp is up.")
		return
	if sun_dir.length_squared() < 0.000001:
		_hide_overlay()
		_warn_apply_once("Sun glare skipped: drawn sun direction collapsed.")
		return
	var direction := sun_dir.normalized()
	var look := -camera.global_transform.basis.z
	if look.length_squared() < 0.000001:
		_hide_overlay()
		_warn_apply_once("Sun glare skipped: camera look axis collapsed.")
		return
	look = look.normalized()
	var facing := look.dot(direction)
	if facing <= 0.0:
		_hide_overlay()
		return
	var viewport := get_viewport()
	if viewport == null:
		_hide_overlay()
		_warn_apply_once("Sun glare skipped: viewport is missing.")
		return
	var view_size := viewport.get_visible_rect().size
	if view_size.x < 1.0 or view_size.y < 1.0:
		_hide_overlay()
		_warn_apply_once("Sun glare skipped: viewport size is empty.")
		return
	var sun_point := camera.global_position + direction * _SUN_DRAW_DISTANCE
	if camera.is_position_behind(sun_point):
		_hide_overlay()
		return
	var screen := camera.unproject_position(sun_point)
	var sun_uv := Vector2(screen.x / view_size.x, screen.y / view_size.y)
	# Wide enough that looking near the sun still glares; peak when the look is on the disc.
	var look_weight := pow(clampf(facing, 0.0, 1.0), 1.55)
	look_weight = lerpf(look_weight, 1.0, pow(clampf(facing, 0.0, 1.0), 10.0))
	var strength := lamp * look_weight * (1.0 - cover)
	var shade_amount := _sunshade_amount()
	if shade_amount > 0.0:
		strength *= lerpf(1.0, _SUNSHADE_GLARE_FACTOR, shade_amount)
	if strength <= 0.01:
		_hide_overlay()
		return
	var aspect := view_size.x / view_size.y
	if _last_sun_uv != sun_uv:
		_material.set_shader_parameter(&"sun_uv", sun_uv)
		_last_sun_uv = sun_uv
	if not is_equal_approx(_last_strength, strength):
		_material.set_shader_parameter(&"strength", strength)
		_last_strength = strength
	if not is_equal_approx(_last_aspect, aspect):
		_material.set_shader_parameter(&"aspect", aspect)
		_last_aspect = aspect
	if _depth_overlay != null and _depth_material != null:
		var sun_radius_uv := _sun_disc_radius_uv(camera, direction, view_size, sun_uv)
		if sun_radius_uv <= 0.0:
			_hide_overlay()
			return
		_place_depth_overlay(camera, aspect)
		if _last_depth_sun_uv != sun_uv:
			_depth_material.set_shader_parameter(&"sun_uv", sun_uv)
			_last_depth_sun_uv = sun_uv
		if not is_equal_approx(_last_sun_radius_uv, sun_radius_uv):
			_depth_material.set_shader_parameter(&"sun_radius_uv", sun_radius_uv)
			_last_sun_radius_uv = sun_radius_uv
		if not is_equal_approx(_last_depth_strength, strength):
			_depth_material.set_shader_parameter(&"strength", strength)
			_last_depth_strength = strength
		if not is_equal_approx(_last_depth_aspect, aspect):
			_depth_material.set_shader_parameter(&"aspect", aspect)
			_last_depth_aspect = aspect
		if not is_equal_approx(_last_near, camera.near):
			_depth_material.set_shader_parameter(&"camera_near", camera.near)
			_last_near = camera.near
		if not is_equal_approx(_last_far, camera.far):
			_depth_material.set_shader_parameter(&"camera_far", camera.far)
			_last_far = camera.far
		_depth_overlay.visible = true
		_overlay.visible = false
	else:
		_overlay.visible = true


## Drawn sun disc radius in vertical screen UV. The 30 glow points sit on this rim.
## World up projected onto the camera is the usual vertical. Camera up is the zenith fallback.
## A top limb behind the camera returns 0 so the glow hides.
func _sun_disc_radius_uv(camera: Camera3D, direction: Vector3, view_size: Vector2, sun_uv: Vector2) -> float:
	var sun_center := camera.global_position + direction * _SUN_DRAW_DISTANCE
	var vertical := _sun_disc_vertical(camera, direction)
	var top_point := sun_center + vertical * _SUN_DISC_RADIUS
	if camera.is_position_behind(top_point):
		return 0.0
	var top_uv := _world_to_screen_uv(camera, top_point, view_size)
	return absf(top_uv.y - sun_uv.y)


func _sun_disc_vertical(camera: Camera3D, direction: Vector3) -> Vector3:
	var look := -camera.global_transform.basis.z
	if look.length_squared() < 0.000001:
		look = direction
	else:
		look = look.normalized()
	var vertical := Vector3.UP - look * Vector3.UP.dot(look)
	if vertical.length_squared() < 0.000001:
		vertical = camera.global_transform.basis.y
	# Keep the limb axis on the camera-facing disc.
	vertical = vertical - direction * vertical.dot(direction)
	if vertical.length_squared() < 0.000001:
		vertical = camera.global_transform.basis.y - direction * camera.global_transform.basis.y.dot(direction)
	if vertical.length_squared() < 0.000001:
		_warn_apply_once("Sun glare disc vertical collapsed, so camera right is the limb axis.")
		vertical = camera.global_transform.basis.x
	if vertical.length_squared() < 0.000001:
		return Vector3.UP
	return vertical.normalized()


func _world_to_screen_uv(camera: Camera3D, world_point: Vector3, view_size: Vector2) -> Vector2:
	if camera.is_position_behind(world_point):
		return Vector2(-1.0, -1.0)
	var screen := camera.unproject_position(world_point)
	return Vector2(screen.x / view_size.x, screen.y / view_size.y)


## 0 while the sunshade is parked up, 1 while it is fully down.
## Missing player keeps the current glare. Prefer the faded amount; fall back
## to the down bool only when the amount method is missing.
func _sunshade_amount() -> float:
	var player := _player_node()
	if player == null:
		return 0.0
	if player.has_method(&"sunshade_amount"):
		return clampf(float(player.call(&"sunshade_amount")), 0.0, 1.0)
	if player.has_method(&"is_sunshade_down") and bool(player.call(&"is_sunshade_down")):
		return 1.0
	return 0.0


func _player_node() -> Node:
	if is_instance_valid(_player) and _player.is_in_group(&"player"):
		return _player
	_player = null
	var tree := get_tree()
	if tree == null:
		return null
	_player = tree.get_first_node_in_group(&"player")
	return _player


func _can_sample_scene_depth() -> bool:
	if OS.has_feature("headless"):
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return RenderingServer.get_rendering_device() != null


func _build_overlay() -> void:
	if _overlay != null:
		return
	var shader := Shader.new()
	shader.code = _GLARE_SHADER_CODE
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter(&"strength", 0.0)
	_overlay = ColorRect.new()
	_overlay.name = "SunGlareRect"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.focus_mode = Control.FOCUS_NONE
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.material = _material
	_overlay.color = Color(1, 1, 1, 1)
	_overlay.visible = false
	add_child(_overlay)


func _build_depth_overlay() -> void:
	if _depth_overlay != null:
		return
	var shader := Shader.new()
	shader.code = _DEPTH_GLARE_SHADER_CODE
	_depth_material = ShaderMaterial.new()
	_depth_material.shader = shader
	_depth_material.render_priority = 100
	_depth_material.set_shader_parameter(&"strength", 0.0)
	_depth_material.set_shader_parameter(&"sun_card_m", _SUN_DRAW_DISTANCE)
	_depth_material.set_shader_parameter(&"camera_near", 0.05)
	_depth_material.set_shader_parameter(&"camera_far", 4000.0)
	_depth_material.set_shader_parameter(&"depth_margin_m", _DEPTH_MARGIN_M)
	_depth_quad = QuadMesh.new()
	_depth_quad.size = Vector2(1.0, 1.0)
	_depth_overlay = MeshInstance3D.new()
	_depth_overlay.name = "SunGlareDepthQuad"
	_depth_overlay.mesh = _depth_quad
	_depth_overlay.material_override = _depth_material
	_depth_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_depth_overlay.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_depth_overlay.extra_cull_margin = 16.0
	_depth_overlay.visible = false
	var host := get_parent()
	if host == null:
		_warn_depth_once("Sun glare depth overlay skipped: sky rig parent is missing.")
		_depth_overlay = null
		_depth_material = null
		return
	host.add_child(_depth_overlay)


func _place_depth_overlay(camera: Camera3D, aspect: float) -> void:
	if _depth_overlay == null or _depth_quad == null:
		return
	if (
		_placed_camera == camera
		and _depth_overlay.get_parent() == camera
		and is_equal_approx(_placed_fov, camera.fov)
		and is_equal_approx(_placed_near, camera.near)
		and is_equal_approx(_placed_aspect, aspect)
	):
		return
	if _depth_overlay.get_parent() != camera:
		var old_parent := _depth_overlay.get_parent()
		if old_parent != null:
			old_parent.remove_child(_depth_overlay)
		camera.add_child(_depth_overlay)
	var dist := maxf(camera.near * 4.0, 0.2)
	var half_h := tan(deg_to_rad(camera.fov) * 0.5) * dist
	var half_w := half_h * maxf(aspect, 0.01)
	_depth_quad.size = Vector2(half_w * 2.2, half_h * 2.2)
	_depth_overlay.position = Vector3(0.0, 0.0, -dist)
	_depth_overlay.rotation = Vector3.ZERO
	_placed_camera = camera
	_placed_fov = camera.fov
	_placed_near = camera.near
	_placed_aspect = aspect


func _hide_overlay() -> void:
	if _overlay != null:
		_overlay.visible = false
	if _material != null:
		_material.set_shader_parameter(&"strength", 0.0)
	if _depth_overlay != null:
		_depth_overlay.visible = false
	if _depth_material != null:
		_depth_material.set_shader_parameter(&"strength", 0.0)
	_last_strength = 0.0
	_last_depth_strength = 0.0


func _warn_apply_once(message: String) -> void:
	if _apply_warned:
		return
	_apply_warned = true
	_warn_once(message, false)


func _warn_depth_once(message: String) -> void:
	if _depth_warned:
		return
	_depth_warned = true
	_warn_once(message, false)


func _warn_once(message: String, build_failure: bool) -> void:
	if build_failure:
		if _build_warned:
			return
		_build_warned = true
	push_warning(message)
	_GameLog.append_line(message)
