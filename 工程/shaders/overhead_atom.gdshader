shader_type spatial;
render_mode unshaded, shadows_disabled;
varying vec3 tint;

void vertex() {
    tint = COLOR.rgb;
}

void fragment() {
    vec3 n = normalize(NORMAL);
    vec3 l = normalize(vec3(-.45,.72,.58));
    float key = max(0.,dot(n,l));
    float rim = pow(1.-clamp(dot(n,VIEW),0.,1.),2.6);
    float spec = pow(max(0.,dot(n,normalize(l+VIEW))),28.);
    ALBEDO = tint * (.26 + .63*key + .38*rim) + vec3(.18,.28,.35)*spec;
}
