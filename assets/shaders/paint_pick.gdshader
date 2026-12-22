shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
// Encodes the visible texel of every pixel (512 x 512 cells) in RGB for a camera that matches the booth camera.
// The bytes read back must be exactly the code: the renderer converts colours on the way out, so ALBEDO is pre-bent
// to cancel that. Without it many values came back changed and those texels could never be sprayed (dots).
void fragment() {
	vec2 a = floor(clamp(UV, vec2(0.0), vec2(0.99999)) * 512.0);
	vec3 code = vec3(mod(a, 256.0), 40.0 + floor(a.x / 256.0) * 45.0 + floor(a.y / 256.0) * 90.0) / 255.0;
	vec3 lin = mix(pow((code + 0.055) / 1.055, vec3(2.4)), code / 12.92, lessThan(code, vec3(0.04045)));
	if (OUTPUT_IS_SRGB) {
		// Compatibility renderer: it applies a cubic approximation of sRGB-to-linear, then the power curve back.
		lin = pow((code + 0.055) / 1.055, vec3(2.4));
		vec3 x = code;
		for (int i = 0; i < 6; i++) {
			vec3 f = x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878);
			vec3 d = x * (x * 0.915918033 + 1.364342222) + 0.012522878;
			x = max(x - (f - lin) / d, vec3(0.0));
		}
		ALBEDO = x;
	} else {
		ALBEDO = lin;
	}
}
