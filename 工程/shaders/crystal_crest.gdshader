shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec4 tint : source_color;
uniform float visibility = 1.0;

void fragment() {
    vec2 q = 2.0 * UV - 1.0;
    float border = max(abs(q.x), abs(q.y));
    float feather = 1.0 - smoothstep(0.64, 1.0, border);
    float rim = 1.0 - smoothstep(0.0, 0.014 + fwidth(border), abs(border - 0.74));
    float marker = 1.0 - smoothstep(0.0, 0.012 + fwidth(q.y), abs(q.y));
    ALBEDO = tint.rgb;
    ALPHA = visibility * feather * (0.055 + 0.24 * rim + 0.26 * marker);
}
