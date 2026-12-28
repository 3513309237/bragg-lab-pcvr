shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

// Wave amplitude is schematic. The longitudinal coordinate and phase are
// identical to those used by the crest markers on the two representative rays.
uniform vec4 tint : source_color;
uniform float opacity_limit=.84;
uniform float wave_number = 4.07999046;
uniform float path_start = 0.0;
uniform float segment_length = 1.0;
uniform float travelled = 0.0;
uniform float field_height = 0.145;
uniform float field_width = 1.5;
uniform bool incident = false;
varying float lateral;
varying float phase;
varying float path;

void vertex() {
    path = (0.5 - VERTEX.z) * segment_length;
    lateral = VERTEX.x * 2.0;
    phase = (path_start + path - travelled) * wave_number;
    VERTEX = vec3(lateral * field_width, field_height * cos(phase), -path);
}

void fragment() {
    float across = abs(lateral);
    float center = 1.0 - smoothstep(0.0, 0.008 + fwidth(lateral), across);
    float envelope = 1.0 - smoothstep(0.64, 1.0, across);
    float front = 1.0 - cos(phase);
    float ridge = 1.0 - smoothstep(0.0, 0.014 + fwidth(front), front);
    float pulse = 0.5 + 0.5 * cos(phase);
    float outline = 1.0 - smoothstep(0.0, 0.008 + fwidth(lateral), abs(across - 0.67));
    float start = incident ? 1.0 : smoothstep(0.0, 0.5, path);
    float end = incident ? smoothstep(0.0, 0.18, segment_length - path) : 1.0;
    float spread = (0.052 + 0.106 * pulse + 0.28 * ridge + 0.105 * outline) * envelope * start * end;
    ALBEDO = tint.rgb;
    ALPHA = min(opacity_limit, 0.63 * center + spread) * smoothstep(.35,1.08,length(VERTEX));
}
