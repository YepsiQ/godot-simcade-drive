shader_type spatial;

uniform sampler2D height_m : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D tread_map : hint_default_black, filter_linear, repeat_disable;
uniform bool use_treads = false;
uniform sampler2D landform : filter_linear, repeat_disable;
uniform float height_range;
uniform float now_s;
uniform sampler2D field_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D field_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D field_orh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_orh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float width_m = 72.0;
uniform bool network = false;
uniform float land_width = 72.0;
uniform vec2 focus_xz = vec2(0.0);
uniform vec4 region_bounds = vec4(0.0);
uniform vec4 dry_response = vec4(0.03, 0.0, 0.30, 0.19);
uniform bool use_blend_map = false;
uniform sampler2D blend_map : hint_default_white, filter_linear, repeat_disable;
uniform vec3 weather = vec3(0.0); // rain intensity, surface wetness, puddle fill
varying float standing_water;
varying float verge;
uniform vec3 clay_color;
uniform vec4 response; // absorption, film, depth scale, rim scale
uniform bool dry_exit = false;
uniform vec2 exit_range = vec2(-18.0, -13.0);
uniform float depth_gain = 1.0;
varying vec4 local_response;

varying vec2 stamp_uv;
varying vec2 tread_uv;
varying vec2 profile_scale;
varying vec2 tracks;
varying vec2 fines_uv;
varying vec4 geology;
varying vec3 soil_state; // firmness, water retention, loam
varying vec2 land_slope;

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
    return clamp(h * (h < 0.0 ? scale_m.x : scale_m.y), -0.158, 0.055);
}

