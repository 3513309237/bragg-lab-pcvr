shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// 开口圆柱内的纵向光束。采用模型空间纹理，左右眼采样同一个体积。
// 束腰处的每条亮带与前方光屏同速沿 -Z 传播，停下计时就停止运动。
uniform vec4 tint : source_color;
uniform float strength=0.;
uniform float spacing=1.54;
uniform float travelled=0.;
uniform float extent=16.;
varying float axial;
varying vec2 radial;

void vertex(){
	axial=(VERTEX.y+.5)*extent;
	radial=VERTEX.xz;
}
float filaments(float angle,float repeats,float scale){
	float lane=angle*repeats;
	float index=floor(lane);
	float jitter=fract(sin(index*37.23+8.9)*5427.42);
	float offset=abs(fract(lane)-.24-.5*jitter);
	float blur=max(fwidth(lane),.008);
	return (1.-smoothstep(.0,scale+blur,offset))*(.24+.76*jitter)*scale/(scale+.38*blur);
}
void fragment(){
	float u=atan(radial.x,radial.y)/6.2831853+.5;
	float crest=(axial+travelled)/spacing;
	float p=abs(fract(crest+.5)-.5);
	float line=1.-smoothstep(.0,.012+fwidth(crest),p);
	float halo=exp(-p*p*39.);
	float plume=.5+.5*cos((axial+travelled)*1.15+4.*sin(43.9823*u));
	float fibers=filaments(u,63.,.075)+filaments(u+.013,121.,.051)*.64;
	float diffuse=filaments(u,25.,.32);
	float fade=smoothstep(0.,.72,axial)*(1.-smoothstep(extent-1.3,extent,axial));
	float distance_fade=1.-smoothstep(5.,15.,length(VERTEX));
	ALBEDO=mix(tint.rgb,vec3(1.,.83,.52),.4*line+.12*halo);
	ALPHA=fade*distance_fade*strength*(.024+.21*line+.06*halo+.37*fibers*(.55+.45*plume)+.118*diffuse);
}
