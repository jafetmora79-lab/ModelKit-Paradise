shader_type spatial;
void fragment(){
vec2 p=UV*vec2(110.,84.);
vec2 d=abs(fract(p-.5)-.5)/fwidth(p);
ALBEDO=mix(vec3(.068,.241,.217),vec3(.45,.64,.53),.64*(1.-smoothstep(.0,.85,min(d.x,d.y))));}
