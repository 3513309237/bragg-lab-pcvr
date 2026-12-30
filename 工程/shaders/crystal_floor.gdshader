shader_type spatial;
render_mode unshaded;

uniform float distance_d = 2.0;
varying vec2 location;

void vertex() {
    location = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float line(float x, float width) {
    float aa = max(fwidth(x), 0.0001);
    return (1.0 - smoothstep(width, width + aa, abs(fract(x + 0.5) - 0.5))) * (1.0 - smoothstep(0.035, 0.2, aa));
}

void fragment() {
    vec2 q = location + vec2(1.0, 2.65);
    float layer = q.x / distance_d;
    float dist = length(VERTEX);
    float falloff = exp(-0.082 * dist);
    float wash = exp(-0.34 * dot(q - vec2(1.0, 0.0), q - vec2(1.0, 0.0)));
    float grid = max(line(layer * 4.0, 0.002), line(q.y / 0.58, 0.002));
    vec3 base = vec3(0.0035, 0.009, 0.028);
    vec3 color = vec3(0.008, 0.025, 0.058) + vec3(0.004,0.047,0.076) * wash;
    color += vec3(0.008, 0.033, 0.06) * grid;
    color += vec3(0.022, 0.092, 0.14) * line(layer, 0.002);
    ALBEDO = mix(base, color, falloff);
}
