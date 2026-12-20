shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
// Encodes the visible texel of every pixel (512 x 512 cells) in RGB for a camera that matches the booth camera.
void fragment() {
	vec2 a = floor(clamp(UV, vec2(0.0), vec2(0.99999)) * 512.0);
	ALBEDO = vec3(mod(a, 256.0), 40.0 + floor(a.x / 256.0) * 45.0 + floor(a.y / 256.0) * 90.0) / 255.0;
}
