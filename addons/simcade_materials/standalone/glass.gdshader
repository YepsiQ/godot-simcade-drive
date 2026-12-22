shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

uniform vec3 tint : source_color;
uniform float transmission;
uniform float thickness;
uniform float rough;
uniform float clarity;
uniform float f0_scale;

void fragment() {
	float cos_v = clamp(abs(dot(normalize(NORMAL),VIEW)),0.0,1.0);
	float f = 0.042 + 0.958*pow(1.0-cos_v,5.0);
	float through = pow(max(transmission,0.001),thickness);
	ALBEDO = tint;
	METALLIC = 0.0;
	ROUGHNESS = clamp(rough/clarity,0.018,0.64);
	SPECULAR = 0.53*f0_scale;
	// Transmission through the pane. Specular stays in the renderer.
	ALPHA = clamp(1.0-through*(1.0-f),0.035,1.0);
}
