shader_type spatial;
render_mode unshaded, cull_disabled;
// The view outside the window: sky, clouds, a distant skyline, houses and trees on one card. Each layer is shifted by
// the view ray by its own depth, which gives parallax without any scenery. Coordinates are the card's own (cm).

uniform vec3 sky_top : source_color;
uniform vec3 sky_low : source_color;
uniform vec3 far_col : source_color;
uniform vec3 house_col : source_color;
uniform vec3 roof_col : source_color;
uniform vec3 tree_col : source_color;
uniform float lit = 0.0;
uniform float cloud = 0.5;
uniform float rain = 0.0;
// Supplied city photographs. tex_a fades out while tex_b fades in (preset change); amount 0 means the procedural day view shows.
uniform sampler2D tex_a : source_color, filter_linear, repeat_disable;
uniform sampler2D tex_b : source_color, filter_linear, repeat_disable;
uniform float amt_a = 0.0;
uniform float amt_b = 0.0;
uniform float drift_a = 0.0;          // slow cloud drift (uv per second), sky band only
uniform float drift_b = 0.0;
uniform float photo_rain = 0.0;       // 0..1 faint distant rain over the photograph
const vec2 IMG_CM = vec2(232.0, 116.0);   // size of the photograph on the card, centred on the opening (cm)

varying vec3 at;
varying vec3 eye;

void vertex() {
	at = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// lit windows on a grid; returns 0 for wall, 1 for a dark pane, 2 for a lit one
float panes(vec2 q, vec2 cell, float seed) {
	vec2 g = q / cell;
	vec2 f = fract(g);
	if (f.x < 0.28 || f.x > 0.72 || f.y < 0.3 || f.y > 0.72) return 0.0;
	return hash(floor(g) + seed) < lit ? 2.0 : 1.0;
}

void fragment() {
	vec3 ray = normalize(at - eye);
	vec2 slope = clamp(ray.xy / max(ray.z, 0.2), vec2(-0.7), vec2(0.45));
	vec2 p = at.xy;

	// sky and clouds
	vec2 s = p + slope * 90.0;
	float h = clamp((s.y + 20.0) / 70.0, 0.0, 1.0);
	vec3 col = mix(sky_low, sky_top, h);
	float c = noise(s * vec2(0.035, 0.07) + vec2(TIME * 0.015, 3.0)) * 0.65 + noise(s * vec2(0.09, 0.16) + vec2(TIME * 0.03, 9.0)) * 0.35;
	col = mix(col, mix(sky_low, vec3(1.0), 0.45 - rain * 0.35), smoothstep(0.52, 0.78, c) * cloud * smoothstep(-5.0, 15.0, s.y));

	// distant skyline
	vec2 q = p + slope * 55.0;
	float i = floor(q.x / 11.0);
	float top = -8.0 + hash(vec2(i, 1.0)) * 24.0;
	if (q.y < top && abs(fract(q.x / 11.0) - 0.5) < 0.46) {
		col = mix(far_col, sky_low, 0.18);
		float w = panes(q, vec2(3.2, 3.6), i);
		if (w > 1.5) col = vec3(1.0, 0.82, 0.48);
		else if (w > 0.5) col *= 0.9;
	} else if (q.y < -14.0) {
		col = far_col * 0.92;
	}

	// houses with pitched roofs
	q = p + slope * 32.0;
	i = floor(q.x / 27.0);
	float x = fract(q.x / 27.0) - 0.5;
	float eave = -30.0 + hash(vec2(i, 2.0)) * 10.0;
	float ridge = eave + 11.0 * (1.0 - abs(x) / 0.44);
	if (abs(x) < 0.44 && q.y < ridge) {
		if (q.y > eave) col = roof_col;
		else {
			col = house_col * (0.85 + 0.3 * hash(vec2(i, 5.0)));
			float w = panes(q - vec2(0.0, eave), vec2(7.0, 8.0), i + 40.0);
			if (w > 1.5) col = vec3(1.0, 0.76, 0.40);
			else if (w > 0.5) col = mix(col, sky_top * 0.6, 0.7);
		}
	} else if (q.y < -36.0) {
		col = house_col * 0.6;
	}

	// trees in front
	q = p + slope * 16.0;
	float canopy = -100.0;
	float cell = floor(q.x / 18.0);
	for (float n = -1.0; n <= 1.0; n += 1.0) {
		float id = cell + n;
		float cx = (id + 0.2 + 0.6 * hash(vec2(id, 3.0))) * 18.0;
		float r = 7.0 + 7.0 * hash(vec2(id, 4.0));
		float cy = -52.0 + 12.0 * hash(vec2(id, 6.0));
		float dx = (q.x - cx) / r;
		if (abs(dx) < 1.0) canopy = max(canopy, cy + r * sqrt(1.0 - dx * dx));
	}
	canopy += (noise(q * 0.6) - 0.5) * 3.5;
	if (q.y < max(canopy, -47.0)) {
		col = tree_col * (0.75 + 0.5 * noise(q * 0.35));
	}

	// rain falling outside, and the haze that comes with it
	if (rain > 0.0) {
		col = mix(col, sky_low, 0.22);
		vec2 r = vec2((p.x + p.y * 0.18) / 2.2, p.y / 14.0 + TIME * 5.5);
		float drop = step(0.93, hash(floor(r) + vec2(0.0, 11.0))) * step(abs(fract(r.x) - 0.5), 0.09);
		col = mix(col, vec3(0.82, 0.86, 0.92), drop * 0.45);
	}
	// the supplied photographs: fixed to the card, only the sky band drifts and a faint distant rain falls over them
	vec2 iuv = vec2(0.5 - at.x / IMG_CM.x, 0.5 - at.y / IMG_CM.y);
	float sky = smoothstep(0.36, 0.22, iuv.y);
	if (amt_a > 0.001) col = mix(col, texture(tex_a, iuv + vec2(TIME * drift_a * sky, 0.0)).rgb, amt_a);
	if (amt_b > 0.001) col = mix(col, texture(tex_b, iuv + vec2(TIME * drift_b * sky, 0.0)).rgb, amt_b);
	if (photo_rain > 0.0) {
		vec2 rr = vec2((at.x - at.y * 0.16) / 1.7, at.y / 16.0 + TIME * 4.0);
		float st = step(0.955, hash(floor(rr) + vec2(0.0, 5.0))) * step(abs(fract(rr.x) - 0.5), 0.07) * smoothstep(0.0, 1.0, 1.0 - fract(rr.y));
		col = mix(col, vec3(0.78, 0.84, 0.92), st * 0.22 * photo_rain);
	}
	ALBEDO = col;
}
