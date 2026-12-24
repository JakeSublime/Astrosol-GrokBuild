shader_type spatial;

// Airborne regolith dust. The block faces stay unpainted.
// air_map is the smooth field: R height in meters, G loaded weight, B/A
// blurred target unscaled sun and giant face gain. ramp_air_map is the
// smooth previous-gain field: R/G blurred previous sun and giant gain.
// mote_map is the discrete ramp map: group id, previous settled sun and
// giant gain, and a loaded mark. Group id 0 uses the blurred target. Any
// other group mixes previous gain from the smooth ramp-air field toward
// that blurred target by the group's progress 0-1. The look then combines
// lamps as the stronger of mixed sun times sun fraction and mixed giant
// times giant fraction.
// The march first jumps to the conservative dust band: stored height 0-255,
// minus the 1 m onset, up to 255 plus the 20 m fade plus onset. It also
// clips to the map square in XZ. Dust draw stays 256 m. That jump does not
// use the camera column.
// Neighboring map cells still blend across the whole dust view. Each march
// step reads the smooth air map at the middle for loaded weight and blurred
// target gains, reads ground height at both ends of that step, and reads
// the smooth ramp-air map once at the middle for previous sun and giant
// gain. Nearby and far use that same field and that same live mix. The live
// ramp reads the four neighboring ramp-map cells around the middle sample,
// mixes each cell's previous gain toward the blurred target by that cell's
// group progress, then blends those four mixed gains with the same 2 m
// bilinear weights. A settled cell still uses the blurred target. A live
// cell still eases over the grouped clock. Loaded weight and exposure stay
// on the middle sample. Group ids stay on the discrete ramp map for motes.
// Previous sun and giant gains come from the smooth ramp-air field so a
// live ramp does not bring the 2 m cells back. The outer step stays 2 m
// across the whole dust view, including steep looks. Ground between the two
// end heights is a straight slope. An end outside the map or unloaded uses
// the other end's height, so the step does not invent a cliff. Each step
// averages the 20 m layer weight, including the 1 m onset, over eight pieces
// of about 0.25 m, then multiplies that average by the outer step once.
// That fine slope integral keeps a sunlit crater shadow from drawing
// diagonal sheets that slide as you walk. Grit is the same two-octave noise
// across the whole dust view. World lock stays on world-space samples. The
// march does not split on 2 m planes, sample terrain color or voxels, or
// run a shadow march. Terrain hits use drawn depth. Empty sky and far hits
// may march up to 1024 m.
// Depth test stays on so opaque HelmetRing and HelmetFloor can occlude this
// overlay, and so visor pixels that already wrote nearer depth reject the haze.
// Depth writes stay off so later transparents still draw. The overlay sits
// past the helmet and visor and draws after VisorGlass, crack panes, and
// VisorShade. Those panes write depth in the transparent pass. That
// transparent depth is not in hint_depth_texture, which is copied after the
// opaque pass, so the 0.42 m helmet skip still sees world depth through the
// visor. Hardware depth test then rejects overlay fragments on visor pixels,
// so the haze cannot paint layer lines on the glass. Godot 4.8 rejects return
// in fragment(). Keep that return out. Skip with discard and if/else.
// INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, SCREEN_UV, and CAMERA_POSITION_WORLD
// stay in fragment(). Helpers must not name those builtins.

render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled, blend_mix, depth_draw_never, depth_test_default;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D air_map : filter_linear, repeat_disable;
uniform sampler2D ramp_air_map : filter_linear, repeat_disable;
uniform sampler2D mote_map : filter_nearest, repeat_disable;
uniform vec3 dust_color = vec3(0.55, 0.52, 0.48);
uniform float dust_amount = 0.0;
uniform vec2 map_origin = vec2(0.0);
uniform float map_extent = 512.0;
uniform float height_fade_m = 20.0;
uniform float view_edge_m = 256.0;
uniform float sky_cutoff_m = 400.0;
uniform float view_from_m = 1024.0;
uniform float density_scale = 0.002875;
uniform float camera_near = 0.05;
uniform float camera_far = 4000.0;
uniform float have_map = 0.0;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 giant_dir = vec3(0.0, 1.0, 0.0);
uniform float sun_frac = 0.0;
uniform float giant_frac = 0.0;
// ramp_progress[i] is group i+1. Group id 0 is settled and uses the target.
uniform float ramp_progress[16];
uniform float ramp_group_count = 0.0;

