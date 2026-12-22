shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_back, specular_schlick_ggx;

#include "res://addons/simcade_materials/water.gdshaderinc"
uniform sampler2D scene_opaque : hint_screen_texture, repeat_disable, filter_linear;
uniform mat4 world_to_car;
varying vec3 glass_car;
uniform vec3 tint : source_color;
uniform float transmission;
uniform float thickness;
uniform float rough;
uniform float clarity;
uniform float f0_scale;
uniform bool inside = false;
uniform bool lens = false;
varying vec3 pos;
void vertex(){
	pos=VERTEX;
	glass_car=(world_to_car*MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
void fragment(){
	vec3 dry_n=normalize(NORMAL);
	vec3 n=dry_n;
	mat3 to_eye=mat3(VIEW_MATRIX)*transpose(mat3(world_to_car));
	float pixel=max(length(dFdx(glass_car)),length(dFdy(glass_car)));
	vec4 drop=water_field(glass_car,transpose(to_eye)*n,pixel*(inside?.61:.42));
	// The same outer field is sampled through the pane from inside.
	vec3 slope=to_eye*drop.xyz*(inside?-.72:1.);
	if(drop.w>0.){
		n=water_normal(n,slope,VIEW);
		NORMAL=n;
	}
	float nv=clamp(abs(dot(n,VIEW)),0.0,1.0);
	float f0=mix(.041*f0_scale,.0204*water_shape.w,drop.w);
	float fr=f0+(1.0-f0)*pow(1.0-nv,5.);
	float path=thickness*inversesqrt(1.0-(1.0-nv*nv)/2.31);
	float optical=pow(max(transmission,0.001),path);
	float op=clamp(1.0-optical*(1.0-fr),0.015,0.99);
	// Premultiplied material: transmitted radiance is attenuated independently
	// of the specular lobe; the rear pane renders before the near pane.
	ALBEDO=tint*(lens?0.27:0.19);
	ALPHA=op;
	PREMUL_ALPHA_FACTOR=op;
	METALLIC=0.;
	SPECULAR=(inside?0.17:(lens?0.46:0.47))*f0_scale;
	SPECULAR=mix(SPECULAR,min(.85,(inside?.24:.48)*water_shape.w),drop.w);
	if(drop.w>.001){
		// Replace only a fraction of transmitted radiance with the deflected
		// opaque scene. No constant light or screen-attached rain.
		vec2 edge=min(SCREEN_UV,1.-SCREEN_UV);
		float guard=smoothstep(.0,.025,min(edge.x,edge.y));
		vec2 ray=refract(-VIEW,n,1./1.333).xy-refract(-VIEW,dry_n,1./1.333).xy;
		vec2 offset=clamp(ray*18.,vec2(-6.),vec2(6.))*(inside?.60:1.)/VIEWPORT_SIZE;
		float redirect=drop.w*(1.-op)*guard*(inside?.42:.63);
		EMISSION=textureLod(scene_opaque,SCREEN_UV+offset,0.).rgb*redirect;
		ALPHA=op+redirect;
	}
	float hairline=0.;
	if(lens){
		float band=pos.y+pos.x*0.14;
		hairline=sin(band*6200.)*(1.0-smoothstep(0.00025,0.001,fwidth(band)));
	}
	ROUGHNESS=clamp((rough+hairline*0.009)/clarity,0.022,0.50);
	ROUGHNESS=max(.022,ROUGHNESS*(1.-.19*water_state.x)+drop.w*(inside?.058:.024));
}
