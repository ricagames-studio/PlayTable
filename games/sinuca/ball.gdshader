shader_type spatial;
render_mode unshaded;

// Resina polida. A listra gira com a esfera; o reflexo das luminárias
// permanece no referencial da câmera, inclusive na mudança de orientação.
uniform vec3 pigment : source_color;
uniform bool stripe;
uniform bool cue;
varying vec3 local;
void vertex() {
    local = NORMAL;
}

void fragment() {
    vec3 n = normalize(NORMAL);
    vec3 paint = pigment;
    if (stripe) {
        paint = mix(paint, vec3(1.,0.955,0.86), smoothstep(0.52,0.585,abs(local.z)));
    }
    if (cue) {
        paint = mix(paint, vec3(0.7,0.014,0.012), smoothstep(0.987,0.996, max(max(abs(local.x),abs(local.z)),abs(local.y))));
    }
    float top = max(dot(n,normalize(vec3(-0.45,0.75,0.75))),0.);
    vec3 body = paint*(0.32+top*0.87+0.11*n.z);
    float edge = pow(1.-max(n.z,0.),2.);
    vec3 bounce = vec3(0.04,0.19,0.15)*edge+vec3(0.09)*smoothstep(0.62,0.99,-n.y);
    vec2 lamp = (n.xy-vec2(-0.32,0.49))*vec2(0.78,1.65);
    float glint = 0.58*(1.-smoothstep(0.10,0.20,length(lamp)))+0.19*exp(-13.*dot(lamp,lamp));
    glint += 0.68*pow(max(dot(n,normalize(vec3(0.55,0.54,0.42))),0.),90.);
    ALBEDO = body + bounce + vec3(glint);
}
