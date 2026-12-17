shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// Drops on the window pane while it rains: most sit still, a few run down and leave a short wet trail.

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.7, 289.3))) * 23758.5453); }

void fragment() {
	vec2 cm = vec2(UV.x * 192.0, UV.y * 112.0);
	float a = 0.0;
	float shine = 0.0;
	// resting drops
	vec2 g = cm / 4.5;
	vec2 id = floor(g);
	if (hash(id) > 0.55) {
		vec2 c = vec2(0.25) + 0.5 * vec2(hash(id + 1.3), hash(id + 2.7));
		vec2 d = (fract(g) - c) * 4.5;
		float r = 0.35 + 0.55 * hash(id + 4.1);
		float m = 1.0 - smoothstep(r * 0.7, r, length(d));
		a = m * 0.42;
		shine = m * smoothstep(-r, r, d.y);
	}
	// running drops
	float col = floor(cm.x / 9.0);
	if (hash(vec2(col, 7.0)) > 0.45) {
		float speed = 5.0 + 14.0 * hash(vec2(col, 8.0));
		float head = mod(TIME * speed + 200.0 * hash(vec2(col, 9.0)), 150.0);
		float x = (col + 0.5) * 9.0 + sin(cm.y * 0.22 + col) * 0.9;
		float dx = abs(cm.x - x);
		float m = 1.0 - smoothstep(0.7, 1.1, length(vec2(dx, (cm.y - head) * 0.75)));
		float trail = (1.0 - smoothstep(0.2, 0.55, dx)) * clamp(1.0 - (head - cm.y) / 26.0, 0.0, 1.0) * step(cm.y, head);
		a = max(a, max(m * 0.6, trail * 0.28));
		shine = max(shine, m);
	}
	ALBEDO = mix(vec3(0.45, 0.52, 0.60), vec3(0.95, 0.97, 1.0), shine);
	ALPHA = a;
}
