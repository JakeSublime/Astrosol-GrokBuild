shader_type particles;

// World-space motes that rise off faces a live lamp can hit, in the nearby
// 3 by 3 of 16 m chunks. Height comes from dust_map.r. Exposure comes from
// the same stored top-face dust_map B/A targets as air, mixed with mote_map
// previous settled gains by ramp group progress. Group id 0 uses the target.
// Live lamp fraction scales each mixed gain, then motes keep the stronger
// lamp. A lit wall does not fill a shaded floor. Spawn only on a loaded cell
// whose mixed top-face exposure is above the spawn floor. The mote box sits
// on the local surface band, not on camera height. Spawn Y comes from the
// map surface. Process keeps a mote while it stays in the nearby XZ and
// above that surface, up through the 20 m fade. No voxel sample. Godot
// particle start() and process() cannot return.

uniform sampler2D dust_map : filter_nearest, repeat_disable;
uniform sampler2D mote_map : filter_nearest, repeat_disable;
uniform vec2 map_origin = vec2(0.0);
uniform float map_extent = 512.0;
uniform vec3 mote_min = vec3(0.0);
uniform vec3 mote_size = vec3(48.0, 88.0, 48.0);
uniform float dust_amount = 0.0;
uniform float mote_opacity = 0.0;
uniform float height_fade_m = 20.0;
uniform vec3 dust_color = vec3(0.55, 0.52, 0.48);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 giant_dir = vec3(0.0, 1.0, 0.0);
uniform float sun_frac = 0.0;
uniform float giant_frac = 0.0;
// ramp_progress[i] is group i+1. Group id 0 is settled and uses the target.
uniform float ramp_progress[16];
uniform float ramp_group_count = 0.0;

// Spawn still needs a little exposure. Opacity follows the fade, including below this.
const float SPAWN_EXPOSURE_MIN = 0.01;
const int RAMP_GROUP_MAX = 16;

float hash11(uint n) {
	n = (n << 13U) ^ n;
	n = n * (n * n * 15731U + 789221U) + 1376312589U;
	return float(n & 0x7fffffffU) / float(0x7fffffff);
}

vec4 sample_map(vec2 xz) {
	vec2 uv = (xz - map_origin) / max(map_extent, 0.001);
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec4(0.0);
	}
	return texture(dust_map, uv);
}

vec4 sample_mote_map(vec2 xz) {
	vec2 uv = (xz - map_origin) / max(map_extent, 0.001);
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec4(0.0);
	}
	return texture(mote_map, uv);
}

// RGBA8 texture() is 0-1. Height 0 is an empty cell.
float map_height(vec2 xz) {
	return sample_map(xz).r * 255.0;
}

// Group id 0, or an id outside the live count, uses progress 1 so the mix
// lands on the target. Live ids 1..ramp_group_count read ramp_progress[id-1].
float ramp_progress_for_group(float group_id) {
	float progress = 1.0;
	int gid = int(round(group_id));
	int count = int(round(clamp(ramp_group_count, 0.0, float(RAMP_GROUP_MAX))));
	if (gid >= 1 && gid <= count) {
		for (int i = 0; i < RAMP_GROUP_MAX; i++) {
			if (i + 1 == gid) {
				progress = clamp(ramp_progress[i], 0.0, 1.0);
			}
		}
	}
	return progress;
}

// Target unscaled top-face sun/giant gain is dust_map B/A. Ramp map R is
// group id 0-255, G/B are previous settled sun/giant gain. Group 0 uses the
// target. Nearby motes keep this ramp.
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

// Same mixed top-face exposure as air: stronger of mixed sun and giant after
// the live lamp fraction. Unloaded cells stay at 0.
float mixed_mote_exposure(vec2 xz) {
	vec4 dust_cell = sample_map(xz);
	float surface_y = dust_cell.r * 255.0;
	float exposure = 0.0;
	if (surface_y > 0.0 && dust_cell.g >= 0.5) {
		vec4 ramp_cell = sample_mote_map(xz);
		vec2 mixed = mixed_face_gains(dust_cell, ramp_cell);
		exposure = max(
			mixed.x * clamp(sun_frac, 0.0, 1.0),
			mixed.y * clamp(giant_frac, 0.0, 1.0)
		);
	}
	return exposure;
}

void start() {
	uint seed = NUMBER * 747796405U + RANDOM_SEED * 2891336453U;
	bool placed = false;
	vec3 spawn = mote_min;
	float exposure = 0.0;
	if (dust_amount > 0.0) {
		for (int attempt = 0; attempt < 16; attempt++) {
			seed = seed * 1664525U + 1013904223U;
			float rx = hash11(seed);
			seed = seed * 1664525U + 1013904223U;
			float rz = hash11(seed);
			seed = seed * 1664525U + 1013904223U;
			float ry = hash11(seed);
			vec2 xz = mote_min.xz + vec2(rx, rz) * mote_size.xz;
			vec4 dust_cell = sample_map(xz);
			float surface_y = dust_cell.r * 255.0;
			float cell_exp = 0.0;
			if (surface_y > 0.0 && dust_cell.g >= 0.5) {
				cell_exp = mixed_mote_exposure(xz);
			}
			if (surface_y > 0.0 && dust_cell.g >= 0.5 && cell_exp > SPAWN_EXPOSURE_MIN) {
				// Spawn on the map surface, not on mote_min.y or camera height.
				float y = surface_y + 0.15 + ry * 1.4;
				spawn = vec3(xz.x, y, xz.y);
				exposure = cell_exp;
				placed = true;
			}
		}
	}
	if (!placed) {
		ACTIVE = false;
	} else {
		TRANSFORM[3].xyz = spawn;
		seed = seed * 1664525U + 1013904223U;
		float rise = mix(0.10, 0.28, hash11(seed));
		seed = seed * 1664525U + 1013904223U;
		float drift_x = mix(-0.06, 0.06, hash11(seed));
		seed = seed * 1664525U + 1013904223U;
		float drift_z = mix(-0.06, 0.06, hash11(seed));
		VELOCITY = vec3(drift_x, rise, drift_z);
		COLOR = vec4(dust_color, 0.88 * mote_opacity * exposure);
	}
}

void process() {
	if (ACTIVE) {
		TRANSFORM[3].xyz += VELOCITY * DELTA;
		vec3 p = TRANSFORM[3].xyz;
		bool outside = p.x < mote_min.x || p.x > mote_min.x + mote_size.x || p.z < mote_min.z || p.z > mote_min.z + mote_size.z;
		float surface_y = map_height(p.xz);
		// Keep the mote on the local surface band. Camera height does not kill it.
		if (outside || surface_y <= 0.0 || p.y > surface_y + height_fade_m) {
			ACTIVE = false;
		} else {
			float life = clamp(1.0 - (p.y - surface_y) / max(height_fade_m, 0.001), 0.15, 1.0);
			float exposure = mixed_mote_exposure(p.xz);
			COLOR = vec4(dust_color, 0.82 * life * mote_opacity * exposure);
		}
	}
}
