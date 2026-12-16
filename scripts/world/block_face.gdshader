shader_type spatial;

// Second pass on the block Lambert material. It subtracts direct light only,
// and only the part upward faces should not keep while a directional light is
// still skimming the ground. Cancel is 0 for vertical faces, for faces aimed
// at the sun, for spot lights, and once the light is clearly up, so those
// pixels keep the Lambert pass underneath. Ambient is not subtracted.

render_mode blend_sub, cull_back, specular_disabled, ambient_light_disabled, fog_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear, repeat_enable;

// sin of elevation. 0.07 is about 4 degrees, 0.21 is about 12.
const float SKIM_LOW = 0.07;
const float SKIM_HIGH = 0.21;

void fragment() {
	ALBEDO = texture(albedo_texture, UV).rgb;
	ROUGHNESS = 0.96;
	METALLIC = 0.0;
}

void light() {
	// Spot and omni lights, including the helmet lamp, are not changed.
	float cancel = 0.0;
	if (LIGHT_IS_DIRECTIONAL && !LIGHT_IS_AREA) {
		// NORMAL and LIGHT are view space. World up is what makes a face a top face
		// when the camera looks down.
		vec3 world_n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vec3 world_l = normalize((INV_VIEW_MATRIX * vec4(LIGHT, 0.0)).xyz);

		float upward = smoothstep(0.65, 0.92, world_n.y);
		float skimming = 1.0 - smoothstep(SKIM_LOW, SKIM_HIGH, max(world_l.y, 0.0));

		vec3 flat_n = vec3(world_n.x, 0.0, world_n.z);
		vec3 flat_l = vec3(world_l.x, 0.0, world_l.z);
		float toward_sun = 0.0;
		float n2 = dot(flat_n, flat_n);
		float l2 = dot(flat_l, flat_l);
		if (n2 > 0.0001 && l2 > 0.0001) {
			toward_sun = clamp(dot(flat_n, flat_l) * inversesqrt(n2 * l2), 0.0, 1.0);
		}
		cancel = upward * skimming * (1.0 - toward_sun);
	}

	float ndotl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	// Lambert in the engine is NdotL / PI. LIGHT_COLOR is already multiplied by PI,
	// so the direct term the base pass added is LIGHT_COLOR / (PI * PI).
	DIFFUSE_LIGHT += ndotl * ATTENUATION * LIGHT_COLOR / (PI * PI) * cancel;
}
