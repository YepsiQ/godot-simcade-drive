shader_type particles;
render_mode disable_velocity, disable_force;

// 0 suspended dust, 1 clods, 2 grit/drops, 3 short torn splash sheets.
uniform int layer;
uniform int soil;
uniform bool organic = false;
uniform vec4 drive;  // rate, launch strength, signed drift, wheelspin
uniform vec4 wheel;  // rotation direction, side of car, instantaneous pulse, pace
uniform vec3 sweep;

float rand01(inout uint state) {
    state = state * 1664525u + 1013904223u;
    uint bits = (state ^ (state >> 16u)) * 2246822519u;
    return float(bits & 16777215u) / 16777216.0;
}

mat3 tumble(vec3 axis, float angle) {
    float c = cos(angle);
    float s = sin(angle);
    float d = 1.0 - c;
    vec3 a = axis;
    return mat3(vec3(c + a.x*a.x*d, a.y*a.x*d + a.z*s, a.z*a.x*d - a.y*s),
                vec3(a.x*a.y*d - a.z*s, c + a.y*a.y*d, a.z*a.y*d + a.x*s),
                vec3(a.x*a.z*d + a.y*s, a.y*a.z*d - a.x*s, c + a.z*a.z*d));
}

void start() {
    uint seed = RANDOM_SEED ^ ((NUMBER + 79u) * 747796405u);
    if (rand01(seed) >= drive.x) {
        ACTIVE = false;
    } else {
        float u = rand01(seed);
        float v = rand01(seed);
        float w = rand01(seed);
        float id = rand01(seed);
        float wet = soil >= 2 ? 1.0 : (soil == 1 ? 0.48 : 0.0);
        float power = drive.y * wheel.z;
        vec3 back = EMISSION_TRANSFORM[2].xyz * wheel.x;
        vec3 side = EMISSION_TRANSFORM[0].xyz;
        vec3 up = EMISSION_TRANSFORM[1].xyz;
        vec3 origin = EMISSION_TRANSFORM[3].xyz - sweep * rand01(seed);
        float fan = (u * 2.0 - 1.0) + wheel.y * (0.48 + 0.48 * w);
        origin += back * (0.13 + 0.15 * w) + side * (0.105 * fan) + up * (0.078 + 0.10 * u);

        // Independent elevation and azimuth, with a broad lateral jet on slip.
        float rear = (0.45 + 0.82 * rand01(seed)) * (1.15 + power * (4.8 + 2.3 * wet) + 2.0 * drive.w);
        float lateral = fan * (0.43 + power * (1.76 + wet)) + drive.z * (2.1 + 4.4 * v);
        float lift = (0.38 + 0.77 * v) * (0.85 + power * (3.3 + 2.1 * wet) + 1.7 * drive.w);
        float scale = 1.0;
        float life = mix(0.68, 1.0, rand01(seed)) * LIFETIME;
        vec3 pigment = mix(vec3(0.178, 0.094, 0.039), vec3(0.079, 0.034, 0.014), min(wet * 2.0, 1.0));
        pigment = mix(pigment, vec3(0.038, 0.016, 0.007), wet * wet);
        pigment *= 0.61 + 0.86 * rand01(seed);
        TRANSFORM = mat4(1.0);
        TRANSFORM[3].xyz = origin;
        if (layer == 0) {
            // Entrained air slows down quickly. Larger plumes roll outwards.
            rear *= 0.37;
            lift *= 0.72;
            lateral *= 1.18;
            scale = (1.05 + 1.85 * w) * (0.7 + 0.46 * power) * (1.0 - 0.64 * wet);
            life *= 1.0 - 0.96 * wet;
            pigment = mix(vec3(0.235, 0.125, 0.054), vec3(0.50, 0.317, 0.157), u) * (1.0 - wet);
        } else if (layer == 1) {
            // Chunky fragments tumble; each wet clod has a different crushed profile.
            scale = (0.014 + pow(w, 2.6) * (0.041 + wet * 0.073)) * (0.80 + 0.36 * power);
            vec3 axis = normalize(vec3(id - 0.5, v - 0.5, 0.29));
            mat3 orientation = tumble(axis, u * 6.283185);
            TRANSFORM[0].xyz = orientation[0] * scale * (0.52 + 0.52 * v);
            TRANSFORM[1].xyz = orientation[1] * scale * (0.62 + 0.97 * id);
            TRANSFORM[2].xyz = orientation[2] * scale * (0.56 + 0.62 * u);
            lift *= 1.05 - w * 0.22;
            if (soil == 0 && id > 0.74) {
                pigment = mix(pigment, vec3(0.214, 0.173, 0.126), 0.73);
            }
        } else if (layer == 2) {
            scale = (0.005 + 0.019 * w * w) * (0.90 + 0.32 * wet);
            rear *= 1.22;
            lateral *= 1.28;
            lift *= 0.84 + 0.45 * rand01(seed);
        } else {
            scale = (0.13 + 0.25 * w) * (0.62 + 0.52 * power);
            lift *= 0.87;
            rear *= 0.91;
        }
        if (soil >= 3) {
            bool road = soil == 5;
            pigment = soil == 4 ? vec3(0.188, 0.096, 0.039) : vec3(0.52, 0.63, 0.71);
            pigment *= 0.74 + 0.46 * u;
            if (layer == 0) {
                life = (0.39 + 0.39 * v) * (road ? 1.35 : 1.0);
                scale *= road ? 1.8 : 1.15;
                lift *= 0.70;
            } else {
                scale *= road ? 0.43 : (layer == 2 ? 0.82 : 1.04);
                lift *= road ? 0.58 : 1.06;
                lateral *= road ? 0.74 : 1.15;
            }
        }
        if (organic && soil > 0 && layer > 0) {
            // Deflect a burst together with the wheel pulse while preserving
            // horizontal launch speed, lift, emission probability and lifetime.
            float turn = (wheel.z - 0.97) * (0.56 + 0.29 * drive.w) * wheel.y;
            turn += (id - 0.5) * (0.10 + 0.13 * abs(drive.z));
            float ca = cos(turn);
            float sa = sin(turn);
            vec2 arc = vec2(ca * rear - sa * lateral, sa * rear + ca * lateral);
            rear = arc.x;
            lateral = arc.y;
        }
        VELOCITY = back * rear + side * lateral + up * lift;
        COLOR = vec4(pigment, wet);
        // Normalized age, inverse lifetime, per-particle seed and initial size.
        CUSTOM = vec4(0.0, 1.0 / life, id, scale);
    }
}

