shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec4 tint : source_color;
uniform float strength=0.;
uniform float travelled=0.;
uniform float extent=16.;
varying float attenuation;
varying float z_local;
void vertex(){
	// 三维短光丝的轴向位置随同一时钟改变。固定种子，不使用全局 TIME。
	float axial=mod(INSTANCE_CUSTOM.r*extent-travelled,extent);
	z_local=VERTEX.z*2.;
	VERTEX.z*=.035+INSTANCE_CUSTOM.g*.48;
	VERTEX.z+=axial;
	attenuation=smoothstep(.06,.85,axial)*(1.-smoothstep(extent-1.,extent,axial))*(.28+.72*INSTANCE_CUSTOM.b);
}
void fragment(){
	float depth=length(VERTEX);
	ALBEDO=mix(tint.rgb,vec3(1.,.86,.6),.18);
	ALPHA=attenuation*strength*(1.-smoothstep(.13,1.,abs(z_local)))*smoothstep(.22,.9,depth)*(1.-smoothstep(6.,13.,depth));
}
