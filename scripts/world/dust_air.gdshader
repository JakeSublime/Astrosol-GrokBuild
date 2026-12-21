shader_type spatial;

// Airborne regolith dust. The block faces stay unpainted.
// dust_map holds local surface height, a loaded mark, and target unscaled
// sun and giant face gain. mote_map is the ramp map: group id, previous
// settled sun and giant gain, and a loaded mark. Group id 0 uses the target.
// Any other group mixes previous settled gain toward the target by that
// group's progress 0-1. The look then combines lamps as the stronger of
// mixed sun times sun fraction and mixed giant times giant fraction.
// The march first jumps to the conservative dust band: stored height 0-255,
// minus the 1 m onset, up to 255 plus the 20 m fade plus onset. It also
// clips to the map square in XZ. Dust draw stays 256 m. That jump does not
// use the camera column.
// Neighboring map cells blend across the whole dust view: each sample
// averages a 3 by 3 of map cell centers over about 4 m. Inside the nearby
// 3 by 3 of 16 m chunks around camera_xz, that blend still ramps per cell.
// About 1 m slices run only while the ray is steep and inside that nearby
// dust, so looking straight up there still has no 2 m grid. Outside that
// 3 by 3, the same cloud blend reads dust_map only and uses the stored face
// target, skipping the ramp map. The 20 m height fade is integrated across
// that far slice. A short fade at the nearby edge covers leftover ramp and
// slice differences. The matched cloud keeps that fade from drawing a
// moving square. Grit is the same two-octave noise on both sides of that
// edge. World lock stays on world-space samples. The march does not split
// on 2 m planes, sample terrain color or voxels, or run a shadow march.
// Terrain hits use drawn depth. Empty sky and far hits may march up to 1024 m.
// INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, SCREEN_UV, and CAMERA_POSITION_WORLD
// stay in fragment(). Helpers must not name those builtins.

render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled, blend_mix, depth_draw_never, depth_test_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D dust_map : filter_nearest, repeat_disable;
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
// Camera XZ from the fog overlay. Nearby 3 by 3 of 16 m chunks uses this.
uniform vec2 camera_xz = vec2(0.0);

// Map cell matches the 2 m snapped world map.
const float CELL_M = 2.0;
const int RAMP_GROUP_MAX = 16;
// Short march slices so a near-vertical nearby sky ray still samples the dust layer.
const float SLICE_CAP_M = 1.0;
// Nearby shallow and far slices follow the 2 m map.
const float FAR_SLICE_M = 2.0;
// 3 by 3 cell centers span 4 m. Weight falls to 0 at this radius.
const float BLEND_RADIUS_M = 4.0;
// Short fade at the surface and at the top of the 20 m layer.
const float ONSET_FADE_M = 1.0;
// Height is stored in 0 to 255. Empty cells stay 0.
const float HEIGHT_STORE_MAX = 255.0;
// 16 m play chunks. Nearby ramp and 1 m steep slices stay in the 3 by 3 around camera_xz.
const float CHUNK_M = 16.0;
// Short fade at the nearby edge for leftover ramp and slice differences.
const float NEAR_EDGE_FADE_M = 4.0;
// A look more than about 33 degrees from horizontal is steep.
const float STEEP_Y = 0.55;
// Dust draw stays on the 256 m map. A high camera may view that dust from view_from_m.
// 1 - exp(-optical) reaches the 0.97 alpha cap at this optical depth.
const float OPTICAL_ALPHA_CAP = 3.506557897;

struct AirCell {
	float loaded;
	float height;
	vec2 mixed;
};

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

// Target unscaled sun/giant gain is dust_map B/A. Ramp map R is group id
// 0-255, G/B are previous settled sun/giant gain. Group 0 uses the target.
vec2 mixed_face_gains(vec4 dust_cell, vec4 ramp_cell) {
	float target_sun = dust_cell.b;
	float target_giant = dust_cell.a;
	float group_id = round(ramp_cell.r * 255.0);
	vec2 mixed = vec2(target_sun, target_giant);
	if (group_id >= 0.5) {
		float progress = ramp_progress_for_group(group_id);
		mixed.x = mix(ramp_cell.g, target_sun, progress);
		mixed.y = mix(ramp_cell.b, target_giant, progress);
	}
	return mixed;
}

