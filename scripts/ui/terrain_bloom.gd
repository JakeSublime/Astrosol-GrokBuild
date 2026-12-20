extends Node
## Faint aura around sunlit terrain faces.
## The sky update calls apply_terrain_bloom with the same daylight wash the ground uses.
## This node does not walk the world. One fullscreen spatial pass samples the drawn
## frame color and depth. Godot 4.8 canvas_item shaders cannot sample hint_depth_texture,
## so the window draws this on a spatial overlay. Headless dummy renderer access-violates
## on that depth sample, so the headless check does not build this overlay.

const _LOG_PATH := "res://temp/game.log"
## Sky cards sit at 2500 m. Terrain view is 256 m, so this cutoff keeps the sun,
## corona, giant, and starfield out of the aura.
const _TERRAIN_CUTOFF_M := 2000.0
## High enough that shadowed ground and night ground stay below the feed.
const _BRIGHTNESS_THRESHOLD := 0.62
## Small screen-space spill. Much weaker than the look-at-sun halo.
const _BLOOM_RADIUS_UV := 0.009
const _BLOOM_STRENGTH := 0.315
## Ten neighborhood taps. No multi-pass blur.
const _BLOOM_TAPS := 10

## INV_PROJECTION_MATRIX and SCREEN_UV are valid only in fragment(). Depth
## reconstruction and the neighborhood sample stay there. No helper names those builtins.
const _BLOOM_SHADER_CODE := """shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled, blend_add, depth_draw_never, depth_test_disabled;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform float wash = 0.0;
uniform float strength = 0.315;
uniform float aspect = 1.777;
uniform float radius_uv = 0.009;
uniform float brightness_threshold = 0.62;
uniform float terrain_cutoff_m = 2000.0;
uniform float camera_near = 0.05;
uniform float camera_far = 4000.0;

void fragment() {
	float raw_depth = texture(depth_texture, SCREEN_UV).x;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw_depth);
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float drawn_m = length(view.xyz);
	float near_m = max(camera_near, 0.0001);
	float far_m = max(camera_far, near_m + 0.0001);
	float reverse_scale = near_m * far_m;
	float reverse_span = far_m - near_m;
	if (drawn_m <= 0.0) {
		drawn_m = reverse_scale / (near_m + raw_depth * reverse_span);
	}
	vec3 spill = vec3(0.0);
	float feed = 0.0;
	if (drawn_m < terrain_cutoff_m) {
		for (int i = 0; i < 10; i++) {
			float angle = float(i) * 6.28318530718 / 10.0;
			float ring = (i % 2 == 0) ? 1.0 : 0.55;
			vec2 sample_uv = SCREEN_UV + vec2(cos(angle) * radius_uv * ring / max(aspect, 0.01), sin(angle) * radius_uv * ring);
			if (sample_uv.x >= 0.0 && sample_uv.x <= 1.0 && sample_uv.y >= 0.0 && sample_uv.y <= 1.0) {
				float sample_raw = texture(depth_texture, sample_uv).x;
				vec3 sample_ndc = vec3(sample_uv * 2.0 - 1.0, sample_raw);
				vec4 sample_view = INV_PROJECTION_MATRIX * vec4(sample_ndc, 1.0);
				sample_view.xyz /= sample_view.w;
				float sample_m = length(sample_view.xyz);
				if (sample_m <= 0.0) {
					sample_m = reverse_scale / (near_m + sample_raw * reverse_span);
				}
				if (sample_m < terrain_cutoff_m) {
					vec3 sample_rgb = texture(screen_texture, sample_uv).rgb;
					float luma = dot(sample_rgb, vec3(0.2126, 0.7152, 0.0722));
					float over = max(luma - brightness_threshold, 0.0);
					spill += sample_rgb * over;
					feed += over;
				}
			}
		}
	}

	float amount = clamp(wash, 0.0, 1.0) * max(strength, 0.0);
	vec3 aura = spill * (amount / 10.0);
	float alpha = clamp(feed * amount * 0.35, 0.0, 0.27);
	ALBEDO = aura * vec3(1.0, 0.97, 0.90);
	ALPHA = alpha;
}
"""

var _overlay: MeshInstance3D
var _material: ShaderMaterial
var _quad: QuadMesh
var _placed_camera: Camera3D
var _placed_fov := -1.0
var _placed_near := -1.0
var _placed_aspect := -1.0
var _last_wash := -1.0
var _last_aspect := -1.0
var _last_near := -1.0
var _last_far := -1.0
## One warning when the overlay cannot be built.
var _build_warned := false
## One warning when a bloom apply is missing the camera.
var _apply_warned := false


func _ready() -> void:
	name = "TerrainBloom"
	if _can_sample_scene_depth():
		_build_overlay()


