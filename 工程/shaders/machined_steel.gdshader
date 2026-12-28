shader_type spatial;
varying vec3 p;
void vertex(){
	p=VERTEX;
}
void fragment(){
	float v=p.y+.08*p.x;
	float aa=1.-smoothstep(.0002,.0017,fwidth(v));
	float grain=fract(sin(floor(v*1470.)*.0365)*8031.351)-.5;
	float finish=aa*grain;
	ALBEDO=vec3(.46,.536,.594)*(.98+.075*finish);
	METALLIC=.72;
	ROUGHNESS=.33+.12*finish;
	SPECULAR=.50;
}
