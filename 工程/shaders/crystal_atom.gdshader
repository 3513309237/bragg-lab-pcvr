shader_type spatial;
render_mode unshaded;

uniform vec4 tint : source_color;
uniform float size_factor=1.;
uniform float ripple=-5.;
uniform vec3 board_center=vec3(0.);
uniform vec2 board_extents=vec2(0.);
uniform mat4 control_frame;
uniform vec2 control_extents=vec2(0.);
varying float light_pulse;
void vertex() {
    // Fade very close centres equally for both eyes, using the head centre.
    float distance_to_head=length(MODEL_MATRIX[3].xyz-CAMERA_POSITION_WORLD);
    float r=length(MODEL_MATRIX[3].xyz-vec3(MODEL_MATRIX[3].x,1.52,-2.65));
    light_pulse=1.-smoothstep(.0,.57,abs(r-ripple));
    // 只淡出挡在观察面与双眼中心之间的背景晶格，近看与侧看使用同一规则。
    float aperture=1.;
    vec3 ray=MODEL_MATRIX[3].xyz-CAMERA_POSITION_WORLD;
    if(board_extents.x>0. && abs(ray.z)>.0001) {
        float t=(board_center.z-CAMERA_POSITION_WORLD.z)/ray.z;
        if(t>.965) {
            vec2 diff=abs(CAMERA_POSITION_WORLD.xy+t*ray.xy-board_center.xy)-board_extents;
            aperture=smoothstep(.07,.22,max(diff.x,diff.y)/max(1.,t));
        }
    }
    // 右侧操作区可调整倾角和距离。将摄像机与晶粒投到面板局部坐标后求交。
    // 额外留出半瞳距与晶粒半径，双眼共用的中心相机也不会漏掉边缘。
    if(control_extents.x>0.) {
        vec3 eye=(control_frame*vec4(CAMERA_POSITION_WORLD,1.)).xyz;
        vec3 delta=(control_frame*vec4(ray,0.)).xyz;
        if(abs(delta.z)>.0001) {
            float t=-eye.z/delta.z;
            if(t>.95) {
                vec2 outside=abs(eye.xy+t*delta.xy)-control_extents;
                aperture=min(aperture,smoothstep(.085,.185,max(outside.x,outside.y)/max(1.,t)));
            }
        }
    }
    VERTEX*=aperture*size_factor*smoothstep(.12,.39,distance_to_head);
}

void fragment() {
    // Same local key light in both eyes. A rim separates the spheres at oblique views.
    vec3 n = normalize(NORMAL);
    vec3 v = normalize(VIEW);
    vec3 light_dir = normalize(vec3(-0.55, 0.78, 0.44));
    float key = max(0.0, dot(n, light_dir));
    float edge = pow(1.0 - max(0.0, dot(n, v)), 2.4);
    float spot = pow(max(0.0, dot(n, normalize(v + light_dir))), 32.0);
    float haze = 1.0 / (1.0 + 0.009 * dot(VERTEX, VERTEX));
    float rim = pow(1.0 - clamp(dot(n,v),0.,1.), 3.4);
    float soft = max(0.,dot(n,normalize(vec3(.79,-.26,.36))));
    float caustic=pow(max(0.,dot(n,normalize(v+vec3(.8,-.68,.2)))),12.);
    ALBEDO = mix(vec3(0.007, 0.018, 0.048), tint.rgb * (0.115 + 0.76 * key + 0.53 * edge + .23 * soft + .8 * light_pulse) + vec3(.83 * spot + .23 * rim + .08 * caustic + .35 * light_pulse), haze);
}
