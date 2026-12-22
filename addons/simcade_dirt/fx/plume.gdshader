shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform, shadows_disabled;

uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform bool sheet = false;
uniform bool organic = false;
uniform sampler2D splash_atlas : filter_linear, repeat_disable;
varying vec2 life_seed;
varying vec4 pigment;

void vertex() {
    float age = INSTANCE_CUSTOM.x;
    float id = INSTANCE_CUSTOM.z;
    life_seed = vec2(age, id);
    pigment = COLOR;
    vec3 center = MODELVIEW_MATRIX[3].xyz;
    float extent = INSTANCE_CUSTOM.w * length(MODEL_MATRIX[0].xyz);
    vec2 point = VERTEX.xy;
    if (sheet) {
        vec2 flow = MODELVIEW_MATRIX[1].xy;
        float projected = length(flow);
        vec2 along = flow / max(0.001, projected);
        if (organic) {
            // Keep each silhouette locked to its own trajectory throughout flight.
            float bank = (fract(id * 37.73) - 0.5) * (0.48 + 0.22 * age);
            along = along * cos(bank) + vec2(-along.y, along.x) * sin(bank);
            point *= vec2(0.76 + 0.48 * fract(id * 83.4), 0.83 + 0.34 * fract(id * 11.2));
            if (textureSize(splash_atlas, 0).y > 512) {
                float burst = smoothstep(0.78, 0.98, fract(id * 47.31));
                point *= vec2(1.0 + 0.74 * burst, 1.0 + 0.43 * burst);
            }
        }
        vec2 across = vec2(along.y, -along.x);
        point = across * point.x * (0.45 + age * 1.80) +
                along * point.y * (0.6 + 2.1 * projected) * (0.64 + age);
    } else {
        float roll = id * 6.283 + (id - 0.5) * 1.7 * age;
        vec2 axis = vec2(cos(roll), sin(roll));
        point = axis * point.x + vec2(-axis.y, axis.x) * point.y;
        point *= vec2(1.26, 1.0) * (0.22 + 1.09 * sqrt(max(0.0, age)));
    }
    VERTEX = center + vec3(point * extent, 0.0);
}

void fragment() {
    float age = life_seed.x;
    float id = life_seed.y;
    vec2 p = UV * 2.0 - 1.0;
    vec2 uv = UV * vec2(0.72, 0.61) + vec2(2.94 * id, 3.78 * id);
    float billow = texture(grain, uv * 0.84 + vec2(0.075, 0.22) * age).r;
    float breakup = texture(grain, uv * 2.34 - vec2(0.21, 0.36) * age).r;
    float density = billow * 0.70 + breakup * 0.30;
    float alpha;
    vec3 color;
    if (sheet) {
        // Short, ragged fans tear into individual wet fragments.
        float taper = 0.44 + 0.44 * UV.y;
        float edge = length(vec2(p.x / taper, p.y));
        float mask = 1.0 - smoothstep(0.46, 1.0, edge + 0.54 * (0.55 - density));
        float torn = smoothstep(0.27 + age * 0.35, 0.51 + age * 0.35, density);
        if (organic) {
            float rows = float(textureSize(splash_atlas, 0).y) / 128.0;
            float tile = floor(fract(id * 19.17) * 4.0 * rows);
            if (rows > 4.0 && fract(id * 47.31) > 0.78) {
                tile = 16.0 + floor(fract(id * 53.29) * 12.0);
            } else if (rows <= 4.0 && id < 0.24) {
                tile = floor(fract(id * 53.29) * 4.0) + (pigment.a > 0.8 ? 0.0 : 4.0);
            }
            vec2 cell = vec2(mod(tile, 4.0), floor(tile / 4.0));
            float flip = fract(id * 61.7) < 0.5 ? -1.0 : 1.0;
            vec2 uv_mask = vec2(-p.y, flip * p.x) * 0.50 + 0.5;
            uv_mask.y += (breakup - 0.5) * (0.072 + 0.16 * age);
            vec2 atlas_uv = (cell + clamp(uv_mask, vec2(0.01), vec2(0.99))) / vec2(4.0, rows);
            float splash = textureLod(splash_atlas, atlas_uv, 0.0).r;
            float beads = splash * (1.0 - smoothstep(0.30, 0.92, age + 0.30 * (1.0 - breakup)));
            mask = 1.0 - (1.0 - 0.83 * mask * torn) * (1.0 - beads);
            torn = 1.0;
        }
        alpha = mask * torn * (1.0 - smoothstep(0.10, 0.94, age)) * 0.90;
        float glint = smoothstep(0.62, 0.84, breakup) * pigment.a;
        color = pigment.rgb * (0.66 + 0.87 * billow) + vec3(0.21, 0.17, 0.11) * glint;
        if (pigment.b > pigment.r) {
            alpha *= 0.29 + 0.18 * breakup;
            color = pigment.rgb * (0.65 + 0.56 * billow) + vec3(0.24) * glint;
        }
    } else {
        float r = length(p);
        float body = 1.0 - smoothstep(0.10, 1.03, r + 0.58 * (0.5 - density));
        float fade = smoothstep(0.0, 0.105, age) * (1.0 - smoothstep(0.24, 1.0, age));
        float thickness = body * smoothstep(0.14, 0.75, density);
        alpha = thickness * fade * (0.32 + 0.19 * id) * (1.0 - 0.56 * pigment.a);
        float rim = smoothstep(0.35, 0.85, r) * billow;
        color = pigment.rgb * (0.69 + 0.50 * density + 0.48 * rim);
    }
    // Reverse-Z Forward+ depth. Soften the intersection with the car and soil.
    float device_z = textureLod(scene_depth, SCREEN_UV, 0.0).r;
    vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, device_z, 1.0);
    float gap = -view.z / max(view.w, 0.00001) + VERTEX.z;
    ALBEDO = color;
    ALPHA = alpha * smoothstep(0.0, sheet ? 0.065 : 0.42, gap) * smoothstep(0.30, 1.55, -VERTEX.z);
}
