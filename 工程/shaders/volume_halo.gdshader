shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform vec4 tint:source_color;
uniform float visibility=1.;
uniform float cycle=0.;
void fragment(){
	vec2 q=2.*UV-1.;
	float d=length(q);
	float core=exp(-12.*d*d);
	float shell=exp(-250.*pow(abs(d-.52-.018*cos(cycle)),2.));
	float falloff=1.-smoothstep(.4,1.,d);
	ALBEDO=tint.rgb;
	ALPHA=visibility*(.32*core+.16*shell+.075*falloff)*smoothstep(.2,.48,length(VERTEX));
}
