shader_type spatial;
render_mode unshaded;

uniform sampler2D surface : source_color, filter_linear_mipmap_anisotropic;
uniform int finish;
void fragment() {
    vec2 border = abs(UV - vec2(0.5)) * vec2(1774.,887.) - vec2(810.,367.);
    if (length(max(border, vec2(0.))) > 66.) { discard; }
    vec3 c = texture(surface, UV).rgb;
    // Altera só o pano e as tabelas. O latão e a madeira conservam a cor.
    float felt = smoothstep(0.0,0.02,c.g-c.r);
    // Os mesmos bicos e as mesmas caçapas em todas as mesas.
    float light = dot(c,vec3(0.29,0.58,0.13));
    if (finish == 1) {
        vec3 chrome = mix(vec3(0.17,0.36,0.64),vec3(0.89,1.05,1.26),smoothstep(0.08,0.23,light))*light;
        c = mix(chrome,vec3(c.g*0.085,c.g*0.59,c.b*1.83),felt);
    } else if (finish == 2) {
        vec3 lacquer = mix(vec3(c.r*1.33,c.g*0.26,c.b*0.6), c, smoothstep(0.09,0.3,light));
        c = mix(lacquer,vec3(c.g*1.23,c.g*0.084,c.b*0.17),felt);
    }
    ALBEDO=c;
}