## wash is lamp_fraction * (1.0 - shelter), the same daylight amount the terrain wash uses.
func apply_terrain_bloom(camera: Camera3D, wash: float) -> void:
	if not _can_sample_scene_depth():
		return
	if _overlay == null or _material == null:
		_warn_once("Terrain bloom overlay is missing, so the sunlit ground aura cannot draw.", true)
		return
	var amount := clampf(wash, 0.0, 1.0)
	if camera == null or amount <= 0.001:
		_hide_overlay()
		if camera == null and amount > 0.001:
			_warn_apply_once("Terrain bloom skipped: no camera while daylight wash is up.")
		return
	var viewport := get_viewport()
	if viewport == null:
		_hide_overlay()
		_warn_apply_once("Terrain bloom skipped: viewport is missing.")
		return
	var view_size := viewport.get_visible_rect().size
	if view_size.x < 1.0 or view_size.y < 1.0:
		_hide_overlay()
		_warn_apply_once("Terrain bloom skipped: viewport size is empty.")
		return
	var aspect := view_size.x / view_size.y
	_place_overlay(camera, aspect)
	if not is_equal_approx(_last_wash, amount):
		_material.set_shader_parameter(&"wash", amount)
		_last_wash = amount
	if not is_equal_approx(_last_aspect, aspect):
		_material.set_shader_parameter(&"aspect", aspect)
		_last_aspect = aspect
	if not is_equal_approx(_last_near, camera.near):
		_material.set_shader_parameter(&"camera_near", camera.near)
		_last_near = camera.near
	if not is_equal_approx(_last_far, camera.far):
		_material.set_shader_parameter(&"camera_far", camera.far)
		_last_far = camera.far
	_overlay.visible = true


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
	shader.code = _BLOOM_SHADER_CODE
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.render_priority = 90
	_material.set_shader_parameter(&"wash", 0.0)
	_material.set_shader_parameter(&"strength", _BLOOM_STRENGTH)
	_material.set_shader_parameter(&"radius_uv", _BLOOM_RADIUS_UV)
	_material.set_shader_parameter(&"brightness_threshold", _BRIGHTNESS_THRESHOLD)
	_material.set_shader_parameter(&"terrain_cutoff_m", _TERRAIN_CUTOFF_M)
	_material.set_shader_parameter(&"camera_near", 0.05)
	_material.set_shader_parameter(&"camera_far", 4000.0)
	_quad = QuadMesh.new()
	_quad.size = Vector2(1.0, 1.0)
	_overlay = MeshInstance3D.new()
	_overlay.name = "TerrainBloomQuad"
	_overlay.mesh = _quad
	_overlay.material_override = _material
	_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_overlay.extra_cull_margin = 16.0
	_overlay.visible = false
	var host := get_parent()
	if host == null:
		_warn_once("Terrain bloom overlay skipped: sky rig parent is missing.", true)
		_overlay = null
		_material = null
		return
	host.add_child(_overlay)


func _place_overlay(camera: Camera3D, aspect: float) -> void:
	if _overlay == null or _quad == null:
		return
	if (
		_placed_camera == camera
		and _overlay.get_parent() == camera
		and is_equal_approx(_placed_fov, camera.fov)
		and is_equal_approx(_placed_near, camera.near)
		and is_equal_approx(_placed_aspect, aspect)
	):
		return
	if _overlay.get_parent() != camera:
		var old_parent := _overlay.get_parent()
		if old_parent != null:
			old_parent.remove_child(_overlay)
		camera.add_child(_overlay)
	var dist := maxf(camera.near * 4.0, 0.2)
	var half_h := tan(deg_to_rad(camera.fov) * 0.5) * dist
	var half_w := half_h * maxf(aspect, 0.01)
	_quad.size = Vector2(half_w * 2.2, half_h * 2.2)
	_overlay.position = Vector3(0.0, 0.0, -dist)
	_overlay.rotation = Vector3.ZERO
	_placed_camera = camera
	_placed_fov = camera.fov
	_placed_near = camera.near
	_placed_aspect = aspect


func _hide_overlay() -> void:
	if _overlay != null:
		_overlay.visible = false
	if _material != null:
		_material.set_shader_parameter(&"wash", 0.0)
	_last_wash = 0.0


func _warn_apply_once(message: String) -> void:
	if _apply_warned:
		return
	_apply_warned = true
	_warn_once(message, false)


func _warn_once(message: String, build_failure: bool) -> void:
	if build_failure:
		if _build_warned:
			return
		_build_warned = true
	push_warning(message)
	var file := FileAccess.open(_LOG_PATH, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(_LOG_PATH, FileAccess.WRITE)
	else:
		file.seek_end()
	if file == null:
		return
	file.store_line(message)
	file.close()
