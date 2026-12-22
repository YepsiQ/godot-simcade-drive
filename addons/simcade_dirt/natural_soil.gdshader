shader_type spatial;

uniform sampler2D height_m : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D field_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D field_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D field_orh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_orh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float width_m = 72.0;
uniform vec3 clay_color;
uniform vec4 response; // absorption, film, depth scale, rim scale

varying vec2 stamp_uv;
varying vec2 profile_scale;
varying vec2 tracks;
varying vec2 fines_uv;
varying vec4 geology;

// Smooth, metre-anchored variation across all patches, including their shared edges.
vec2 cell_pair(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.xx + q.yz) * q.zy);
}

vec2 soil_noise(vec2 p) {
    vec2 i = floor(p);
    vec2 w = fract(p);
    w = w * w * (3.0 - 2.0 * w);
    return mix(mix(cell_pair(i), cell_pair(i + vec2(1.0, 0.0)), w.x),
               mix(cell_pair(i + vec2(0.0, 1.0)), cell_pair(i + vec2(1.0)), w.x), w.y);
}

vec2 turn(vec2 v) {
    return vec2(0.6 * v.x - 0.8 * v.y, 0.8 * v.x + 0.6 * v.y);
}

vec2 unturn(vec2 v) {
    return vec2(0.6 * v.x + 0.8 * v.y, -0.8 * v.x + 0.6 * v.y);
}

float profile_at(vec2 uv, vec2 scale_m) {
    float h = textureLod(height_m, uv, 0.0).r;
    return h * (h < 0.0 ? scale_m.x : scale_m.y);
}

void vertex() {
    vec2 xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
    vec2 p = xz * vec2(1.0, -1.0);
    vec2 broad = soil_noise(p * 0.113 + vec2(3.2, 8.2));
    vec2 bands = soil_noise(turn(p) * vec2(0.41, 0.68) + broad);
    vec2 lumps = soil_noise(p * 1.93 + bands);
    vec2 chips = soil_noise(turn(p) * 6.8 + vec2(7.1, 4.3));

    // Two orientations of the 3 m field scan. Fine soil has its own 2.07 m scale.
    vec2 warped = p + 0.32 * (broad - 0.5) + 0.105 * (bands - 0.5);
    UV = warped / 3.0;
    UV2 = turn(warped) / 3.43 + vec2(0.32, 0.71);
    fines_uv = unturn(p + 0.18 * bands) / 2.07;
    geology = vec4(mix(bands.x, lumps.y, 0.29), mix(broad.x, bands.y, 0.40),
                   mix(broad.y, bands.x, 0.42), mix(lumps.x, chips.y, 0.38));

    // The signed compute texture stays untouched when the user changes soil.
    // Move the sampling point by millimetres so both sides break up in world space.
    vec2 irregular = 0.020 * (lumps - 0.5) + 0.023 * (chips - 0.5);
    stamp_uv = (xz + irregular) / width_m + 0.5;
    profile_scale = response.zw * vec2(0.87 + 0.26 * lumps.y, 0.48 + 0.98 * chips.x);
    vec2 du = 1.25 / vec2(textureSize(height_m, 0));
    vec2 dx = vec2(du.x, 0.0);
    vec2 dz = vec2(0.0, du.y);
    float center = textureLod(height_m, stamp_uv, 0.0).r;
    float flank = profile_at(stamp_uv - dx, profile_scale) + profile_at(stamp_uv + dx, profile_scale)
                + profile_at(stamp_uv - dz, profile_scale) + profile_at(stamp_uv + dz, profile_scale);
    float h = center * (center < 0.0 ? profile_scale.x : profile_scale.y);
    tracks = vec2(smoothstep(0.003, 0.060, -center), smoothstep(0.002, 0.026, center));
    float clods = textureLod(field_orh, UV, 6.0).b - 0.5;
    float topsoil = clods * 0.017 + (lumps.x - 0.5) * 0.009 + (bands.x - 0.5) * 0.012;
    VERTEX.y += 0.40 * h + 0.15 * flank + topsoil * (1.0 - 0.82 * tracks.x);
}

