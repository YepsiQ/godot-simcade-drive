shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://addons/simcade_destruction/panel_shape.gdshaderinc"
void vertex() {
#include "res://addons/simcade_destruction/panel_vertex.gdshaderinc"
}
void fragment() {
	if (response == 2 && stress > 0.47) {
		// Local edge chipping, fixed in bind space even after separation.
		float split = 0.64 + 0.075*sin(73.0*rest.x+18.0*rest.z) + 0.04*sin(123.0*rest.z);
		if (stress>split) { discard; }
	}
	vec4 base = texture(albedo_map,UV)*tint;
	ALBEDO = base.rgb;
	ROUGHNESS = clamp(rough + stress*0.14,0.08,1.0);
	METALLIC = metal;
	CLEARCOAT = clear_coat;
	CLEARCOAT_ROUGHNESS = 0.16;
	EMISSION = base.rgb*glow;
	NORMAL_MAP = texture(normal_map,UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	SPECULAR = .5;
#include "res://addons/simcade_destruction/panel_wear.gdshaderinc"
	// LENS_ALPHA
}
