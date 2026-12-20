shader_type spatial;

// Additive sun-only lift on ice and regolith. Specular stays off.
// The warm sun adds extra Lambert. The gas giant (green above red) adds none.
// Spot lights, including the helmet lamp, are left alone. Shadows stay in ATTENUATION.

render_mode blend_add, cull_back, specular_disabled, ambient_light_disabled, fog_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear, repeat_enable;
// Extra share of the sun Lambert term. Ice is higher than regolith.
uniform float sun_boost = 0.0;

void fragment() {
	ALBEDO = texture(albedo_texture, UV).rgb;
	ROUGHNESS = 0.96;
	METALLIC = 0.0;
	SPECULAR = 0.0;
}

void light() {
	float boost = 0.0;
	// Spot lights, including the helmet lamp, add none. Green above red is the gas giant.
	if (LIGHT_IS_DIRECTIONAL && !LIGHT_IS_AREA && LIGHT_COLOR.g <= LIGHT_COLOR.r) {
		boost = max(sun_boost, 0.0);
	}
	float ndotl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	// Same Lambert scale the base pass used. ATTENUATION keeps shadowed faces dark.
	DIFFUSE_LIGHT += ndotl * ATTENUATION * LIGHT_COLOR / (PI * PI) * boost;
}
