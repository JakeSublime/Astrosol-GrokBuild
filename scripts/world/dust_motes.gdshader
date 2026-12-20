shader_type particles;

// World-space motes that rise off faces a live lamp can hit, in the nearby
// 3 by 3 of 16 m chunks. Height comes from the snapped world map. Exposure is
// a 0-1 fade from the live lamp fraction, a smooth horizon, and a short
// height-map shadow test. No voxel sample. Godot particle start() and
// process() cannot return.

uniform sampler2D dust_map : filter_nearest, repeat_disable;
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

// Map cell matches the 2 m snapped world map. Shadow march stays at 16 steps.
const float MAP_CELL_M = 2.0;
const int SHADOW_STEPS = 16;
// Facing 0 is the horizon. Facing 0.08 is about 4.6 degrees, so a rising lamp
// fades a top in across the same span the lamp fraction uses.
const float HORIZON_FACE_FULL = 0.08;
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

// RGBA8 texture() is 0-1. Height 0 is an empty cell.
float map_height(vec2 xz) {
	return sample_map(xz).r * 255.0;
}

bool height_shadowed(vec3 face, vec3 light) {
	vec3 p = face + light * 0.6;
	bool hit = false;
	for (int i = 0; i < SHADOW_STEPS; i++) {
		if (!hit) {
			p += light * MAP_CELL_M;
			float h = map_height(p.xz);
			if (h > 0.0 && h > p.y + 0.15) {
				hit = true;
			}
		}
	}
	return hit;
}

// 0-1 face exposure. Lamp fraction scales the look. A smooth horizon replaces
// the old 0.02 snap. A shaded face stays at 0.
float face_exposure(vec3 normal, vec3 face, vec3 lamp_dir, float lamp_frac) {
	if (lamp_frac <= 0.0 || dot(lamp_dir, lamp_dir) < 0.000001) {
		return 0.0;
	}
	vec3 light = normalize(lamp_dir);
	float horizon = smoothstep(0.0, HORIZON_FACE_FULL, dot(normal, light));
	if (horizon <= 0.0) {
		return 0.0;
	}
	if (height_shadowed(face, light)) {
		return 0.0;
	}
	return clamp(lamp_frac, 0.0, 1.0) * horizon;
}

float wall_step_exposure(vec2 xz, float surface_y, vec2 step) {
	float neighbor = map_height(xz + step * MAP_CELL_M);
	if (neighbor <= 0.0) {
		return 0.0;
	}
	vec3 normal = vec3(0.0);
	vec3 face = vec3(0.0);
	bool wall = false;
	if (neighbor <= surface_y - 1.0) {
		normal = vec3(step.x, 0.0, step.y);
		float mid_y = (neighbor + surface_y) * 0.5;
		face = vec3(xz.x + step.x * MAP_CELL_M * 0.5, mid_y + 0.05, xz.y + step.y * MAP_CELL_M * 0.5);
		wall = true;
	} else if (neighbor >= surface_y + 1.0) {
		normal = vec3(-step.x, 0.0, -step.y);
		float mid_y = (surface_y + neighbor) * 0.5;
		face = vec3(xz.x + step.x * MAP_CELL_M * 0.45, mid_y + 0.05, xz.y + step.y * MAP_CELL_M * 0.45);
		wall = true;
	}
	if (!wall) {
		return 0.0;
	}
	return clamp(
		face_exposure(normal, face, sun_dir, sun_frac) + face_exposure(normal, face, giant_dir, giant_frac),
		0.0,
		1.0
	);
}

// A live lamp must reach the local top or a neighboring wall. Exposure is the
// strongest of those faces. A shaded face gives no motes.
float cell_exposure(vec2 xz, float surface_y) {
	vec3 top_n = vec3(0.0, 1.0, 0.0);
	vec3 top_face = vec3(xz.x, surface_y + 0.05, xz.y);
	float exposed = clamp(
		face_exposure(top_n, top_face, sun_dir, sun_frac) + face_exposure(top_n, top_face, giant_dir, giant_frac),
		0.0,
		1.0
	);
	exposed = max(exposed, wall_step_exposure(xz, surface_y, vec2(1.0, 0.0)));
	exposed = max(exposed, wall_step_exposure(xz, surface_y, vec2(-1.0, 0.0)));
	exposed = max(exposed, wall_step_exposure(xz, surface_y, vec2(0.0, 1.0)));
	exposed = max(exposed, wall_step_exposure(xz, surface_y, vec2(0.0, -1.0)));
	return clamp(exposed, 0.0, 1.0);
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
				cell_exp = cell_exposure(xz, surface_y);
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
				exposure = cell_exposure(p.xz, surface_y);
			}
			COLOR = vec4(dust_color, 0.82 * life * mote_opacity * exposure);
		}
	}
}
