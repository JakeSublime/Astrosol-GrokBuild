shader_type spatial;

// One draw for a cube face. Lambert, daylight wash, light-cancel, and sun boost
// share this material so Godot does not redraw the mesh through next_pass.
// Specular stays off. The painted face texture stays. Ambient stays.
// Wash is not tinted by the face texture, matching the old additive wash pass.
// Cancel and boost are tinted by the face texture, matching those old passes.
// Godot 4.8: no return inside fragment() or light().

render_mode cull_back, diffuse_lambert, specular_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// Daylight amount from the sky rig. 0 is unwashed ground. 1 is full wash.
uniform float wash = 0.0;
// Extra share of the sun Lambert term. Ice is higher than regolith. Other cubes stay 0.
uniform float sun_boost = 0.0;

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
	float ndotl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	// Same Lambert the StandardMaterial3D base used. LIGHT_COLOR already includes PI.
	vec3 lambert = ndotl * ATTENUATION * LIGHT_COLOR / PI;

	float cancel = 0.0;
	float wash_amount = 0.0;
	float boost = 0.0;
	// Spot and omni lights, including the helmet lamp, keep Lambert only.
	if (LIGHT_IS_DIRECTIONAL && !LIGHT_IS_AREA) {
		// NORMAL and LIGHT are view space. World up is what makes a face a top face
		// when the camera looks down.
		vec3 world_n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vec3 world_l = normalize((INV_VIEW_MATRIX * vec4(LIGHT, 0.0)).xyz);

		// Green above red is the gas giant. The warm sun keeps the sun span.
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

		// Wash and boost stay on the warm sun. The gas giant adds neither.
		if (LIGHT_COLOR.g <= LIGHT_COLOR.r) {
			wash_amount = clamp(wash, 0.0, 1.0);
			if (wash_amount <= 0.001) {
				wash_amount = 0.0;
			}
			boost = max(sun_boost, 0.0);
		}
	}

	// Old cancel and boost passes used this Lambert scale, then multiplied by the face texture.
	vec3 overlay_lambert = ndotl * ATTENUATION * LIGHT_COLOR / (PI * PI);
	vec3 lit = lambert - overlay_lambert * cancel + overlay_lambert * boost;

	float lit_wash = ndotl * ATTENUATION;
	// Harder contrast: fully lit faces take more of the wash than grazing faces.
	float hard = pow(lit_wash, mix(1.0, 1.85, wash_amount));
	float extra = wash_amount * mix(0.32, 0.88, hard);
	// Subtle glow on sunlit faces only. Shadows stay in ATTENUATION.
	extra += wash_amount * hard * 0.12;
	float luma = dot(LIGHT_COLOR, vec3(0.2126, 0.7152, 0.0722));
	vec3 flat_light = mix(LIGHT_COLOR, vec3(luma), wash_amount * 0.65);
	vec3 wash_light = hard * flat_light / (PI * PI) * extra;

	// Engine multiplies DIFFUSE_LIGHT by ALBEDO. Divide wash so the face texture does not tint it.
	DIFFUSE_LIGHT += lit + wash_light / max(ALBEDO, vec3(0.0001));
}
