shader_type spatial;
void fragment(){
vec2 p=UV*vec2(20.,400.);
float n=sin(p.y+sin(p.x+p.y*.1)*2.)*.06+fract(sin(dot(floor(p*vec2(1.,3.)),vec2(42.1,12.2)))*4234.)*.06;
ALBEDO=vec3(.39,.195,.123)*(1.+n*2.);ROUGHNESS=.57;}
