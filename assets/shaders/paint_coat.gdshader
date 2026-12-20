shader_type spatial;
render_mode cull_disabled;
// Paint It Myself: shows the original textured finish where the module's mask says it has been sprayed.
// coat: 512 x 512 RG8, red = factory palette index of the texel, green = sprayed amount.
uniform sampler2D art : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D coat : filter_nearest, repeat_disable;
uniform int active = 0;
uniform bool guide = false;
uniform bool finished = false;
uniform float rough = 0.49;
uniform float metal = 0.0;
void fragment() {
	vec3 c = texture(art, UV).rgb;
	vec2 m = texelFetch(coat, ivec2(clamp(UV, vec2(0.0), vec2(0.99999)) * 512.0), 0).rg;
	float v = dot(c, vec3(0.25, 0.6, 0.15));
	vec3 primer = vec3(0.285, 0.314, 0.348) * (0.72 + 0.4 * sqrt(v));
	bool here = int(round(m.r * 255.0)) == active;
	// continuous look: a texel next to sprayed paint of the same colour group shows the finish too (the data stays exact),
	// and a light first pass already reads as paint
	ivec2 p = ivec2(clamp(UV, vec2(0.0), vec2(0.99999)) * 512.0);
	float g = m.g;
	ivec2 d[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
	for (int i = 0; i < 4; i++) {
		vec2 n = texelFetch(coat, clamp(p + d[i], ivec2(0), ivec2(511)), 0).rg;
		if (abs(n.r - m.r) < 0.002) {
			g = max(g, n.g * 0.9);
		}
	}
	float reveal = clamp(g * 4.0, 0.0, 1.0);
	ALBEDO = mix(primer, c, finished ? 1.0 : reveal);
	if (guide && here && !finished) {
		EMISSION = vec3(0.03, 0.72, 0.65) * (1.0 - reveal);
	}
	ROUGHNESS = rough;
	METALLIC = metal;
}
