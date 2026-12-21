shader_type canvas_item;
uniform float side;
void fragment(){
 vec2 uv=UV;
 float x=side<0.0?1.-uv.x:uv.x;
 float y=uv.y-.5;
 float bend=.008*sin(3.14159*x)+.005*sin(6.283*x)*exp(-3.*x);
 uv.y=.5+(y+bend)/(1.-.025);
 vec3 print_col=texture(TEXTURE,uv).rgb;
 float fold=1.-.22*exp(-44.*x)-.06*exp(-8.*x)+.025*sin(x*6.);
 float grain=fract(sin(dot(floor(uv*vec2(1100.,1400.)),vec2(12.9898,78.233)))*43758.5453);
 if(side==0.)fold=1.;
 COLOR=vec4(print_col*fold*(.986+.017*grain),smoothstep(0.,.002,min(uv.y,1.-uv.y)));
}
