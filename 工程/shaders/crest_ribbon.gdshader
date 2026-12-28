shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
varying vec4 tint;
uniform float wavelength = 1.155;
uniform float taper = 0.36;
uniform bool fill = false;
void vertex() {
    // Draw both legs away from the atom. Negative signed length reverses the optical clock.
    float d=VERTEX.x*INSTANCE_CUSTOM.x;
    float k=6.28318530718/wavelength;
    float phi=INSTANCE_CUSTOM.y+k*d;
    float a=INSTANCE_CUSTOM.z*smoothstep(0.,taper,abs(d));
    float r=INSTANCE_CUSTOM.w;
    float value=cos(phi)*a;
    vec2 n=normalize(vec2(a*k*sin(phi),1.));
    tint=COLOR;
    if(fill){
        VERTEX=vec3(d,value*UV.y,0.);
    }else{
        VERTEX=vec3(d,value,0.)+vec3(n*r*VERTEX.y,VERTEX.z*r);
        tint.rgb*=0.88+0.18*smoothstep(-0.3,1.,VERTEX.z);
    }
}
void fragment(){
    float f=smoothstep(0.31,0.55,length(VERTEX));
    ALBEDO=tint.rgb;
    ALPHA=tint.a*f*(fill ? 0.065+0.16*UV.y*UV.y : 0.98);
}
