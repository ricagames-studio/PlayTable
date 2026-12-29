shader_type spatial;
render_mode unshaded, depth_draw_never;
void fragment() {
    float r=length(UV-vec2(0.5));
    ALBEDO=vec3(0.001,0.005,0.008);
    ALPHA=0.75*(1.-smoothstep(0.12,0.46,r));
}
