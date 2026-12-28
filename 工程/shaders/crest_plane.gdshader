shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
varying vec4 tint;
uniform vec2 cells=vec2(44.,12.);
void vertex(){tint=COLOR;}
void fragment(){
    vec2 q=(UV-vec2(0.5))*cells;
    vec2 d=fract(q+vec2(0.5))-vec2(0.5);
    float r=dot(d,d);
    float distance_to_eye=length(VERTEX);
    float edge=1.-smoothstep(.34,.5,max(abs(UV.x-.5),abs(UV.y-.5)));
    float weight=smoothstep(.48,1.8,distance_to_eye)*(1.-smoothstep(10.,23.,distance_to_eye));
    // 远处原子和近处球体共用晶格位置，靠近眼睛时整张晶面柔和隐去。
    ALBEDO=tint.rgb;
    ALPHA=tint.a*edge*weight*(.055+.24*exp(-r*62.)+.53*exp(-r*625.));
}
