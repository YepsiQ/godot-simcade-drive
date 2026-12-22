shader_type spatial;

uniform sampler2D height_m : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D base_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_orh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float width_m;
uniform float scan_m = 2.07;
varying vec2 field_uv;
varying float relief;

void vertex() {
    vec2 world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
    field_uv = world_xz / width_m + 0.5;
    UV = world_xz * vec2(1.0, -1.0) / scan_m;
    relief = textureLod(height_m, field_uv, 0.0).r;
    VERTEX.y += relief;
}

float soil_at(vec2 at) {
    return textureLod(height_m, at, 0.0).r;
}

void fragment() {
    vec2 du = 1.0 / vec2(textureSize(height_m, 0));
    float dx = soil_at(field_uv + vec2(du.x, 0.0)) - soil_at(field_uv - vec2(du.x, 0.0));
    float dz = soil_at(field_uv + vec2(0.0, du.y)) - soil_at(field_uv - vec2(0.0, du.y));
    float step_m = width_m * du.x * 2.0;
    vec3 n = normalize(vec3(-dx, step_m, -dz));
    vec3 t = normalize(vec3(step_m, dx, 0.0));
    vec3 b = cross(n, t);

    vec3 detail = texture(base_normal, UV).rgb * 2.0 - 1.0;
    vec3 orh = texture(base_orh, UV).rgb;
    vec3 albedo = texture(base_color, UV).rgb;
    float packed_dirt = smoothstep(0.0, 0.065, -relief);
    vec3 normal_ws = normalize(n * detail.z + (t * detail.x + b * detail.y) * mix(0.68, 0.42, packed_dirt));
    NORMAL = mat3(VIEW_MATRIX) * normal_ws;
    ALBEDO = albedo * (1.0 - 0.16 * packed_dirt);
    AO = mix(1.0, orh.r, 0.85) * (1.0 - 0.22 * packed_dirt);
    ROUGHNESS = clamp(orh.g - 0.08 * packed_dirt, 0.52, 1.0);
    SPECULAR = 0.28;
}