void vertex() {
    vec2 xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
    bool regional = region_bounds.z > 0.0;
    vec2 base_uv = regional ? (xz - region_bounds.xy) / region_bounds.zw : xz / land_width + 0.5;
    vec2 blend = use_blend_map ? textureLod(blend_map, base_uv, 0.0).rg : vec2(1.0);
    float exit_z = network ? abs(xz.y + 36.0) - 36.0 : xz.y;
    float soft = regional ? blend.r : smoothstep(exit_range.x, exit_range.y, exit_z);
    local_response = mix(dry_response, response, dry_exit ? soft : 1.0);
    standing_water = weather.z * blend.g;
    vec2 ground_uv = (xz - ((regional || network) ? MODEL_MATRIX[3].xz : vec2(0.0))) / width_m + 0.5;
    base_uv = xz / land_width + 0.5;
    vec4 land = textureLod(landform, base_uv, 0.0);
    verge = network ? 1.0 - land.a : 0.0;
    if (network) land.a = clamp(0.5 + (land.g - 0.56 + 0.4 * verge) * 0.38, 0.0, 1.0);
    soil_state = land.gba;
    float firm = land.g;
    float friable = 1.0 - firm;
    float step_uv = 1.0 / float(textureSize(landform, 0).x);
    vec2 offset_x = vec2(step_uv, 0.0);
    vec2 offset_z = vec2(0.0, step_uv);
    float sx = textureLod(landform, base_uv + offset_x, 0.0).r - textureLod(landform, base_uv - offset_x, 0.0).r;
    float sz = textureLod(landform, base_uv + offset_z, 0.0).r - textureLod(landform, base_uv - offset_z, 0.0).r;
    vec2 extent_m = vec2(land_width);
    land_slope = vec2(sx, sz) * height_range / (2.0 * extent_m * step_uv);
    vec2 p = xz * vec2(1.0, -1.0);
    vec2 broad = soil_noise(p * 0.113 + vec2(3.2, 8.2));
    vec2 bands = soil_noise(turn(p) * vec2(0.41, 0.68) + broad);
    vec2 lumps = soil_noise(p * 1.93 + bands);
    vec2 chips = soil_noise(turn(p) * 6.8 + vec2(7.1, 4.3));

    // Two orientations of the 3 m field scan. Fine soil has its own 2.07 m scale.
    vec2 warped = p + 0.47 * (broad - 0.5) + 0.16 * (bands - 0.5) + 0.27 * (land.ag - 0.5);
    UV = warped / 3.0;
    UV2 = turn(warped) / 3.43 + vec2(0.32, 0.71);
    fines_uv = unturn(p + 0.18 * bands) / 2.07;
    geology = vec4(mix(bands.x, lumps.y, 0.29), mix(broad.x, bands.y, 0.40),
                   mix(broad.y, bands.x, 0.42), mix(lumps.x, chips.y, 0.38));

    // The signed compute texture stays untouched when the user changes soil.
    // Move the sampling point by millimetres so both sides break up in world space.
    vec2 irregular = (0.028 * (lumps - 0.5) + 0.026 * (chips - 0.5)) * (0.74 + 0.66 * friable);
    stamp_uv = ground_uv + irregular / width_m;
    tread_uv = mix(ground_uv, stamp_uv, 0.26);
    float yield_factor = (1.14 - 0.26 * firm) * (0.93 + 0.14 * lumps.y);
    float heave = (0.47 + 0.70 * chips.x + 0.34 * lumps.x) * (0.78 + 0.48 * friable);
    float nearby = (regional || network) ? 1.0 - smoothstep(18.0, 23.0, distance(xz, focus_xz)) : 1.0;
    profile_scale = local_response.zw * vec2(yield_factor * depth_gain, heave) * nearby;
    vec2 du = (1.32 + 0.34 * friable) / vec2(textureSize(height_m, 0));
    vec2 dx = vec2(du.x, 0.0);
    vec2 dz = vec2(0.0, du.y);
    float center = textureLod(height_m, stamp_uv, 0.0).r;
    float flank = profile_at(stamp_uv - dx, profile_scale) + profile_at(stamp_uv + dx, profile_scale)
                + profile_at(stamp_uv - dz, profile_scale) + profile_at(stamp_uv + dz, profile_scale);
    float h = clamp(center * (center < 0.0 ? profile_scale.x : profile_scale.y), -0.158, 0.055);
    tracks = vec2(smoothstep(0.001, 0.056, -center), smoothstep(0.001, 0.024, center)) * nearby;
    float mix_scan = smoothstep(0.25, 0.75, geology.x);
    float clods = mix(textureLod(field_orh, UV, 5.9).b, textureLod(field_orh, UV2, 5.8).b, mix_scan) - 0.5;
    float chips_m = clods * 0.032 + (lumps.x - 0.5) * 0.020 + (chips.y - 0.5) * 0.009;
    float topsoil = chips_m * (0.42 + 0.89 * friable + 0.38 * tracks.y) * (1.0 - 0.88 * tracks.x);
    // At zero relief flatten the scan's loose clods too, never the live cut.
    topsoil *= smoothstep(0.0, 0.10, height_range);
    float edge = smoothstep(0.0, 4.0, min(-xz.y - 168.0, 240.0 + xz.y));
    VERTEX.y += edge * ((land.r - 0.5) * height_range + topsoil + 0.32 * h + 0.17 * flank);
}

