shader_type spatial;

// Airborne regolith dust. The block faces stay unpainted.
// A world map holds local surface height, a loaded mark, and unscaled air
// sun and giant exposure from the 24-step height-map shadow test. The look
// scales that stored exposure by the live lamp fraction. A shaded face still
// gives no dust. Terrain hits use drawn depth for the ray length. Sky pixels
// march from the camera out to the view edge. The march does not sample
// terrain color or voxels, and it does not run a per-pixel shadow march.
// INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, SCREEN_UV, and CAMERA_POSITION_WORLD
// stay in fragment(). Helpers must not name those builtins.

render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled, blend_mix, depth_draw_never, depth_test_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D dust_map : filter_nearest, repeat_disable;
uniform vec3 dust_color = vec3(0.55, 0.52, 0.48);
uniform float dust_amount = 0.0;
uniform vec2 map_origin = vec2(0.0);
uniform float map_extent = 512.0;
uniform float height_fade_m = 20.0;
uniform float view_edge_m = 256.0;
uniform float sky_cutoff_m = 400.0;
uniform float density_scale = 0.002875;
uniform float camera_near = 0.05;
uniform float camera_far = 4000.0;
uniform float have_map = 0.0;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 giant_dir = vec3(0.0, 1.0, 0.0);
uniform float sun_frac = 0.0;
uniform float giant_frac = 0.0;

// Map cell matches the 2 m snapped world map.
const float CELL_M = 2.0;
// 1 - exp(-optical) reaches the 0.97 alpha cap at this optical depth.
const float OPTICAL_ALPHA_CAP = 3.506557897;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Distance along a unit ray to the next world-aligned cell plane on one axis.
// A hit already on that plane steps to the following plane so a slice cannot stall.
float next_plane_m(float pos, float dir, float cell_m) {
	float cell = max(cell_m, 0.001);
	if (abs(dir) <= 0.000001) {
		return 100000.0;
	}
	float t;
	if (dir > 0.0) {
		float next_b = (floor(pos / cell) + 1.0) * cell;
		t = (next_b - pos) / dir;
		// Float32 at world distances can sit a few ulps short of a plane.
		if (t <= 0.0001) {
			t = (next_b + cell - pos) / dir;
		}
	} else {
		float next_b = floor(pos / cell) * cell;
		t = (next_b - pos) / dir;
		if (t <= 0.0001) {
			t = (next_b - cell - pos) / dir;
		}
	}
	return max(t, 0.0);
}

