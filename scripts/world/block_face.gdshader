shader_type spatial;

// Second pass on the block Lambert material. It subtracts direct light only.
// The warm sun uses sin(-4 deg) as the floor and sin(4 deg) as the end of the skim.
// A directional light with green above red uses the gas giant span: sin(-8 deg)
// to sin(8 deg). Below the floor the direct term is removed on every face.
// Between the floor and full, only upward faces lose the skim.
// Spot lights, including the helmet lamp, are left alone. Ambient is not subtracted.

render_mode blend_sub, cull_back, specular_disabled, ambient_light_disabled, fog_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear, repeat_enable;

// sin of elevation. The skim starts just above the floor, same structure as before.
const float SUN_FLOOR_Y = -0.0697564737;
const float SUN_SKIM_HIGH = 0.0697564737;
const float GIANT_FLOOR_Y = -0.1391731010;
const float GIANT_SKIM_HIGH = 0.1391731010;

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

		// Green above red is the gas giant. The warm sun keeps the sun span.
		// Helmet spots never enter this branch.
		float floor_y = SUN_FLOOR_Y;
		float skim_high = SUN_SKIM_HIGH;
		if (LIGHT_COLOR.g > LIGHT_COLOR.r) {
			floor_y = GIANT_FLOOR_Y;
			skim_high = GIANT_SKIM_HIGH;
		}
		if (world_l.y < floor_y) {
			cancel = 1.0;
		} else {
			float upward = smoothstep(0.65, 0.92, world_n.y);
			float skimming = 1.0 - smoothstep(floor_y + 0.0001, skim_high, world_l.y);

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
	}

	float ndotl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	// Lambert in the engine is NdotL / PI. LIGHT_COLOR is already multiplied by PI,
	// so the direct term the base pass added is LIGHT_COLOR / (PI * PI).
	DIFFUSE_LIGHT += ndotl * ATTENUATION * LIGHT_COLOR / (PI * PI) * cancel;
}
