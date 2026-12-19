shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// Rain on the window pane. Cheap: two layers of drops on a grid. Resting drops sit still, some slide down in short runs,
// grow a little as they go (they swallow what they pass) and leave a thin trail. Each drop is a small lens that shows the
// city upside down; a faint wet haze bends the view a little. Confined to the window quad.

uniform sampler2D city : source_color, filter_linear, repeat_disable;
uniform float intensity = 1.0;        // fades the rain in and out on a preset change
uniform float photo = 0.0;            // 1 when a supplied photograph is outside
const vec2 IMG_CM = vec2(232.0, 116.0);
const float GLASS_Z = 13.4;           // distance from the pane to the picture card behind it (cm)

varying vec3 eye_c;
varying vec3 pos_c;

void vertex() {
	vec3 e = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	// quad space -> card space: turned half a turn about y, then GLASS_Z in front of the card
	eye_c = vec3(-e.x, e.y, -e.z - GLASS_Z);
	pos_c = vec3(-VERTEX.x, VERTEX.y, -GLASS_Z);
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.7, 289.3))) * 23758.5453); }

// picture coordinates seen through the glass at screen offset (sx right, sy up, cm) from the window centre
vec2 city_uv(vec2 s, vec3 ray) {
	vec2 h = s + vec2(-ray.x, ray.y) * (GLASS_Z / max(ray.z, 0.2));
	return vec2(0.5 + h.x / IMG_CM.x, 0.5 - h.y / IMG_CM.y);
}

// one layer: returns vec4(mask, lens offset xy (cm), shine)
vec4 layer(vec2 cm, float cell, float seed) {
	vec2 g = vec2(cm.x / cell, cm.y / (cell * 1.4));
	vec2 id = floor(g);
	vec2 f = fract(g);
	float h1 = hash(id + seed);
	float h2 = hash(id + seed + 3.7);
	float h3 = hash(id + seed + 8.1);
	if (h1 < 0.72) return vec4(0.0);
	float r = (0.07 + 0.08 * h2) * cell;                              // radius (cm)
	// slide: a slow run in short bursts, a different rhythm per drop
	float run = h3 > 0.62 ? 1.0 : 0.0;
	float ph = fract(TIME * (0.035 + 0.05 * h2) + h3 * 7.0);
	float burst = smoothstep(0.0, 0.18, ph) - smoothstep(0.45, 0.62, ph);
	float travel = burst * run * cell * 1.1;                          // cm down from the resting spot
	r *= 1.0 + 0.35 * burst * run;                                    // swallows the drops it passes
	vec2 c = vec2(0.28 + 0.44 * h2, 0.72 - 0.35 * h3) * vec2(cell, cell * 1.4);
	c.y -= travel;
	vec2 loc = vec2(f.x * cell, f.y * cell * 1.4);
	vec2 d = loc - c;
	d.y *= 0.88;
	float m = 1.0 - smoothstep(r * 0.82, r, length(d));
	// thin trail behind a sliding drop (above it)
	float tr = 0.0;
	if (run > 0.5) {
		float above = loc.y - c.y;
		float len = travel + 0.1 * cell;
		tr = (1.0 - smoothstep(0.03 * cell, 0.07 * cell, abs(loc.x - c.x))) * step(0.0, above) * (1.0 - smoothstep(0.0, len, above)) * smoothstep(0.02, 0.2, travel / cell);
	}
	return vec4(max(m, tr * 0.5), -d / max(r, 0.01), m * smoothstep(-r, r, d.y) + tr * 0.1);
}

void fragment() {
	vec2 s = vec2((UV.x - 0.5) * 192.0, (0.5 - UV.y) * 112.0);
	vec3 ray = normalize(pos_c - eye_c);
	vec2 cm = s + vec2(0.0, 40.0);
	vec4 a = layer(cm, 3.6, 1.0);
	vec4 b = layer(cm * 1.0 + vec2(17.0, 9.0), 6.2, 6.0);
	float mask = max(a.x, b.x);
	vec4 L = b.x > a.x ? b : a;
	// the lens: inverted, magnified view of the city through the drop (offset -d)
	vec3 lens = texture(city, city_uv(s + L.yz * 0.35, ray)).rgb;
	lens = lens * 0.92;
	vec3 base = mix(vec3(0.45, 0.52, 0.60), lens, photo);
	float rim = smoothstep(0.55, 1.0, length(L.yz));
	vec3 col = mix(base, vec3(0.92, 0.96, 1.0), L.w * 0.05);
	col *= 1.0 - 0.25 * rim;
	// faint wet haze: very light, so the city stays readable
	float haze = 0.05 + 0.04 * hash(floor(cm * 0.5));
	float alpha = clamp(mask * (0.32 * photo + 0.3 * (1.0 - photo)), 0.0, 1.0);
	ALBEDO = col;
	ALPHA = max(alpha, haze * 0.0) * intensity;
}
