uniform sampler2D deposits : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D liquid : hint_default_black, filter_linear, repeat_disable;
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
uniform bool soil_enabled = false;
varying vec3 soil_pos;
varying vec3 soil_n;
vec2 panel_uv(vec2 pos, vec2 origin, vec2 extent) {
    vec2 px = origin + vec2(0.5) + clamp(pos, vec2(0.0), vec2(1.0)) * (extent - 1.0);
    return px / vec2(2048.0, 1024.0);
}

float grit(vec3 p) {
    vec3 cell = fract(floor(p) * vec3(0.1031, 0.1030, 0.0973));
    cell += dot(cell, cell.yzx + 33.33);
    return fract((cell.x + cell.y) * cell.z);
}

void mix_deposits(vec3 local_pos, vec3 local_n, vec3 view_pos, vec3 eye_dir,
    inout vec3 surface_normal, inout vec3 base_color, inout float base_roughness,
    inout float base_specular, inout vec3 base_emission, out float coverage) {
    coverage = 0.;
    if (!soil_enabled) return;
    vec3 dirt_color, dirt_emission = vec3(0.);
    float dirt_rough, dirt_specular;

    vec3 p = clamp((local_pos - bounds_min) / bounds_size, vec3(0.0), vec3(1.0));
    vec4 soil;
    vec2 film = vec2(0.0);
    bool show_film = layered && (layers & 4) != 0;
    float exposure = 1.0;
    if (corner >= 0) {
        vec2 disc = 0.5 + local_pos.yz / (2.0 * radius_m);
        vec2 wheel_uv = panel_uv(disc, vec2(256.0 * float(corner), 768.0), vec2(256.0));
        soil = textureLod(deposits, wheel_uv, 0.0);
        if (show_film) film = textureLod(liquid, wheel_uv, 0.0).rg;
        exposure = role == 4 ? 0.58 : 1.0;
    } else {
        vec3 weight = pow(abs(normalize(local_n)), vec3(3.0));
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
        exposure *= 1.0 - 0.65 * smoothstep(0.85, 1.0, p.y);
    }
    float footprint = max(length(dFdx(local_pos)), length(dFdy(local_pos)));
    float fine = mix(grit(local_pos * 355.0), 0.50, smoothstep(0.001, 0.006, footprint));
    float fleck = mix(grit(local_pos * 121.0), 0.50, smoothstep(0.004, 0.016, footprint));
    float grain = 0.57 * fine + 0.43 * fleck;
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
    float wet = water * smoothstep(0.015, 0.38, mud);
    float crust = max(mud, lump) * (0.82 + 0.36 * grain);
    float alpha = 1.0 - (1.0 - 0.78 * powder) * (1.0 - smoothstep(0.012, 0.87, crust));
    alpha = clamp(alpha * strength * exposure, 0.0, 0.995);
    float dry_coverage = alpha;
    float bead = smoothstep(0.018, 0.69, film.r);
    float sheen = smoothstep(0.001, 0.22, film.r);
    float silt = smoothstep(0.004, 0.27, film.g);

    // View-space surface gradient works with mirrored or missing source UVs.
    float height = (0.00019 * powder + 0.00135 * mud + 0.00365 * lump)
                 * (0.89 + 0.22 * grain) * exposure;
    height += 0.00255 * bead + 0.00022 * sheen;
    vec3 dx = dFdx(view_pos);
    vec3 dy = dFdy(view_pos);
    vec3 n = normalize(surface_normal);
    vec3 r1 = cross(dy, n);
    vec3 r2 = cross(n, dx);
    float det = dot(dx, r1);
    vec3 slope = (r1 * dFdx(height) + r2 * dFdy(height)) * sign(det) / max(abs(det), 1e-8);
    surface_normal = normalize(n - slope / (1.0 + 0.55 * length(slope)));
    float rim = pow(1.0 - clamp(dot(surface_normal, eye_dir), 0.0, 1.0), 3.0);
    float liquid_alpha = (0.060 * sheen + (0.14 + 0.32 * rim) * bead + 0.39 * silt);
    alpha += (1.0 - alpha) * liquid_alpha;
    if (alpha < 0.003) return;
    vec3 dust = vec3(0.265, 0.157, 0.075);
    vec3 clay = mix(vec3(0.166, 0.080, 0.032), vec3(0.036, 0.013, 0.005), sqrt(wet));
    float earth = clamp((mud + 0.30 * lump) / max(0.02, mud + 0.30 * lump + 0.58 * powder), 0.0, 1.0);
    dirt_color = mix(dust, clay, earth) * (0.77 + 0.42 * grain + 0.07 * lump);
    dirt_rough = clamp(mix(0.96, 0.82, earth) - wet * 0.565 + (grain - 0.5) * 0.16, 0.23, 0.99);
    dirt_specular = 0.19 + 0.21 * wet;
    if (show_film && film.r > 0.0) {
        // Clear film transmits the underlying paint/glass. Only suspended
        // minerals contribute brown pigment before they settle.
        vec3 deposit_tint = mix(vec3(0.025, 0.035, 0.045), vec3(0.121, 0.059, 0.022), silt);
        dirt_color = mix(deposit_tint, dirt_color * (1.0 - 0.32 * sheen), dry_coverage / alpha);
        dirt_rough = mix(dirt_rough, 0.095 + 0.13 * silt, 0.64 * sheen + 0.36 * bead);
        dirt_specular = mix(dirt_specular, 0.59, sheen);
        dirt_emission = vec3(0.32, 0.39, 0.45) * rim * bead * (1.0 - 0.72 * silt);
    }
    base_color = mix(base_color,dirt_color,alpha);
    base_roughness = mix(base_roughness,dirt_rough,alpha);
    base_specular = mix(base_specular,dirt_specular,alpha);
    base_emission = mix(base_emission,dirt_emission,alpha);
    coverage = alpha;
}
