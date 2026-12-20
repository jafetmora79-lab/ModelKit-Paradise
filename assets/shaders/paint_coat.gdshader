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
	ALBEDO = mix(primer, c, finished ? 1.0 : m.g);
	if (guide && here && !finished) {
		EMISSION = vec3(0.03, 0.72, 0.65) * (1.0 - m.g);
	}
	ROUGHNESS = rough;
	METALLIC = metal;
}
