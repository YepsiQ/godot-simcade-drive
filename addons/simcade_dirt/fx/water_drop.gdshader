shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

// Use the tapered grit mesh and the launch shader's per-particle pigment.
void fragment() {
    float edge = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 2.5);
    bool silty = COLOR.r > COLOR.b;
    ALBEDO = COLOR.rgb * (silty ? 0.83 : 0.29);
    SPECULAR = 0.59;
    ROUGHNESS = silty ? 0.21 : 0.09;
    ALPHA = (silty ? 0.48 : 0.21) + 0.42 * edge;
}