// Map cell matches the 2 m snapped world map.
const float CELL_M = 2.0;
const int RAMP_GROUP_MAX = 16;
// Outer step across the whole dust view, including steep looks.
const float SLICE_M = 2.0;
// Fine pieces inside that step. Eight pieces of a 2 m step are 0.25 m.
const int LAYER_PIECES = 8;
// Short fade at the surface and at the top of the 20 m layer.
const float ONSET_FADE_M = 1.0;
// Height is stored in 0 to 255. Empty cells stay 0.
const float HEIGHT_STORE_MAX = 255.0;
// Dust draw stays on the 256 m map. A high camera may view that dust from view_from_m.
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

// Group id 0, or an id outside the live count, uses progress 1 so the mix
// lands on the target. Live ids 1..ramp_group_count read ramp_progress[id-1].
float ramp_progress_for_group(float group_id) {
	float progress = 1.0;
	int gid = int(round(group_id));
	int count = int(round(clamp(ramp_group_count, 0.0, float(RAMP_GROUP_MAX))));
	if (gid >= 1 && gid <= count) {
		progress = clamp(ramp_progress[gid - 1], 0.0, 1.0);
	}
	return progress;
}

// Target unscaled sun/giant gain is the blurred air-map B/A. Previous sun
// and giant gain come from the smooth ramp-air field. Ramp map R is group
// id 0-255. Group 0 uses the blurred target.
vec2 mixed_face_gains(vec2 target, vec2 previous, vec4 ramp_cell) {
	float group_id = round(ramp_cell.r * 255.0);
	vec2 mixed = target;
	if (group_id >= 0.5) {
		float progress = ramp_progress_for_group(group_id);
		mixed.x = mix(previous.x, target.x, progress);
		mixed.y = mix(previous.y, target.y, progress);
	}
	return mixed;
}

bool cell_in_map(ivec2 cell, ivec2 texels) {
	return cell.x >= 0 && cell.y >= 0 && cell.x < texels.x && cell.y < texels.y;
}

// One neighboring ramp-map cell. A settled cell uses the blurred target. A
// live cell mixes the smooth previous gain toward that target by that
// cell's group progress. A cell outside the map stays on the target.
vec2 mixed_cell_gains(vec2 target, vec2 previous, ivec2 cell, ivec2 texels) {
	vec2 mixed = target;
	if (cell_in_map(cell, texels)) {
		vec4 ramp_cell = texelFetch(mote_map, cell, 0);
		mixed = mixed_face_gains(target, previous, ramp_cell);
	}
	return mixed;
}

// Four neighboring ramp-map cells around the sample, mixed per cell, then
// blended with the same 2 m bilinear weights as a linear map sample.
vec2 bilinear_live_ramp_mix(vec2 world_xz, vec2 target, vec2 previous, ivec2 texels) {
	vec2 local = (world_xz - map_origin) / CELL_M - vec2(0.5);
	vec2 base = floor(local);
	vec2 f = fract(local);
	ivec2 cell00 = ivec2(base);
	vec2 g00 = mixed_cell_gains(target, previous, cell00, texels);
	vec2 g10 = mixed_cell_gains(target, previous, cell00 + ivec2(1, 0), texels);
	vec2 g01 = mixed_cell_gains(target, previous, cell00 + ivec2(0, 1), texels);
	vec2 g11 = mixed_cell_gains(target, previous, cell00 + ivec2(1, 1), texels);
	return mix(mix(g00, g10, f.x), mix(g01, g11, f.x), f.y);
}

float face_exposure(vec2 mixed) {
	return max(
		mixed.x * clamp(sun_frac, 0.0, 1.0),
		mixed.y * clamp(giant_frac, 0.0, 1.0)
	);
}

