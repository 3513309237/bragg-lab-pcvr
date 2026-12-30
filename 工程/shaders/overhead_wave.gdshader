shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// 局部纵向从散射点沿 +Y 量起。用波峰自身的里程作相位原点，不引入 TIME。
varying vec4 tint;
varying float lateral;
varying float path;
varying float span;
uniform bool incident = false;

void vertex() {
    float wavelength = INSTANCE_CUSTOM.x;
    float crest = INSTANCE_CUSTOM.y;
    float amplitude = INSTANCE_CUSTOM.z;
    span = INSTANCE_CUSTOM.w;
    path = UV.y * span;
    lateral = UV.x * 2.0 - 1.0;
    float phi = 6.28318530718 * (path - crest) / wavelength;
    float bend = smoothstep(0., .098, path);
    float displacement = amplitude * cos(phi) * bend;
    float width = incident ? .016 : .024;
    VERTEX = vec3(displacement + lateral * width, path, 0.);
    tint = COLOR;
}

void fragment() {
    float r = abs(lateral);
    float aa = max(.025, .55 * fwidth(lateral));
    float radius = incident ? .105 : .158;
    float core = 1. - smoothstep(radius-aa, radius+aa, r);
    float glow = exp(-6.0*r*r);
    float end = 1. - smoothstep(span-(incident ? .14 : .087), span, path);
    vec3 hue = tint.rgb * (.84 + .16*core);
    ALBEDO = hue;
    ALPHA = min(1., (core*.85 + .23*glow) * tint.a * end);
}
