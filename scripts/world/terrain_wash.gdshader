shader_type spatial;

// Daylight wash on terrain faces. wash 0 leaves the Lambert ground unwashed.
// As wash rises, the warm sun lifts sunlit faces moderately brighter, flattens
// the added color more, and adds a subtle glow on sunlit faces. ATTENUATION
// keeps shadows dark. The gas giant (green above red) adds none. Spot lights,
// including the helmet lamp, are left alone. Specular stays off.
// This pass draws only the block faces. Sky, stars, sun, corona, and the
// giant are not washed. Godot 4.8: no return inside light().

render_mode blend_add, cull_back, specular_disabled, ambient_light_disabled, fog_disabled;

// Daylight amount from the sky rig. 0 is unwashed ground. 1 is full wash.
uniform float wash = 0.0;

void fragment() {
	ALBEDO = vec3(1.0);
	ROUGHNESS = 0.96;
	METALLIC = 0.0;
	SPECULAR = 0.0;
}

void light() {
	float amount = 0.0;
	// Spot lights, including the helmet lamp, add none. Green above red is the gas giant.
	if (wash > 0.001 && LIGHT_IS_DIRECTIONAL && !LIGHT_IS_AREA && LIGHT_COLOR.g <= LIGHT_COLOR.r) {
		amount = clamp(wash, 0.0, 1.0);
	}

	float ndotl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float lit = ndotl * ATTENUATION;
	// Harder contrast: fully lit faces take more of the wash than grazing faces.
	float hard = pow(lit, mix(1.0, 1.85, amount));
	float extra = amount * mix(0.32, 0.88, hard);
	// Subtle glow on sunlit faces only. Shadows stay in ATTENUATION.
	extra += amount * hard * 0.12;

	// Flatter color: the added sun light moves toward its own luminance.
	float luma = dot(LIGHT_COLOR, vec3(0.2126, 0.7152, 0.0722));
	vec3 flat_light = mix(LIGHT_COLOR, vec3(luma), amount * 0.65);

	// Same Lambert scale the base pass used. ATTENUATION keeps shadowed faces dark.
	DIFFUSE_LIGHT += hard * flat_light / (PI * PI) * extra;
}
