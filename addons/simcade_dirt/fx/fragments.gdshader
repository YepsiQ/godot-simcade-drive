shader_type spatial;
render_mode cull_disabled;

varying vec4 pigment;
varying vec3 piece;

void vertex() {
    pigment = COLOR;
    piece = VERTEX;
    VERTEX *= 1.0 - smoothstep(0.78, 1.0, INSTANCE_CUSTOM.x);
}

void fragment() {
    float wet = pigment.a;
    float fleck = 0.5 + 0.5 * sin(dot(piece, vec3(18.7, 9.6, 22.1)));
    ALBEDO = pigment.rgb * (0.81 + 0.35 * fleck);
    ROUGHNESS = mix(0.89, 0.23, wet) + 0.065 * (fleck - 0.5);
    SPECULAR = 0.24 + 0.16 * wet;
}
