shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back;

uniform int family = 1;
uniform vec3 primary : source_color;
uniform vec3 secondary : source_color;
uniform float base_rough;
uniform float coat;
uniform float coat_rough;
uniform float metal;
uniform float flakes;
uniform float grain_mm;
uniform float sparkle;
uniform float flop;
uniform float pearl;
uniform float micro;
uniform float peel;
uniform float sharpness;
uniform float fresnel;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
// All parts share the car frame even though their local pivots differ.
uniform mat4 world_to_car;
varying vec3 body_pos;
varying vec3 axis_weight;

void vertex() {
	mat4 to_car = world_to_car * MODEL_MATRIX;
	body_pos = (to_car * vec4(VERTEX,1.0)).xyz;
	vec3 w = abs(mat3(to_car) * NORMAL);
	axis_weight = w*w*w*w;
}

vec4 tile(vec3 p, vec3 w) {
	return texture(grain,p.zy)*w.x + texture(grain,p.xz)*w.y + texture(grain,p.xy)*w.z;
}

void fragment() {
	vec3 w = axis_weight / max(dot(axis_weight,vec3(1.0)),0.0001);
	vec3 n = normalize(NORMAL);
	float nv = clamp(dot(n,VIEW),0.0,1.0);
	float side = 1.0-nv;
	float footprint = max(length(dFdx(body_pos)),length(dFdy(body_pos)));
	vec4 relief = tile(body_pos * 2.45, w);
	// Godot 4.7.2 saves the fragment NORMAL as geo_normal before
	// resolving NORMAL_MAP. Keep the high-frequency flakes out of the coat.
	vec3 wave = mat3(VIEW_MATRIX) * transpose(mat3(world_to_car)) * (relief.rgb-0.5);
	float close_up = 1.0-smoothstep(0.002,0.009,footprint);
	NORMAL = normalize(n + wave * (0.047 * peel * close_up));
	float rough = base_rough + (relief.a-0.5)*micro*0.14*close_up;
	vec3 pigment = primary;
	float m = 0.0;
	vec2 tilt = vec2(0.0);
	if (family == 1) {
		// Flake scale is in mm, not UV units. Mips, then integrate to a
		// broad metallic lobe as individual grains fall below a pixel.
		float step_m = max(0.00025,grain_mm * 0.001);
		vec4 fleck = tile(body_pos / (128.0*step_m),w);
		float visible = 1.0-smoothstep(0.38,1.7,footprint/step_m);
		float mask = smoothstep(0.96-flakes*0.68,1.04-flakes*0.68,fleck.b) * visible * min(1.0,flakes*6.0);
		float glint = mask*pow(max(0.0,1.0-abs(fleck.r-nv)*1.9),4.0)*sparkle;
		pigment *= mix(1.0,0.38 + 0.91*nv*nv,flop);
		pigment = mix(pigment,vec3(0.77),0.2*glint);
		tilt = (fleck.rg-0.5) * 0.19 * mask;
		m = clamp(metal+glint*0.16,0.0,0.89);
		rough += 0.038*flakes*(1.0-visible) - 0.11*glint;
	} else if (family == 2) {
		float travel = smoothstep(0.06,0.96,side);
		float shift = pearl * (0.13 + 0.72*flop*travel);
		pigment = mix(primary,secondary,shift) * (0.89+0.13*nv);
		m = metal*0.48;
	}
	ALBEDO = clamp(pigment,vec3(0.0),vec3(1.0));
	METALLIC = m;
	SPECULAR = 0.5*fresnel;
	NORMAL_MAP = vec3(0.5+tilt*0.5,1.0);
	ROUGHNESS = clamp(rough/sharpness,0.075,0.86);
	CLEARCOAT = clamp(coat*(1.0+(fresnel-1.0)*side*side),0.0,1.0);
	CLEARCOAT_ROUGHNESS = clamp((coat_rough+micro*0.035*(relief.a-0.5)*close_up)/(sharpness*sharpness),0.002,1.0);
}
