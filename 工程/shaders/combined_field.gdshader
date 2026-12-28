shader_type spatial;
// A phase-matched far-field cut along a common outgoing direction.
// The actual N-layer signal is independent of this progressive k-layer display.
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;
uniform float magnitude=0.;
uniform float phase=0.;
uniform float wave_number=4.08;
uniform float travelled=0.;
uniform float reference=7.4;
varying float lateral;
varying float path;
varying float field;
void vertex(){
	lateral=VERTEX.x*2.;
	path=.5-VERTEX.z;
	float angle=(reference+path*2.1-travelled)*wave_number+phase;
	field=magnitude*cos(angle);
	VERTEX=vec3(lateral*.51,.26*field,-path*2.1);
}
void fragment(){
	float ridge=1.-smoothstep(.022,.043+fwidth(lateral),abs(lateral));
	float width=1.-smoothstep(.12,.98,abs(lateral));
	float edge=1.-smoothstep(.014,.027+fwidth(lateral),abs(abs(lateral)-.74));
	float alpha=(.82*ridge+.14*width+.26*edge)*(.56+.44*abs(field));
	ALBEDO=vec3(1.,.57,.12);
	ALPHA=alpha*smoothstep(.0,.07,path)*(1.-smoothstep(.92,1.,path));
}
