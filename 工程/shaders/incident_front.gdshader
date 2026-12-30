shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// 与光路轴正交的等相位截面，中心透明，截面边界与真实圆柱相接。
// 避免接近眼睛时整片过曝，尤其适用于双眼同时渲染。
uniform vec4 tint : source_color;
uniform float strength=0.;
void fragment(){
	vec2 coord=2.*UV-1.;
	float r=length(coord);
	float aa=max(fwidth(r),.001);
	float ring=1.-smoothstep(.002,.009+aa,abs(r-.965));
	float inner=1.-smoothstep(.001,.006+aa,abs(r-.865));
	float shoulder=exp(-44.*(r-.935)*(r-.935));
	float glow=exp(-21.*(r-.955)*(r-.955));
	float edge=1.-smoothstep(.967,1.,r);
	float aperture=smoothstep(.19,.84,r);
	float angle=atan(coord.x,coord.y);
	float ticks=smoothstep(.72,.98,cos(angle*48.))*(1.-smoothstep(.04,.11,aa));
	float depth=length(VERTEX);
	float haze=smoothstep(.14,.77,depth)*(1.-smoothstep(4.,13.,depth));
	ALBEDO=mix(tint.rgb,vec3(1.,.88,.63),ring*.57+inner*.18);
	ALPHA=strength*haze*edge*(.013*aperture+.047*glow+.073*shoulder+.44*ring+(.26*ticks+.038)*inner);
}