void fragment() {
    vec2 du = 1.68 / vec2(textureSize(height_m, 0));
    vec2 ex = vec2(du.x, 0.0);
    vec2 ez = vec2(0.0, du.y);
    float dx = profile_at(stamp_uv + ex, profile_scale) - profile_at(stamp_uv - ex, profile_scale);
    float dz = profile_at(stamp_uv + ez, profile_scale) - profile_at(stamp_uv - ez, profile_scale);
    float span = 2.0 * du.x * width_m;
    dx += land_slope.x * span;
    dz += land_slope.y * span;
    vec3 n = normalize(vec3(-dx, span, -dz));
    vec3 t = normalize(vec3(span, dx, 0.0));
    vec3 b = cross(n, t);
    float pressed = tracks.x;
    float loose = tracks.y;
    float firm = soil_state.x;
    float moisture = soil_state.y;
    float loam = soil_state.z;
    // Only the exposed wet sheen and dark fresh colour settle. The geometry
    // persists until X clears both channels of the GPU texture.
    float last_s = textureLod(height_m, stamp_uv, 0.0).g;
    float age = max(now_s - last_s, 0.0);
    float fresh = exp2(-age / 19.0) * (pressed + 0.53 * loose);

    // Resolve the small depressions independently of the 4.7 cm vertex grid.
    // Widen the slope filter with the projected footprint, then fade subpixel lugs.
    vec2 tread_slope = vec2(0.0);
    float compressed = 0.0;
    float footprint_m = width_m * max(length(dFdx(tread_uv)), length(dFdy(tread_uv)));
    if (use_treads && pressed > 0.001 && footprint_m < 0.050) {
        float visibility = (1.0 - smoothstep(0.012, 0.050, footprint_m)) * smoothstep(0.0, 0.24, pressed);
        float radius_m = max(width_m / float(textureSize(tread_map, 0).x), footprint_m * 0.60);
        vec2 tx = vec2(radius_m / width_m, 0.0);
        vec2 tz = vec2(0.0, radius_m / width_m);
        // Approximately 3, 7 and 12 mm for the three approved soil responses.
        float relief_m = (0.0014 + 0.0059 * local_response.z) * (1.08 - 0.16 * firm);
        float contact = textureLod(tread_map, tread_uv, 0.0).r;
        vec3 to_eye = mat3(INV_VIEW_MATRIX) * VIEW;
        vec2 offset_uv = -to_eye.xz * (contact * relief_m * 0.26 / max(0.42, to_eye.y)) / width_m;
        vec2 query = tread_uv + offset_uv * visibility;
        float sx = textureLod(tread_map, query + tx, 0.0).r - textureLod(tread_map, query - tx, 0.0).r;
        float sz = textureLod(tread_map, query + tz, 0.0).r - textureLod(tread_map, query - tz, 0.0).r;
        tread_slope = vec2(sx, sz) * (visibility * relief_m / (2.0 * radius_m));
        compressed = contact * visibility;
    }

    // Blend by both patch size and the scanned grain heights. Rotate tangent
    // normals back into the same frame before mixing the two orientations.
    vec3 a = texture(field_orh, UV).rgb;
    vec3 c = texture(field_orh, UV2).rgb;
    vec3 fines = texture(base_orh, fines_uv).rgb;
    float shift = smoothstep(0.25, 0.75, geology.x + 0.34 * (c.b - a.b) + 0.21 * (loam - 0.5));
    vec3 orh = mix(a, c, shift);
    float silt = 0.035 + 0.68 * smoothstep(0.24, 0.82, 0.52 * geology.y + 0.48 * firm
            + 0.37 * (fines.b - orh.b) + 0.18 * pressed - 0.20 * loose);
    orh = mix(orh, fines, silt);
    vec3 clod_color = mix(texture(field_color, UV).rgb, texture(field_color, UV2).rgb, shift);
    vec3 earth = mix(clod_color * vec3(1.06, 0.88, 0.73),
                     texture(base_color, fines_uv).rgb * vec3(0.34, 0.33, 0.31), silt);
    earth *= mix(vec3(0.75, 0.67, 0.59), vec3(1.28, 1.25, 1.16), geology.z);
    earth *= mix(vec3(1.14, 1.11, 1.04), vec3(0.89, 0.78, 0.69), loam);
    earth *= (0.82 + 0.34 * geology.w) * (0.89 + 0.26 * firm);
    // Muted stubble on the verges leaves the original road scans exposed.
    if (network) {
        float cover = smoothstep(0.14, 0.89, verge + 0.54 * (geology.w - 0.5) + 0.38 * (orh.b - 0.5));
        vec3 straw = mix(vec3(0.42, 0.88, 0.47), vec3(0.77, 1.08, 0.68), geology.x);
        earth *= mix(vec3(1.0), straw, cover * (1.0 - 0.67 * pressed));
    }
    vec3 na = texture(field_normal, UV).xyz * 2.0 - 1.0;
    vec3 nc = texture(field_normal, UV2).xyz * 2.0 - 1.0;
    vec3 nf = texture(base_normal, fines_uv).xyz * 2.0 - 1.0;
    vec3 detail = mix(mix(na, vec3(unturn(nc.xy), nc.z), shift), vec3(turn(nf.xy), nf.z), silt);

    // AtmosphereLab 06B separates absorption in pores from the surface film.
    // Here clods shed water, while low, compacted tracks retain it.
    float grade = 0.42 * (1.0 - moisture) + 0.18 * geology.z + 0.29 * orh.b + 0.11 * geology.w
                - 0.23 * pressed + 0.19 * loose - 0.095 * fresh;
    float retention = clamp(1.0 - grade + 0.22 * (1.0 - orh.r), 0.0, 1.0);
    float uptake = clamp(local_response.x * (0.57 + 0.78 * retention), 0.0, 1.0);
    float mud = smoothstep(0.53, 0.80, local_response.y);
    float film = smoothstep(0.0, 0.56, local_response.y)
               * smoothstep(-0.24, 0.26, local_response.y - 0.235 - grade);
    float pool = mud * (1.0 - smoothstep(0.085, 0.29, grade)) * smoothstep(0.85, 0.995, n.y);
    float exposed = max(weather.y, 0.35 * weather.x);
    uptake = max(uptake, exposed * (0.55 + 0.35 * retention));
    film = max(film, exposed * (0.56 + 0.42 * moisture));
    pool = max(pool, standing_water * smoothstep(0.82, 0.98, n.y));
    float water = max(film, pool);
    float grain = clamp(dot(earth, vec3(0.213, 0.715, 0.072)) / 0.092, 0.38, 1.75);
    earth = mix(earth, clay_color * (1.52 * grain), (0.25 + 0.18 * mud) * uptake);
    float absorption = uptake * (0.82 + 0.42 * retention + 0.34 * mud) + 0.23 * film;
    earth *= exp2(0.10 - absorption - 0.29 * fresh);
    earth *= 1.0 - 0.13 * pressed + 0.09 * loose;

    float dry = clamp(orh.g + 0.06 + 0.13 * (geology.w - 0.5) - 0.07 * pressed + 0.05 * loose, 0.71, 0.99);
    float damp = mix(dry, 0.62 - 0.20 * retention, uptake);
    float rough = mix(damp, 0.275 + 0.16 * orh.b + 0.08 * loose, film);
    float relief = (1.08 - 0.44 * firm + 0.32 * loose - 0.29 * pressed) * (1.0 - 0.47 * water);
    relief *= 1.0 - 0.46 * compressed;
    vec3 grain_n = normalize(n * max(detail.z, 0.2) + (t * detail.x + b * detail.y) * relief);
    vec3 normal_ws = normalize(mix(grain_n, vec3(0.0, 1.0, 0.0), pool * 0.57));
    // Positive stored detail is downward, hence positive XZ normal slope.
    normal_ws = normalize(normal_ws + vec3(tread_slope.x, 0.0, tread_slope.y) * (1.0 - 0.28 * pool));
    NORMAL = mat3(VIEW_MATRIX) * normal_ws;
    ALBEDO = earth;
    AO = mix(1.0, orh.r, 0.82 - 0.34 * water) * (1.0 - 0.15 * pressed) * (1.0 - 0.16 * compressed);
    ROUGHNESS = max(0.22, mix(rough, 0.258 + 0.065 * geology.w, pool) - 0.07 * fresh * uptake - 0.045 * compressed);
    SPECULAR = mix(0.225, 0.34, water);
}