ivec2 map_texel_count() {
	return textureSize(dust_map, 0);
}

bool cell_in_map(ivec2 cell, ivec2 texels) {
	return cell.x >= 0 && cell.y >= 0 && cell.x < texels.x && cell.y < texels.y;
}

// Packed nearest cell. Height 0 or unloaded adds no dust.
AirCell read_dust_texel(ivec2 cell, ivec2 texels, bool use_ramp) {
	AirCell out_cell;
	out_cell.loaded = 0.0;
	out_cell.height = 0.0;
	out_cell.mixed = vec2(0.0);
	if (cell_in_map(cell, texels)) {
		vec4 dust_cell = texelFetch(dust_map, cell, 0);
		float surface_y = dust_cell.r * 255.0;
		if (surface_y > 0.0 && dust_cell.g >= 0.5) {
			out_cell.loaded = 1.0;
			out_cell.height = surface_y;
			if (use_ramp) {
				vec4 ramp_cell = texelFetch(mote_map, cell, 0);
				out_cell.mixed = mixed_face_gains(dust_cell, ramp_cell);
			} else {
				out_cell.mixed = vec2(dust_cell.b, dust_cell.a);
			}
		}
	}
	return out_cell;
}

ivec2 nearest_cell_index(vec2 world_xz) {
	vec2 local = (world_xz - map_origin) / CELL_M - vec2(0.5);
	vec2 nearest = floor(local + vec2(0.5));
	return ivec2(nearest);
}