// Even ramp over 20 m. Short smoothstep at the surface and at the top
// so the start and end of the layer do not draw a hard line.
float height_layer_weight(float above, float fade, float onset) {
	float weight = 0.0;
	if (above >= -onset && above <= fade) {
		float height_t = clamp(above, 0.0, fade);
		float ramp = 1.0 - height_t / fade;
		float start_fade = smoothstep(-onset, 0.0, above);
		float top_fade = 1.0 - smoothstep(fade - onset, fade, above);
		weight = ramp * start_fade * top_fade;
	}
	return weight;
}

// Height at one end of the step. y is 1 when the end has a real ground
// height. Outside the map or unloaded stays 0 so a zero sample is not a cliff.
vec2 step_end_height(vec2 world_xz, float extent) {
	vec2 uv = (world_xz - map_origin) / extent;
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec2(0.0, 0.0);
	}
	vec4 air = texture(air_map, uv);
	if (air.g <= 0.0001 || air.r <= 0.0) {
		return vec2(0.0, 0.0);
	}
	return vec2(air.r, 1.0);
}

// Straight slope between the two end heights. A missing end uses the valid
// end. If neither end is valid, both stay on the middle height.
vec2 slope_heights(vec2 start_sample, vec2 end_sample, float middle_height) {
	float h0 = middle_height;
	float h1 = middle_height;
	if (start_sample.y > 0.5 && end_sample.y > 0.5) {
		h0 = start_sample.x;
		h1 = end_sample.x;
	} else if (start_sample.y > 0.5) {
		h0 = start_sample.x;
		h1 = start_sample.x;
	} else if (end_sample.y > 0.5) {
		h0 = end_sample.x;
		h1 = end_sample.x;
	}
	return vec2(h0, h1);
}

// Average height_layer_weight across eight pieces of this step. The caller
// multiplies the outer step length once.
float integrate_slope_layer(float y0, float y1, float h0, float h1, float fade, float onset) {
	float sum = 0.0;
	for (int i = 0; i < LAYER_PIECES; i++) {
		float t = (float(i) + 0.5) / float(LAYER_PIECES);
		float above = mix(y0, y1, t) - mix(h0, h1, t);
		sum += height_layer_weight(above, fade, onset);
	}
	return sum / float(LAYER_PIECES);
}

// Two-octave grit across the whole dust view.
float nearby_grit(vec3 p) {
	float grit_a = value_noise(p.xz * 0.37 + vec2(p.y * 0.11, 0.0));
	float grit_b = value_noise(p.xz * 1.15 + vec2(4.7, p.y * 0.29));
	return mix(0.52, 1.0, grit_a * 0.62 + grit_b * 0.38);
}

