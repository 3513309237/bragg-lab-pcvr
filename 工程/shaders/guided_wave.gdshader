shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// One instance per physical path segment. X advances along the ray, Y is its
// transverse field, Z gives the trace a finite thickness in both eyes.
uniform float wave_number = 4.07999;
uniform float travelled = 0.0;
uniform float model_unit = 0.20;
uniform vec2 joint_axis = vec2(0.0, 1.0);
uniform vec2 joint_size = vec2(0.073, 0.0071);
varying vec3 paint;
varying float field;
varying float base;

void vertex() {
    float start = INSTANCE_CUSTOM.x;
    float run = INSTANCE_CUSTOM.y;
    float height = INSTANCE_CUSTOM.z;
    float radius = INSTANCE_CUSTOM.w;
    float x = VERTEX.x * run;
    float phase = (start + x - travelled) * wave_number;
    field = cos(phase);
    base = UV.y;
    // Match both rings at the bend, with no extra distance or phase delay.
    bool incoming = start == 0.0;
    float blend = 1.0 - smoothstep(0.0, 0.36, incoming ? run - x : x);
    vec2 axis = vec2(incoming ? joint_axis.x : -joint_axis.x, joint_axis.y);
    axis = normalize(mix(vec2(0.0, 1.0), axis, blend));
    float amp = mix(height, joint_size.x, blend) * (1.0 - base);
    vec2 n = normalize(vec2(amp * sin(phase) * wave_number, model_unit));
    n = mat2(vec2(axis.y, -axis.x), axis) * n;
    float r = mix(radius, joint_size.y, blend) * (1.0 - 0.48 * base);
    VERTEX = vec3(vec2(x * model_unit, 0.0) + axis * (amp * field) + n * VERTEX.y * r, VERTEX.z * r);
    paint = COLOR.rgb;
}

void fragment() {
    // Dither in the same near-eye range as the lattice while keeping opaque depth.
    float proximity = length(VERTEX);
    if (proximity < 0.62) {
        float threshold = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(0.06711, 0.00584))));
        if (smoothstep(0.35, 0.62, proximity) <= threshold) {
            discard;
        }
    }
    float crest = smoothstep(0.73, 1.0, field);
    vec3 trace = paint * (0.79 + 0.21 * field) + vec3(0.66 * crest);
    ALBEDO = mix(trace, paint * 0.19, base);
}
