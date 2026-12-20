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
uniform sampler2D layer0d : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D layer0n : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D layer1d : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D layer1n : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D layer2d : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D layer2n : source_color, filter_linear_mipmap, repeat_disable;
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

void fragment() {
	vec3 ray = normalize(at - eye);
	vec2 slope = ray.xy * 0.42;
	vec2 p = at.xy;

	// All buildings in a layer share the same translation.
	vec2 s = p + slope * 52.0;
	float dusk = smoothstep(0.23,0.55,lit)*(1.0-smoothstep(0.55,0.7,lit));
	float dark = smoothstep(0.55,0.7,lit);
	float h = smoothstep(-7.0,56.0,s.y);
	vec3 col = mix(sky_low,sky_top,h);
	col += dusk*vec3(0.11,0.07,0.11);
	vec2 wind = vec2(s.x*0.021+sin(TIME*0.02454369)*1.7,s.y*0.14);
	float clouds = noise(wind)*0.68+noise(wind*2.4)*0.32;
	col = mix(col,mix(sky_low,vec3(1.0),0.53-0.43*lit-0.4*rain),smoothstep(0.46,0.72,clouds)*cloud*(1.0-dark*.83));
	float sun = length(s-vec2(3.0,29.0));
	col += (1.0-rain)*(1.0-dark)*(vec3(1.0,.65,.30)*exp(-sun*.065)*(.15+.52*dusk)+vec3(1.0,.89,.61)*(1.0-smoothstep(4.7,5.1,sun)));
	for(int n=0;n<2;n++){
		float x=s.x+float(n)*112.0;
		float y=noise(vec2(x*.029,7.0))*10.0+noise(vec2(x*.08,1.0))*3.5+noise(vec2(x*.18,1.0))*1.2+9.0-6.0*float(n);
		col=mix(col,mix(far_col,sky_low,.48-float(n)*.22),1.0-smoothstep(y-.3,y+.3,s.y));
	}
	vec2 uv;
	vec4 a;
	vec4 b;
	vec3 base;
	float lamps=smoothstep(0.0,0.7,lit);

	uv=vec2(.5)-(p+slope*39.0)/vec2(320.0,160.0);
	a=texture(layer0d,uv);
	b=texture(layer0n,uv);
	base=mix(a.rgb,b.rgb,lamps);
	base=mix(base,base*vec3(1.18,.77,.68)+vec3(.054,.012,.046),dusk);
	base=mix(base, mix(far_col,sky_low,.27),0.42*(1.0-.62*dark));
	col=mix(col,base,a.a);

	uv=vec2(.5)-(p+slope*23.0)/vec2(320.0,160.0);
	a=texture(layer1d,uv);
	b=texture(layer1n,uv);
	base=mix(a.rgb,b.rgb,lamps);
	base=mix(base,base*vec3(1.18,.77,.68)+vec3(.054,.012,.046),dusk);
	base=mix(base, mix(far_col,sky_low,.27),0.22*(1.0-.62*dark));
	col=mix(col,base,a.a);

	uv=vec2(.5)-(p+slope*8.0)/vec2(320.0,160.0);
	a=texture(layer2d,uv);
	b=texture(layer2n,uv);
	base=mix(a.rgb,b.rgb,lamps);
	base=mix(base,base*vec3(1.18,.77,.68)+vec3(.054,.012,.046),dusk);
	base=mix(base, mix(far_col,sky_low,.27),0.035*(1.0-.62*dark));
	col=mix(col,base,a.a);
	if (rain > 0.0) {
		col = mix(col, sky_low, 0.22 * rain);
		vec2 r = vec2((p.x + p.y * 0.18) / 2.2, p.y / 14.0 + TIME * 5.5);
		float drop = step(0.93, hash(floor(r) + vec2(0.0, 11.0))) * step(abs(fract(r.x) - 0.5), 0.09);
		col = mix(col, vec3(0.82, 0.86, 0.92), drop * 0.35 * rain);
	}
	ALBEDO = col;
}
