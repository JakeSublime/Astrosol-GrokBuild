shader_type sky;

// starfield.png, turned with the sun. star_lock is one basis written from the
// sky rig in the same update that writes the sun direction.
// U is the view's horizontal angle and wraps the width once (360 degrees).
// V is the vertical angle across the height, then clamped, so the top and
// bottom rows are pasted. U is still that horizontal angle on those rows,
// so a row is not gathered to a single point.

uniform sampler2D starfield : source_color, filter_linear, repeat_enable;
uniform mat3 star_lock;
uniform bool has_starfield = false;
uniform float starfield_height = 4096.0;

const vec3 NIGHT = vec3(0.008, 0.012, 0.032);

void sky() {
	COLOR = NIGHT;
	if (has_starfield) {
		vec3 dir = star_lock * EYEDIR;
		float len2 = dot(dir, dir);
		dir = len2 > 0.0000001 ? dir * inversesqrt(len2) : vec3(0.0, 1.0, 0.0);

		// Longitude matches the map: x = cos(lat) * cos(lon), z = cos(lat) * sin(lon).
		// fract wraps one full turn onto 0..1 exactly once.
		float u = fract(atan(dir.z, dir.x) / TAU + 0.5);

		// Latitude across the texture height. 0 is the top row (straight up).
		// Clamp holds the top row and the bottom row. The half-texel inset keeps
		// the linear filter on that row instead of wrapping it to the other edge.
		float v = 0.5 - asin(clamp(dir.y, -1.0, 1.0)) / PI;
		float row = 0.5 / starfield_height;
		v = clamp(v, row, 1.0 - row);

		COLOR = texture(starfield, vec2(u, v)).rgb;
	}
}
