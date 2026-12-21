shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float peel;
uniform int face;
varying float lifted;
void vertex(){
	lifted=smoothstep(.03,.6,peel);
	if(face!=0){
		VERTEX.z+=lifted*(.045+.025*sin(UV.x*44.+UV.y*6.+peel*19.));
	}
}
void fragment(){
	vec2 u=UV;
	float border=min(min(u.x,1.-u.x),min(u.y,1.-u.y));
	float fold=exp(-border*21.);
	float ripple=sin(83.*u.x+13.*sin(7.*u.y))+sin(114.*u.y+8.*cos(u.x*8.));
	float d=u.x+.35*u.y+.21*VIEW.x+.05*ripple*fold+.09*lifted*sin(u.y*24.);
	float shine=exp(-pow(abs(d-.31)*13.,2.))+.72*exp(-pow(abs(d-.98)*25.,2.));
	float crease=face>=3 ? exp(-110.*abs(min(u.y,1.-u.y)-.7*min(u.x,1.-u.x))) : 0.;
	float a=.045+.50*shine+fold*(.23+.08*ripple)+crease*.42+lifted*(.24+.09*ripple);
	ALBEDO=mix(vec3(.62,.81,.94),vec3(1.),min(1.,shine+fold));
	ALPHA=clamp(a,0.,.82)*(1.-smoothstep(.04,.32,peel));
}
