shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
varying vec4 lane;
uniform float wavelength = 1.55;
varying float phase;
void vertex() {
    phase = INSTANCE_CUSTOM.y + UV.x * 6.28318530718 * INSTANCE_CUSTOM.x / wavelength;
    VERTEX = vec3(UV.x*INSTANCE_CUSTOM.x,INSTANCE_CUSTOM.z * cos(phase)*UV.y*smoothstep(0.,0.32,UV.x*INSTANCE_CUSTOM.x),0.0);
    lane = COLOR;
}
void fragment() {
    float strength = smoothstep(0.4,0.8,length(VERTEX));
    ALBEDO = lane.rgb;
    ALPHA = strength * (0.10+0.31*UV.y*UV.y) * lane.a;
}
