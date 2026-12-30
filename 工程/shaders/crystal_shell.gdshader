shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
uniform vec4 tint : source_color;
uniform float strength=1.;
uniform vec2 repeats=vec2(15.,9.);
void fragment(){
	vec2 q=UV*repeats;
	vec2 d=abs(fract(q+.5)-.5);
	vec2 aa=max(fwidth(q),vec2(.00001));
	vec2 g=(1.-smoothstep(vec2(.003),vec2(.005)+aa,d))*(1.-smoothstep(vec2(.015),vec2(.25),aa));
	float rim=pow(1.-abs(dot(normalize(NORMAL),normalize(VIEW))),3.);
	float fade=smoothstep(.13,.54,length(VERTEX))*(1.-smoothstep(6.,15.,length(VERTEX)));
	float bright=max(g.x,g.y);
	ALBEDO=tint.rgb*(.43+.45*bright+rim*.24);
	ALPHA=fade*strength*(.035+.18*bright+.065*rim);
}
