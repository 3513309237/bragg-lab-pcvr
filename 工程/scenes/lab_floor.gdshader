shader_type spatial;
render_mode cull_back;
varying vec3 room;

float grain(vec2 p) {
	vec3 h = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}
float contact(vec2 center,vec2 half_size) {
	vec2 dist = max(abs(room.xz - center) - half_size, vec2(0.));
	return 1. - smoothstep(0., .33, length(dist));
}
void vertex() {
	room = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}
void fragment() {
	vec2 uv = room.xz;
	vec2 width = max(fwidth(uv),vec2(.0002));
	vec2 seam = abs(fract(uv / 1.25 + .5) - .5) * 1.25;
	vec2 joint = (1. - smoothstep(vec2(0.), width + .002, seam)) * min(.002 / width, vec2(1.));
	float speckle = (grain(floor(uv * 375.)) - .5) * (1. - smoothstep(.0005,.0035,max(width.x,width.y)));
	float ao = .24 * contact(vec2(0.,-1.25), vec2(.94,.61));
	ao += .20 * contact(vec2(.15,-3.55), vec2(4.03,.34));
	ao += .20 * contact(vec2(-4.6,.4), vec2(.33,2.04));
	ao += .22 * contact(vec2(4.37,-1.33), vec2(.405,1.12));
	ao += .12 * smoothstep(3.71, 4., abs(room.z+.10));
	ao += .12 * smoothstep(4.72, 5., abs(room.x));
	float patch=sin(uv.x*3.15+.63*cos(uv.y*4.1))*sin(uv.y*2.49);
	float wash=exp(-.52*(uv.y+2.85)*(uv.y+2.85))*smoothstep(.47,1.75,abs(uv.x))*(1.-smoothstep(3.9,4.97,abs(uv.x)));
	float reveal=1.-smoothstep(.00,.155,min(4.-abs(room.z+.10),5.-abs(room.x)));
	ALBEDO = vec3(.422,.468,.50) * (1. - ao*1.27 - .22 * max(joint.x, joint.y) + .06 * speckle + .014*patch - reveal*.09)+vec3(.046,.060,.072)*wash;
	ROUGHNESS = .41 + .069 * speckle + .027 * patch + reveal*.12;
	SPECULAR = .35;
}