void process() {
    CUSTOM.x += DELTA * CUSTOM.y;
    float age = CUSTOM.x;
    float id = CUSTOM.z;
    vec3 pos = TRANSFORM[3].xyz;
    if (layer == 0) {
        vec3 curl = vec3(sin(pos.z * 1.3 + id * 6.28 + 2.5 * age),
                         0.27 * sin(age * 5.0 + pos.x), cos(pos.x * 1.1 - age * 3.0));
        vec3 breeze = vec3(0.56, 0.24 + 0.31 * id, -0.21) + curl * 0.67;
        VELOCITY = mix(VELOCITY, breeze, 1.0 - exp(-DELTA * (1.35 + 0.82 * id)));
    } else {
        float drag = layer == 1 ? 0.22 : (layer == 2 ? 0.88 : 1.22);
        VELOCITY *= exp(-drag * (0.7 + 0.6 * id) * DELTA);
        VELOCITY.y -= (9.8 + 1.25 * id) * DELTA;
        if (layer == 1) {
            mat3 rot = tumble(normalize(vec3(id - 0.5, 0.33, sin(18.0 * id))), DELTA * (8.0 + 20.0 * id));
            TRANSFORM[0].xyz = rot * TRANSFORM[0].xyz;
            TRANSFORM[1].xyz = rot * TRANSFORM[1].xyz;
            TRANSFORM[2].xyz = rot * TRANSFORM[2].xyz;
        } else {
            // Tapered drops and the short sheets align with the ballistic arc.
            vec3 y = normalize(VELOCITY + vec3(0.0, 0.0001, 0.0));
            vec3 ref_axis = abs(y.y) < 0.96 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
            vec3 x = normalize(cross(y, ref_axis));
            float width = layer == 2 ? CUSTOM.w : 1.0;
            float stretch = layer == 2 ? 1.1 + min(3.2, length(VELOCITY) * 0.22) : 1.0;
            TRANSFORM[0].xyz = x * width;
            TRANSFORM[1].xyz = y * (stretch * width);
            TRANSFORM[2].xyz = cross(x, y) * width;
        }
    }
    pos += VELOCITY * DELTA;
    TRANSFORM[3].xyz = pos;
    if (age >= 1.0 || (layer != 0 && pos.y < -0.025 && VELOCITY.y < 0.0)) {
        ACTIVE = false;
    }
}