void fragment() {
    vec2 du = 1.45 / vec2(textureSize(height_m, 0));
    vec2 ex = vec2(du.x, 0.0);
    vec2 ez = vec2(0.0, du.y);
    float dx = profile_at(stamp_uv + ex, profile_scale) - profile_at(stamp_uv - ex, profile_scale);
    float dz = profile_at(stamp_uv + ez, profile_scale) - profile_at(stamp_uv - ez, profile_scale);
    float span = 2.0 * du.x * width_m;
    vec3 n = normalize(vec3(-dx, span, -dz));
    vec3 t = normalize(vec3(span, dx, 0.0));
    vec3 b = cross(n, t);
    float pressed = tracks.x;
    float loose = tracks.y;

    // Blend by both patch size and the scanned grain heights. Rotate tangent
    // normals back into the same frame before mixing the two orientations.
    vec3 a = texture(field_orh, UV).rgb;
    vec3 c = texture(field_orh, UV2).rgb;
    vec3 fines = texture(base_orh, fines_uv).rgb;
    float shift = smoothstep(0.28, 0.72, geology.x + 0.34 * (c.b - a.b));
    vec3 orh = mix(a, c, shift);
    float silt = 0.06 + 0.49 * smoothstep(0.24, 0.81,
            geology.y + 0.30 * (fines.b - orh.b) + 0.12 * pressed - 0.12 * loose);
    orh = mix(orh, fines, silt);
    vec3 clod_color = mix(texture(field_color, UV).rgb, texture(field_color, UV2).rgb, shift);
    vec3 earth = mix(clod_color * vec3(1.06, 0.88, 0.73),
                     texture(base_color, fines_uv).rgb * vec3(0.34, 0.33, 0.31), silt);
    earth *= mix(vec3(0.77, 0.70, 0.65), vec3(1.23, 1.22, 1.15), geology.z);
    earth *= 0.88 + 0.24 * geology.w;
    vec3 na = texture(field_normal, UV).xyz * 2.0 - 1.0;
    vec3 nc = texture(field_normal, UV2).xyz * 2.0 - 1.0;
    vec3 nf = texture(base_normal, fines_uv).xyz * 2.0 - 1.0;
    vec3 detail = mix(mix(na, vec3(unturn(nc.xy), nc.z), shift), vec3(turn(nf.xy), nf.z), silt);

    // AtmosphereLab 06B separates absorption in pores from the surface film.
    // Here clods shed water, while low, compacted tracks retain it.
    float grade = 0.52 * geology.z + 0.34 * orh.b + 0.14 * geology.w
                - 0.24 * pressed + 0.18 * loose;
    float retention = clamp(1.0 - grade + 0.23 * (1.0 - orh.r), 0.0, 1.0);
    float uptake = clamp(response.x * (0.53 + 0.84 * retention), 0.0, 1.0);
    float film = smoothstep(0.0, 0.36, response.y)
               * smoothstep(-0.22, 0.21, response.y - 0.30 - grade);
    float pool = smoothstep(0.44, 0.74, response.y) * (1.0 - smoothstep(0.14, 0.34, grade))
               * smoothstep(0.84, 0.995, n.y);
    float water = max(film, pool);
    float grain = clamp(dot(earth, vec3(0.213, 0.715, 0.072)) / 0.092, 0.38, 1.75);
    earth = mix(earth, clay_color * (1.55 * grain), 0.25 * uptake);
    earth *= exp2(-uptake * (0.78 + 0.34 * retention) - 0.25 * film);
    earth *= 1.0 - 0.16 * pressed + 0.065 * loose;

    float dry = clamp(orh.g + 0.09 * (geology.w - 0.5) - 0.09 * pressed + 0.04 * loose, 0.62, 0.98);
    float damp = mix(dry, 0.61 - 0.22 * retention, uptake);
    float rough = mix(damp, 0.17 + 0.16 * orh.b + 0.085 * loose, film);
    float relief = (0.79 + 0.31 * loose - 0.32 * pressed) * (1.0 - 0.62 * water);
    vec3 grain_n = normalize(n * max(detail.z, 0.2) + (t * detail.x + b * detail.y) * relief);
    vec3 normal_ws = normalize(mix(grain_n, vec3(0.0, 1.0, 0.0), pool * 0.84));
    NORMAL = mat3(VIEW_MATRIX) * normal_ws;
    ALBEDO = earth;
    AO = mix(1.0, orh.r, 0.82 - 0.34 * water) * (1.0 - 0.15 * pressed);
    ROUGHNESS = mix(rough, 0.095 + 0.04 * geology.w, pool);
    SPECULAR = mix(0.30, 0.38, water);
}
