shader_type sky;

// Night sky from the view direction. Quantizing EYEDIR keeps every patch,
// including straight up, the same kind of sky. No panorama, so no pole pinch or seam.

const float GRID = 192.0;
const float STAR_CUTOFF = 0.999;
const vec3 NIGHT = vec3(0.008, 0.012, 0.032);

float hash_cell(vec3 cell) {
	vec3 p = fract(cell * vec3(0.1031, 0.11369, 0.13787));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 cell = floor(dir * GRID) + vec3(512.0);
	float h = hash_cell(cell);
	vec3 color = NIGHT;
	if (h > STAR_CUTOFF) {
		float bright = mix(0.55, 1.0, fract(h * 17.0));
		float tint = fract(h * 43.0);
		vec3 star = vec3(bright);
		if (tint > 0.84) {
			star = vec3(bright, bright * 0.90, bright * 0.72);
		} else if (tint < 0.10) {
			star = vec3(bright * 0.72, bright * 0.84, bright);
		}
		color = star;
	}
	COLOR = color;
}
