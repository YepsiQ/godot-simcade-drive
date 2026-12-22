shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

// Reuse the original geometry as the receiver. Its paint, glass and wheel
// materials are never sampled or replaced. Object space survives driving.
uniform sampler2D deposits : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D liquid : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_orh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_mud_pbr = false;
uniform float mud_roughness = 0.86;
uniform float mud_bump = 1.60;
uniform float mud_wetness = 0.38;
uniform bool layered = false;
uniform int layers = 7;
uniform vec2 wheel_z;
uniform mat4 to_shell;
uniform vec3 bounds_min;
uniform vec3 bounds_size;
uniform int role;
uniform int corner = -1;
uniform float radius_m = 0.34;
uniform float strength = 1.0;

varying vec3 local_pos;
varying vec3 local_n;
varying vec3 sv_x;
varying vec3 sv_y;
varying vec3 sv_z;

void vertex() {
    local_pos = (to_shell * vec4(VERTEX, 1.0)).xyz;
    local_n = normalize(mat3(to_shell) * NORMAL);
    mat3 mv = mat3(MODELVIEW_MATRIX);
    mat3 inv_shell = inverse(mat3(to_shell));
    sv_x = normalize(mv * inv_shell[0]);
    sv_y = normalize(mv * inv_shell[1]);
    sv_z = normalize(mv * inv_shell[2]);
    VERTEX += NORMAL * 0.00055;
}

vec2 panel_uv(vec2 pos, vec2 origin, vec2 extent) {
    vec2 px = origin + vec2(0.5) + clamp(pos, vec2(0.0), vec2(1.0)) * (extent - 1.0);
    return px / vec2(2048.0, 1024.0);
}

float grit(vec3 p) {
    vec3 cell = fract(floor(p) * vec3(0.1031, 0.1030, 0.0973));
    cell += dot(cell, cell.yzx + 33.33);
    return fract((cell.x + cell.y) * cell.z);
}

vec3 tri_sample(sampler2D tex, vec3 pos, vec3 w, float scale) {
    return texture(tex, pos.zy * scale).rgb * w.x
         + texture(tex, pos.xz * scale).rgb * w.y
         + texture(tex, pos.xy * scale).rgb * w.z;
}

vec3 tri_normal_delta(sampler2D ntex, vec3 pos, vec3 w, float scale) {
    vec3 nx = texture(ntex, pos.zy * scale).rgb * 2.0 - 1.0;
    vec3 ny = texture(ntex, pos.xz * scale).rgb * 2.0 - 1.0;
    vec3 nz = texture(ntex, pos.xy * scale).rgb * 2.0 - 1.0;
    // OpenGL (+Y) tangent deltas mapped onto object-space triplanar axes.
    vec3 dx = vec3(0.0, nx.y, nx.x) * w.x;
    vec3 dy = vec3(ny.x, 0.0, -ny.y) * w.y;
    vec3 dz = vec3(nz.x, nz.y, 0.0) * w.z;
    return dx + dy + dz;
}

