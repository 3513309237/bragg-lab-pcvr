shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;
varying vec4 tint;
void vertex() {
    tint = COLOR;
}
void fragment() {
    float r = length(UV * 2. - vec2(1.));
    float t = 0.74 * exp(-r*r*5.1) + 0.42 * exp(-r*r*19.);
    ALBEDO = tint.rgb;
    ALPHA = t * tint.a * smoothstep(0.42,0.68,length(VERTEX));
}