void fragment() {
	if (dust_amount <= 0.0 || have_map < 0.5) {
		discard;
	}
	if (sun_frac <= 0.0 && giant_frac <= 0.0) {
		discard;
	}

	float raw_depth = texture(depth_texture, SCREEN_UV).x;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw_depth);
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float drawn_m = length(view.xyz);
	if (drawn_m <= 0.0) {
		float near_m = max(camera_near, 0.0001);
		float far_m = max(camera_far, near_m + 0.0001);
		drawn_m = (near_m * far_m) / (near_m + raw_depth * (far_m - near_m));
	}
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 ray_dir;
	float march_m;
	// Godot 4 reverse Z: far or empty sky depth sits near 0. Sky, stars, and
	// sky cards reconstruct at or past sky_cutoff_m. Those pixels still march.
	bool sky_pixel = raw_depth <= 0.0001 || drawn_m >= sky_cutoff_m;
	if (sky_pixel) {
		// Reverse Z near plane is depth 1. Direction comes from SCREEN_UV.
		// The march ends at view_edge_m, not at a reconstructed far hit.
		vec3 sky_ndc = vec3(SCREEN_UV * 2.0 - 1.0, 1.0);
		vec4 sky_view = INV_PROJECTION_MATRIX * vec4(sky_ndc, 1.0);
		sky_view.xyz /= sky_view.w;
		vec3 sky_world = (INV_VIEW_MATRIX * vec4(sky_view.xyz, 1.0)).xyz;
		vec3 sky_ray = sky_world - cam;
		float sky_len = length(sky_ray);
		if (sky_len <= 0.001) {
			discard;
		}
		ray_dir = sky_ray / sky_len;
		march_m = view_edge_m;
	} else {
		vec3 world_hit = (INV_VIEW_MATRIX * vec4(view.xyz, 1.0)).xyz;
		vec3 ray = world_hit - cam;
		float ray_len = length(ray);
		if (ray_len <= 0.001) {
			discard;
		}
		ray_dir = ray / ray_len;
		march_m = min(ray_len, view_edge_m);
	}
	// World-aligned 2 m map cells. Each slice ends on the next x or z plane,
	// so neighboring pixels cross the same world boundaries while the camera walks.
	// 256 m diagonal at 2 m cells is about 256*sqrt(2)/2 plus a few boundary steps.
	const int MAX_STEPS = 192;
	float optical = 0.0;
	float traveled = 0.0;
	for (int i = 0; i < MAX_STEPS; i++) {
		if (optical >= OPTICAL_ALPHA_CAP) {
			break;
		}
		float remain = march_m - traveled;
		if (remain <= 0.001) {
			break;
		}
		vec3 p_now = cam + ray_dir * traveled;
		float to_x = next_plane_m(p_now.x, ray_dir.x, CELL_M);
		float to_z = next_plane_m(p_now.z, ray_dir.z, CELL_M);
		float slice = min(remain, min(to_x, to_z));
		if (slice <= 0.000001) {
			slice = min(remain, 0.0001);
		}
		vec3 p = cam + ray_dir * (traveled + slice * 0.5);
		traveled += slice;
		vec2 uv = (p.xz - map_origin) / max(map_extent, 0.001);
		if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
			continue;
		}
		vec4 cell = texture(dust_map, uv);
		float surface_y = cell.r * 255.0;
		if (surface_y <= 0.0 || cell.g < 0.5) {
			continue;
		}
		float fade = max(height_fade_m, 0.001);
		float above = p.y - surface_y;
		if (above < 0.0 || above > fade) {
			continue;
		}
		// Stored air exposure is unscaled. Live lamp fraction scales it.
		// Air keeps the stronger of the two lamps.
		float face_exp = max(
			cell.b * clamp(sun_frac, 0.0, 1.0),
			cell.a * clamp(giant_frac, 0.0, 1.0)
		);
		if (face_exp <= 0.0001) {
			continue;
		}
		float dens = face_exp * (1.0 - above / fade);
		if (dens <= 0.0001) {
			continue;
		}
		float grit_a = value_noise(p.xz * 0.37 + vec2(p.y * 0.11, 0.0));
		float grit_b = value_noise(p.xz * 1.15 + vec2(4.7, p.y * 0.29));
		float grit = mix(0.52, 1.0, grit_a * 0.62 + grit_b * 0.38);
		optical += dust_amount * dens * grit * density_scale * slice;
	}

	float alpha = 1.0 - exp(-optical);
	alpha = clamp(alpha, 0.0, 0.97);
	// A light eased amount still draws. Only a near-empty haze is skipped.
	if (alpha <= 0.00005) {
		discard;
	}
	// Lit dust. Thickness already follows dust_amount through the march.
	// Brighten the haze and add a modest scatter that grows with the eased
	// amount and the path, then stop short of white so the view stays readable.
	float lit = 1.0 - exp(-max(dust_amount, 0.0) * 0.16);
	float path_scatter = 1.0 - exp(-optical * 0.70);
	float scatter = path_scatter * (0.16 + 0.28 * lit);
	vec3 lifted = mix(dust_color, vec3(0.80, 0.76, 0.70), 0.28 + 0.22 * lit);
	vec3 haze = mix(lifted, vec3(0.90, 0.86, 0.78), scatter);
	haze = min(haze, vec3(0.88, 0.85, 0.80));
	ALBEDO = haze;
	ALPHA = alpha;
}