void fragment() {
    vec3 p = clamp((local_pos - bounds_min) / bounds_size, vec3(0.0), vec3(1.0));
    vec4 soil;
    vec2 film = vec2(0.0);
    bool show_film = layered && (layers & 4) != 0;
    float exposure = 1.0;
    vec3 n_loc = normalize(local_n);
    if (corner >= 0) {
        vec2 disc = 0.5 + local_pos.yz / (2.0 * radius_m);
        vec2 wheel_uv = panel_uv(disc, vec2(256.0 * float(corner), 768.0), vec2(256.0));
        soil = textureLod(deposits, wheel_uv, 0.0);
        if (show_film) film = textureLod(liquid, wheel_uv, 0.0).rg;
        exposure = role == 4 ? 0.58 : 1.0;
    } else {
        vec3 weight = pow(abs(n_loc), vec3(3.0));
        weight /= max(dot(weight, vec3(1.0)), 0.001);
        if (layered) {
            // Carry the arch spray around the inner walls, including downward
            // facing lips that would normally sample the roof projection.
            vec2 dz = abs(vec2(p.z) - wheel_z) * bounds_size.z;
            float h = p.y * bounds_size.y;
            float radial = length(vec2(min(dz.x, dz.y), h - radius_m));
            float outer = smoothstep(0.19, 0.37, abs(p.x - 0.5));
            float arch = 1.0 - smoothstep(1.27, 1.72, radial / radius_m);
            float skirt = (1.0 - smoothstep(0.19, 0.42, h)) * weight.y;
            weight = mix(weight, vec3(1.0, 0.0, 0.0), outer * max(arch, skirt));
        }
        vec2 side = panel_uv(p.zy, vec2(step(0.5, p.x) * 1024.0, 0.0), vec2(1024.0, 384.0));
        vec2 endcap = panel_uv(p.xy, vec2(step(0.5, p.z) * 512.0, 384.0), vec2(512.0, 384.0));
        vec2 deck = panel_uv(p.zx, vec2(1024.0, 384.0), vec2(1024.0, 512.0));
        soil = textureLod(deposits, side, 0.0) * weight.x
             + textureLod(deposits, deck, 0.0) * weight.y
             + textureLod(deposits, endcap, 0.0) * weight.z;
        if (show_film) {
            film = textureLod(liquid, side, 0.0).rg * weight.x
                 + textureLod(liquid, deck, 0.0).rg * weight.y
                 + textureLod(liquid, endcap, 0.0).rg * weight.z;
        }
        // Leave windows translucent between the specks, and keep lamps legible.
        if (role == 1) exposure = mix(0.42, 0.76, smoothstep(0.20, 0.44, abs(p.x - 0.5)));
        if (role == 2) exposure = 0.34;
        exposure *= 1.0 - 0.68 * smoothstep(0.80, 1.0, p.y);
    }

    // Dual-scale triplanar sampling from SharedSurfaceLibrary dry_mud_field_001.
    vec3 tw = pow(abs(n_loc), vec3(4.0));
    tw /= max(dot(tw, vec3(1.0)), 0.001);
    float footprint = max(length(dFdx(local_pos)), length(dFdy(local_pos)));
    float fine = mix(grit(local_pos * 355.0), 0.50, smoothstep(0.001, 0.006, footprint));
    float fleck = mix(grit(local_pos * 121.0), 0.50, smoothstep(0.004, 0.016, footprint));
    float grain = 0.57 * fine + 0.43 * fleck;

    vec3 tex_alb = vec3(0.16, 0.09, 0.045);
    vec3 tex_orh = vec3(0.82, 0.85, 0.50);
    vec3 tex_nd = vec3(0.0);
    if (has_mud_pbr) {
        vec3 alb_macro = tri_sample(mud_albedo, local_pos, tw, 1.45);
        vec3 alb_micro = tri_sample(mud_albedo, local_pos + vec3(0.37, 0.19, 0.53), tw, 4.30);
        tex_alb = mix(alb_macro, alb_micro, 0.42);
        vec3 orh_macro = tri_sample(mud_orh, local_pos, tw, 1.45);
        vec3 orh_micro = tri_sample(mud_orh, local_pos + vec3(0.37, 0.19, 0.53), tw, 4.30);
        tex_orh = mix(orh_macro, orh_micro, 0.46);
        vec3 nd_macro = tri_normal_delta(mud_normal, local_pos, tw, 1.45);
        vec3 nd_micro = tri_normal_delta(mud_normal, local_pos + vec3(0.37, 0.19, 0.53), tw, 4.30);
        tex_nd = nd_macro * 0.65 + nd_micro * 0.85;
    }

    if (layered) {
        if ((layers & 1) == 0) soil.r = 0.0;
        if ((layers & 2) == 0) {
            soil.gba = vec3(0.0);
            film.g = 0.0;
        }
    }
    float powder = soil.r;
    float mud = soil.g;
    float water = soil.b;
    float lump = soil.a;
    float earth = clamp((mud + 0.35 * lump) / max(0.02, mud + 0.35 * lump + 0.58 * powder), 0.0, 1.0);
    float clump_mask = smoothstep(0.08, 0.58, lump);
    float mud_h = tex_orh.b;
    float mud_ao = mix(1.0, tex_orh.r, 0.72 * earth);

    // Modulate crust edge with real soil height so splatters break into gritty clumps.
    float crust_mod = mix(0.76 + 0.48 * grain, 0.62 + 0.76 * mud_h, has_mud_pbr ? earth : 0.0);
    float crust = max(mud, lump) * crust_mod;
    float mud_alpha = smoothstep(0.025, 0.68, crust);
    float alpha = 1.0 - (1.0 - 0.72 * powder) * (1.0 - mud_alpha);
    alpha = clamp(alpha * strength * exposure, 0.0, 0.995);
    float dry_coverage = alpha;
    float bead = smoothstep(0.018, 0.69, film.r);
    float sheen = smoothstep(0.001, 0.22, film.r);
    float silt = smoothstep(0.004, 0.27, film.g);

    // Combined screen-space thickness gradient + triplanar PBR micro-normal relief.
    float bump_gain = mud_bump;
    float height = (0.00022 * powder + 0.0022 * mud + 0.0068 * lump)
                 * (0.68 + 0.78 * mud_h) * (0.85 + 0.30 * grain) * exposure * max(0.2, bump_gain * 0.65);
    height += 0.00255 * bead + 0.00022 * sheen;
    vec3 dx = dFdx(VERTEX);
    vec3 dy = dFdy(VERTEX);
    vec3 n = normalize(NORMAL);
    vec3 r1 = cross(dy, n);
    vec3 r2 = cross(n, dx);
    float det = dot(dx, r1);
    vec3 slope = (r1 * dFdx(height) + r2 * dFdy(height)) * sign(det) / max(abs(det), 1e-8);
    vec3 view_nd = (sv_x * tex_nd.x + sv_y * tex_nd.y + sv_z * tex_nd.z) * (FRONT_FACING ? 1.0 : -1.0);
    float normal_strength = bump_gain * (0.28 + 0.52 * earth + 0.65 * clump_mask) * smoothstep(0.03, 0.30, dry_coverage);
    NORMAL = normalize(n - slope / (1.0 + 0.45 * length(slope)) + view_nd * normal_strength);

    float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
    float liquid_alpha = (0.060 * sheen + (0.14 + 0.32 * rim) * bead + 0.39 * silt);
    alpha += (1.0 - alpha) * liquid_alpha;
    if (alpha < 0.003) discard;

    // Physical mud wetness: realistic damp clay, never glossy painted clearcoat.
    float wet_eff = clamp(max(water * 0.48, mud_wetness) * smoothstep(0.06, 0.42, earth), 0.0, 1.0);
    vec3 dust_col = mix(vec3(0.24, 0.16, 0.095), tex_alb * 1.42, has_mud_pbr ? 0.65 : 0.0);
    vec3 mud_col = has_mud_pbr ? (tex_alb * vec3(1.05, 0.92, 0.78)) : vec3(0.14, 0.075, 0.032);
    // Darken wet mud & heavy clumps organically; preserve crevice AO shading.
    mud_col *= mix(1.0, 0.52, wet_eff);
    mud_col *= mix(1.0, 0.72, clump_mask);
    mud_col *= mud_ao * (0.86 + 0.28 * mud_h);
    ALBEDO = mix(dust_col, mud_col, earth);

    // Suppress vehicle paint's metallic and clearcoat response under mud.
    METALLIC = 0.0;
    CLEARCOAT = 0.0;
    CLEARCOAT_ROUGHNESS = 1.0;

    float tex_r = has_mud_pbr ? tex_orh.g : 0.85;
    float dry_r = clamp(mix(0.95, tex_r * 1.08, earth) * (mud_roughness / 0.86), 0.48, 0.99);
    // Higher crevices stay rougher/matte; raised wet clay tops get subtle damp sheen only.
    float damp_r = clamp(mix(0.68, 0.44, mud_h) * (0.85 + 0.30 * tex_r), 0.42, 0.90);
    ROUGHNESS = clamp(mix(dry_r, damp_r, wet_eff * 0.78), 0.42, 0.99);
    SPECULAR = mix(0.10, 0.28, wet_eff) * (0.72 + 0.42 * mud_h);

    if (show_film && film.r > 0.0) {
        // Clear film transmits the underlying paint/glass. Only suspended
        // minerals contribute brown pigment before they settle.
        vec3 tint = mix(vec3(0.025, 0.035, 0.045), vec3(0.121, 0.059, 0.022), silt);
        ALBEDO = mix(tint, ALBEDO * (1.0 - 0.32 * sheen), dry_coverage / alpha);
        ROUGHNESS = mix(ROUGHNESS, 0.095 + 0.13 * silt, 0.64 * sheen + 0.36 * bead);
        SPECULAR = mix(SPECULAR, 0.59, sheen);
        EMISSION = vec3(0.32, 0.39, 0.45) * rim * bead * (1.0 - 0.72 * silt);
    }
    ALPHA = alpha;
}