// Clip [t0, t1] to one slab. Parallel rays miss when they sit outside.
vec2 clip_slab(float origin, float dir, float slab_min, float slab_max, float t0, float t1) {
	float enter = t0;
	float exit_t = t1;
	if (abs(dir) <= 0.000001) {
		if (origin < slab_min || origin > slab_max) {
			exit_t = enter;
		}
	} else {
		float ta = (slab_min - origin) / dir;
		float tb = (slab_max - origin) / dir;
		enter = max(enter, min(ta, tb));
		exit_t = min(exit_t, max(ta, tb));
	}
	return vec2(enter, exit_t);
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
	// Helmet interior sits inside this near band. Opaque HelmetRing and
	// HelmetFloor write that depth. Skip dust there so it cannot paint the
	// helmet interior even when a far helmet face sits behind the overlay quad.
	// Sky stays far. VisorGlass writes transparent-pass depth that this opaque
	// depth texture does not hold, so world dust through the visor stays past
	// this band. Godot 4.8 rejects return in fragment().
	if (raw_depth > 0.0001 && drawn_m < 0.42) {
		discard;
	}
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 ray_dir = vec3(0.0, 1.0, 0.0);
	float march_m = 0.0;
	// Godot 4 reverse Z: empty sky depth sits near 0. Terrain hits, including
	// hits past the old 400 m sky cutoff, use drawn depth. Sky cards with a
	// far reconstructed hit still march, capped at the 1024 m view-from.
	bool sky_pixel = raw_depth <= 0.0001;
	bool have_ray = true;
	if (sky_pixel) {
		vec3 sky_ndc = vec3(SCREEN_UV * 2.0 - 1.0, 1.0);
		vec4 sky_view = INV_PROJECTION_MATRIX * vec4(sky_ndc, 1.0);
		sky_view.xyz /= sky_view.w;
		vec3 sky_world = (INV_VIEW_MATRIX * vec4(sky_view.xyz, 1.0)).xyz;
		vec3 sky_ray = sky_world - cam;
		float sky_len = length(sky_ray);
		if (sky_len <= 0.001) {
			have_ray = false;
		} else {
			ray_dir = sky_ray / sky_len;
			march_m = max(view_from_m, 1.0);
		}
	} else {
		vec3 world_hit = (INV_VIEW_MATRIX * vec4(view.xyz, 1.0)).xyz;
		vec3 ray = world_hit - cam;
		float ray_len = length(ray);
		if (ray_len <= 0.001) {
			have_ray = false;
		} else {
			ray_dir = ray / ray_len;
			march_m = min(ray_len, max(view_from_m, 1.0));
		}
	}

	float optical = 0.0;
	if (have_ray) {
		float fade = max(height_fade_m, 0.001);
		float onset = min(ONSET_FADE_M, fade);
		float band_lo = 0.0 - onset;
		float band_hi = HEIGHT_STORE_MAX + fade + onset;
		float t_enter = 0.0;
		float t_exit = march_m;
		vec2 band_hit = clip_slab(cam.y, ray_dir.y, band_lo, band_hi, t_enter, t_exit);
		t_enter = band_hit.x;
		t_exit = band_hit.y;
		float extent = max(map_extent, 0.001);
		vec2 map_x = clip_slab(cam.x, ray_dir.x, map_origin.x, map_origin.x + extent, t_enter, t_exit);
		t_enter = map_x.x;
		t_exit = map_x.y;
		vec2 map_z = clip_slab(cam.z, ray_dir.z, map_origin.y, map_origin.y + extent, t_enter, t_exit);
		t_enter = map_z.x;
		t_exit = map_z.y;
		if (t_exit > t_enter + 0.001) {
			// After the empty-air jump, MAX_STEPS covers the in-layer path.
			// The map square is up to 512 m. The outer step stays 2 m. Each
			// step integrates the sloping 20 m layer in eight fine pieces.
			const int MAX_STEPS = 448;
			ivec2 ramp_texels = textureSize(mote_map, 0);
			float traveled = t_enter;
			for (int i = 0; i < MAX_STEPS; i++) {
				if (optical >= OPTICAL_ALPHA_CAP) {
					break;
				}
				float remain = t_exit - traveled;
				if (remain <= 0.001) {
					break;
				}
				vec3 p_now = cam + ray_dir * traveled;
				float slice = min(remain, SLICE_M);
				if (slice <= 0.000001) {
					slice = min(remain, 0.0001);
				}
				vec3 p0 = p_now;
				vec3 p1 = cam + ray_dir * (traveled + slice);
				vec3 p = cam + ray_dir * (traveled + slice * 0.5);
				traveled += slice;
				vec2 uv = (p.xz - map_origin) / extent;
				if (uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0) {
					vec4 air = texture(air_map, uv);
					float loaded = air.g;
					float height = air.r;
					vec2 target = vec2(air.b, air.a);
					vec4 ramp_air = texture(ramp_air_map, uv);
					vec2 mixed = bilinear_live_ramp_mix(
						p.xz,
						target,
						vec2(ramp_air.r, ramp_air.g),
						ramp_texels
					);
					if (loaded > 0.0001 && height > 0.0) {
						float face_exp = face_exposure(mixed);
						if (face_exp > 0.0001) {
							vec2 ends = slope_heights(
								step_end_height(p0.xz, extent),
								step_end_height(p1.xz, extent),
								height
							);
							float layer = integrate_slope_layer(p0.y, p1.y, ends.x, ends.y, fade, onset);
							float dens = face_exp * layer * loaded;
							if (dens > 0.0001) {
								float grit = nearby_grit(p);
								optical += dust_amount * dens * grit * density_scale * slice;
							}
						}
					}
				}
			}
		}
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
