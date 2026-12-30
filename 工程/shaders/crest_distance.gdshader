shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// The distant light is an orientation cue, independent of the rotating crystal.
varying vec3 ray;
void vertex(){ray=VERTEX;}
void fragment(){
    vec3 d=normalize(ray);
    float y=d.y;
    float az=atan(d.x,-d.z);
    float sky=smoothstep(-.60,.45,y);
    vec3 color=mix(vec3(.0017,.005,.016),vec3(.007,.024,.058),sky);
    float glow=exp(-pow(abs(y+.02)*3.2,2.));
    color+=vec3(.004,.018,.029)*glow;
    float a=cos(az*5.0-.32);
    float b=cos(az*9.0+1.22);
    color+=vec3(.005,.039,.060)*exp(-11.*(1.-a))*glow;
    color+=vec3(.010,.014,.052)*exp(-14.*(1.-b))*glow;
    // Two soft shafts give the observer distant bearings through the turn.
    // They rotate with the sky, independently of the optical geometry.
    float west=exp(-155.*(1.-cos(az-.325)));
    float east=exp(-210.*(1.-cos(az-1.36)));
    float high=exp(-pow(abs(y-.19)*2.55,2.));
    color+=(vec3(.013,.050,.070)*west+vec3(.016,.042,.087)*east)*high;
    ALBEDO=color;
    ALPHA=1.;
}
