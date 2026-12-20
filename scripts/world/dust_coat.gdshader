shader_type spatial;

// Landscape dust coat on block faces. Drawn after the light-cancel pass.
// Uses world position, camera distance, and height above the cached surface.
// Near the player the coat stays thin. Farther ground takes more dust.
// At sun-only amount 7 the 256 m edge is hidden. Both bodies up can reach 9.3
// and sit thicker. Strongest at the surface, gone 24 m above it.
// Noise grit keeps the coat from reading as smooth fog.

render_mode blend_mix, unshaded, cull_back, depth_draw_never, fog_disabled, shadows_disabled, specular_disabled, ambient_light_disabled;

uniform vec3 dust_color = vec3(0.55, 0.52, 0.48);
uniform float dust_amount = 0.0;
uniform float surface_y = 0.0;
uniform float have_surface = 0.0;
uniform float sun_full_amount = 7.0;
uniform float edge_m = 256.0;
uniform float near_m = 8.0;
uniform float height_fade_m = 24.0;
uniform float dist_curve = 0.55;

varying vec3 world_pos;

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

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (dust_amount <= 0.0001) {
		discard;
	}

	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	float dist_t = clamp((dist - near_m) / max(edge_m - near_m, 0.001), 0.0, 1.0);
	dist_t = pow(dist_t, dist_curve);

	float above = 0.0;
	if (have_surface > 0.5) {
		above = world_pos.y - surface_y;
	}
	float height_t = 1.0 - clamp(max(above, 0.0) / max(height_fade_m, 0.001), 0.0, 1.0);

	float grit_a = value_noise(world_pos.xz * 0.37 + vec2(world_pos.y * 0.11, 0.0));
	float grit_b = value_noise(world_pos.xz * 1.15 + vec2(4.7, world_pos.y * 0.29));
	float grit = mix(0.52, 1.0, grit_a * 0.62 + grit_b * 0.38);

	float coat = (dust_amount / max(sun_full_amount, 0.001)) * dist_t * height_t * grit;
	float alpha = clamp(coat, 0.0, 1.0);
	if (alpha <= 0.002) {
		discard;
	}

	ALBEDO = dust_color;
	ALPHA = alpha;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}
