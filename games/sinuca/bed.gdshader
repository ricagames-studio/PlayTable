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
    if (finish == 1) {
        c=mix(c,vec3(c.g*0.085,c.g*0.59,c.b*1.83),felt);
    } else if (finish == 2) {
        c=mix(c,vec3(c.g*1.23,c.g*0.084,c.b*0.17),felt);
    }
    ALBEDO=c;
}
