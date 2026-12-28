shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never;
uniform vec4 tint : source_color = vec4(0.55,0.76,0.82,1.0);
void fragment() {
	float edge = pow(1.-clamp(dot(normalize(VIEW),normalize(NORMAL)),0.,1.),3.5);
	vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL,0.)).xyz);
	vec3 world_ray = normalize((INV_VIEW_MATRIX * vec4(-VIEW,0.)).xyz);
	vec3 reflected = reflect(world_ray,world_normal);
	float band = smoothstep(.36,.41,reflected.y)*(1.-smoothstep(.52,.58,reflected.y));
	ALBEDO=mix(tint.rgb,vec3(.87,.94,1.),edge);
	ROUGHNESS=.135;
	SPECULAR=.63;
	ALPHA=.085+.31*edge+.06*band;
}
