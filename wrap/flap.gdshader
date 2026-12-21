shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_never;
uniform vec2 start;
uniform vec2 finish;
uniform vec2 half_size;
uniform float first;
uniform float second;
uniform float peel;
uniform float curl;
varying vec2 point;
varying float lift;
void vertex(){
	float t=UV.y;
	vec2 edge=mix(start,finish,UV.x);
	vec2 p=edge*t;
	point=p/half_size;
	vec2 dir=normalize(start+finish);
	float v=1.-t;
	// Release the left edge first, carrying the film toward the grip.
	float delay=.22*(point.x+1.)*.5+.045*sin(p.y*1.4+p.x*.45);
	float loose=smoothstep(.01+delay,.61+delay,peel);
	float pinch=smoothstep(.0,.48,peel)*v*v;
	float pull=loose+(1.-loose)*pinch;
	float phase=p.y*2.4+.65*sin(p.x*.95)+.38*sin(p.y*3.1);
	float pleat=sin(phase)+.32*sin(phase*2.31+p.x*1.8);
	float rumple=sin(p.x*2.8+p.y*1.2)+.54*cos(p.y*4.8-p.x);
	float bunch=smoothstep(.5,.9,peel);
	float grip=10.*peel+smoothstep(.81,1.,peel)*19.;
	float flap=curl*v*v*(1.-pull);
	vec2 pos=p+dir*flap*.56;
	pos.x=mix(pos.x,grip+p.x*.21+rumple*.34,pull);
	pos.y=mix(pos.y,p.y*.34+pleat*.39+.45*sin(p.x*.64),pull);
	pos.y+=.55*pull*sin(1.4*peel+p.x*.4);
	lift=flap*1.25+pull*(2.1+.52*pleat+.31*rumple+.55*bunch);
	VERTEX=vec3(pos.x,-.055-lift,pos.y);
}
void fragment(){
	float d1=abs(point.x+point.y);
	float d2=abs(point.x-point.y);
	float edge=1.-max(abs(point.x),abs(point.y));
	float s1=step(.001,first)*step(.5+.5*point.x,first);
	float s2=step(.001,second)*step(.5-.5*point.x,second);
	float seam=max(s1*exp(-60.*d1),s2*exp(-60.*d2));
	float ripple=sin(point.x*46.+point.y*12.)*sin(point.y*38.+peel*16.);
	float h=point.x+.43*point.y+.11*lift+.026*ripple;
	float gleam=exp(-12.*abs(h-.38))+.7*exp(-16.*abs(h+.61));
	float crease=abs(normalize(cross(dFdx(VERTEX),dFdy(VERTEX))).z);
	float glint=pow(1.-crease,2.);
	float alpha=.056+.40*gleam+.16*exp(-edge*23.)+.32*seam*(1.-smoothstep(.0,.38,peel))+min(1.,lift)*(.115+.08*ripple+.6*glint);
	ALBEDO=mix(vec3(.48,.66,.78),vec3(1.),min(1.,gleam+.75*glint+.24));
	ALPHA=clamp(alpha,0.,.92);
}