// Smooth weight over the 4 m cloud neighborhood. Distance is world meters
// from the sample to that cell center.
float blend_weight(vec2 world_xz, ivec2 cell) {
	vec2 cell_center = map_origin + (vec2(cell) + vec2(0.5)) * CELL_M;
	float dist_m = length(world_xz - cell_center);
	float radius = max(BLEND_RADIUS_M, 0.001);
	float t = clamp(1.0 - dist_m / radius, 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

// Nine cell centers around world XZ, about a 4 m neighborhood. Nearby
// samples pass use_ramp so ramp mix stays per cell. Far samples pass
// false and read dust_map only, using the stored face target. Height
// averages only loaded cells so an empty neighbor does not pull the
// surface down. Mixed gains keep the unloaded zeros, so empty air adds
// no dust. Loaded weight is the same neighborhood blend.
AirCell blend_air_column(vec2 world_xz, bool use_ramp) {
	AirCell blended;
	blended.loaded = 0.0;
	blended.height = 0.0;
	blended.mixed = vec2(0.0);
	ivec2 texels = map_texel_count();
	ivec2 nearest = nearest_cell_index(world_xz);
	float weight_sum = 0.0;
	float loaded_sum = 0.0;
	float height_w = 0.0;
	float height_sum = 0.0;
	vec2 mixed_sum = vec2(0.0);
	for (int iz = 0; iz < 3; iz++) {
		for (int ix = 0; ix < 3; ix++) {
			ivec2 cell = nearest + ivec2(ix - 1, iz - 1);
			AirCell sample_cell = read_dust_texel(cell, texels, use_ramp);
			float w = blend_weight(world_xz, cell);
			weight_sum += w;
			loaded_sum += w * sample_cell.loaded;
			height_w += w * sample_cell.loaded;
			height_sum += w * sample_cell.height * sample_cell.loaded;
			mixed_sum += w * sample_cell.mixed;
		}
	}
	if (weight_sum > 0.0001) {
		blended.loaded = loaded_sum / weight_sum;
		blended.mixed = mixed_sum / weight_sum;
	}
	if (height_w > 0.0001) {
		blended.height = height_sum / height_w;
	}
	return blended;
}

// Same 3 by 3 / 4 m cloud as nearby air. Stored face target from dust_map
// B/A. No ramp map.
AirCell far_air_column(vec2 world_xz) {
	return blend_air_column(world_xz, false);
}

AirCell mix_air_column(AirCell far_cell, AirCell near_cell, float near_w) {
	AirCell mixed;
	mixed.loaded = mix(far_cell.loaded, near_cell.loaded, near_w);
	mixed.mixed = mix(far_cell.mixed, near_cell.mixed, near_w);
	mixed.height = far_cell.height;
	if (far_cell.loaded > 0.0001 && near_cell.loaded > 0.0001) {
		mixed.height = mix(far_cell.height, near_cell.height, near_w);
	} else if (near_cell.loaded > 0.0001) {
		mixed.height = near_cell.height;
	}
	return mixed;
}

// Nearby 3 by 3 of 16 m chunks around camera_xz, matching the mote box.
float nearby_weight(vec2 world_xz) {
	vec2 chunk = floor(camera_xz / CHUNK_M) * CHUNK_M;
	vec2 box_min = chunk - vec2(CHUNK_M);
	vec2 box_max = chunk + vec2(CHUNK_M * 2.0);
	vec2 outside = max(box_min - world_xz, world_xz - box_max);
	outside = max(outside, vec2(0.0));
	float dist_m = length(outside);
	float fade_m = max(NEAR_EDGE_FADE_M, 0.001);
	return 1.0 - smoothstep(0.0, fade_m, dist_m);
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

// Average the 20 m fade across a far slice instead of many 1 m midpoints.
float integrate_layer_weight(float y0, float y1, float surface, float fade, float onset) {
	float a0 = y0 - surface;
	float a1 = y1 - surface;
	float am = 0.5 * (a0 + a1);
	float f0 = height_layer_weight(a0, fade, onset);
	float f1 = height_layer_weight(a1, fade, onset);
	float fm = height_layer_weight(am, fade, onset);
	return (f0 + 4.0 * fm + f1) / 6.0;
}

// Two-octave grit on both sides of the nearby edge, so a one-octave far
// grit cannot redraw the ring.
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
			// The map square is up to 512 m. Nearby steep slices are 1 m over
			// about 56 m. The rest of a long in-band path uses 2 m slices.
			const int MAX_STEPS = 448;
			float traveled = t_enter;
			bool steep = abs(ray_dir.y) >= STEEP_Y;
			for (int i = 0; i < MAX_STEPS; i++) {
				if (optical >= OPTICAL_ALPHA_CAP) {
					break;
				}
				float remain = t_exit - traveled;
				if (remain <= 0.001) {
					break;
				}
				vec3 p_now = cam + ray_dir * traveled;
				float near_w_now = nearby_weight(p_now.xz);
				float slice_cap = FAR_SLICE_M;
				if (near_w_now > 0.0 && steep) {
					slice_cap = SLICE_CAP_M;
				}
				float slice = min(remain, slice_cap);
				if (slice <= 0.000001) {
					slice = min(remain, 0.0001);
				}
				vec3 p0 = p_now;
				vec3 p1 = cam + ray_dir * (traveled + slice);
				vec3 p = cam + ray_dir * (traveled + slice * 0.5);
				traveled += slice;
				vec2 uv = (p.xz - map_origin) / extent;
				if (uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0) {
					float near_w = nearby_weight(p.xz);
					AirCell column;
					column.loaded = 0.0;
					column.height = 0.0;
					column.mixed = vec2(0.0);
					if (near_w >= 0.999) {
						column = blend_air_column(p.xz, true);
					} else if (near_w <= 0.001) {
						column = far_air_column(p.xz);
					} else {
						column = mix_air_column(far_air_column(p.xz), blend_air_column(p.xz, true), near_w);
					}
					if (column.loaded > 0.0001 && column.height > 0.0) {
						float face_exp = face_exposure(column.mixed);
						if (face_exp > 0.0001) {
							float layer = 0.0;
							if (near_w >= 0.999) {
								layer = height_layer_weight(p.y - column.height, fade, onset);
							} else if (near_w <= 0.001) {
								layer = integrate_layer_weight(p0.y, p1.y, column.height, fade, onset);
							} else {
								float near_layer = height_layer_weight(p.y - column.height, fade, onset);
								float far_layer = integrate_layer_weight(p0.y, p1.y, column.height, fade, onset);
								layer = mix(far_layer, near_layer, near_w);
							}
							float dens = face_exp * layer * column.loaded;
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
