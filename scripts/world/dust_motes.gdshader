shader_type particles;

// World-space motes that rise off faces a live lamp can hit, in the nearby
// 3 by 3 of 16 m chunks. Height comes from the snapped world map. Mote
// exposure comes from a second map baked with the 16-step height-map shadow
// test. The look scales that stored unscaled sun and giant exposure by the
// live lamp fraction, then adds and clamps. A shaded face still gives no
// motes. No voxel sample. Godot particle start() and process() cannot return.

uniform sampler2D dust_map : filter_nearest, repeat_disable;
uniform sampler2D mote_map : filter_nearest, repeat_disable;
uniform vec2 map_origin = vec2(0.0);
uniform float map_extent = 512.0;
uniform vec3 mote_min = vec3(0.0);
uniform vec3 mote_size = vec3(48.0, 24.0, 48.0);
uniform float dust_amount = 0.0;
uniform float mote_opacity = 0.0;
uniform float height_fade_m = 20.0;
uniform vec3 dust_color = vec3(0.55, 0.52, 0.48);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 giant_dir = vec3(0.0, 1.0, 0.0);
uniform float sun_frac = 0.0;
uniform float giant_frac = 0.0;

// Spawn still needs a little exposure. Opacity follows the fade, including below this.
const float SPAWN_EXPOSURE_MIN = 0.01;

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

// Stored mote exposure is unscaled. Live lamp fraction scales each lamp,
// then motes add the two lamps and clamp.
float stored_mote_exposure(vec2 xz) {
	vec4 cell = sample_mote_map(xz);
	if (cell.a < 0.5) {
		return 0.0;
	}
	return clamp(
		cell.r * clamp(sun_frac, 0.0, 1.0) + cell.g * clamp(giant_frac, 0.0, 1.0),
		0.0,
		1.0
	);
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
			float surface_y = map_height(xz);
			float cell_exp = 0.0;
			if (surface_y > 0.0) {
				cell_exp = stored_mote_exposure(xz);
			}
			if (surface_y > 0.0 && cell_exp > SPAWN_EXPOSURE_MIN) {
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
		if (outside || p.y > surface_y + height_fade_m) {
			ACTIVE = false;
		} else {
			float life = clamp(1.0 - (p.y - surface_y) / max(height_fade_m, 0.001), 0.15, 1.0);
			float exposure = 0.0;
			if (surface_y > 0.0) {
				exposure = stored_mote_exposure(p.xz);
			}
			COLOR = vec4(dust_color, 0.82 * life * mote_opacity * exposure);
		}
	}
}
