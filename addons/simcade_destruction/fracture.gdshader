shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_disabled, specular_schlick_ggx;
#include "res://addons/simcade_dirt/contamination/deposit_layer.gdshaderinc"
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

uniform vec4 glass_color : source_color;
uniform sampler2D cracks : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec3 axis_u;
uniform vec3 axis_v;
uniform vec3 center;
uniform vec2 extent;
uniform int glass_type; // 0 laminate, 1 toughened, 2 lens
uniform float damage = 0.0;
uniform float variation;
uniform vec2 origin;
varying vec2 at;

void vertex(){
	soil_pos = (to_shell * vec4(VERTEX, 1.0)).xyz;
	soil_n = normalize(mat3(to_shell) * NORMAL);

	pos=VERTEX;
	glass_car=(world_to_car*MODEL_MATRIX*vec4(VERTEX,1.)).xyz;

	vec3 q = VERTEX-center;
	at = vec2(dot(q,axis_u),dot(q,axis_v));
}

vec2 hash_cell(vec2 id){
	vec3 p = fract(vec3(id.xyx+variation)*vec3(0.1031,0.1030,0.0973));
	p += dot(p,p.yzx+33.33);
	return fract((p.xx+p.yz)*p.zy);
}

// Two nearest irregular cells give the tiny boundaries of safety glass.
// Coordinates are physical meters on the individual pane, independent of UVs.
vec2 cells(vec2 p){
	float best = 5.0;
	float next = 5.0;
	float id = 0.0;
	vec2 tile = floor(p);
	for(int y=-1;y<2;y++){
		for(int x=-1;x<2;x++){
			vec2 off = vec2(float(x),float(y));
			vec2 seed = hash_cell(tile+off);
			vec2 d = off + 0.13+seed*0.74-fract(p);
			float r = dot(d,d);
			if (r<best) {
				next = best;
				best = r;
				id = seed.x;
			} else {
				next = min(next,r);
			}
		}
	}
	return vec2(sqrt(next)-sqrt(best),id);
}

void fragment(){
	{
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

	vec2 q = at/extent+0.5;
	vec3 base = glass_color.rgb;
	float alpha = glass_color.a;
	float frost = 0.0;
	float lines = 0.0;
	if (damage>0.001) {
		lines = min(1.0,texture(cracks,q).r*1.52);
		float dist = length(at-origin);
		float spread = smoothstep(0.08,0.92,damage);
		if(glass_type==0){
			// The film retains the fragments even after a severe strike.
			frost = (1.0-smoothstep(0.0,0.16*spread+0.025,dist))*0.58*spread;
			if(frost>0.01){
				vec2 shard = cells(at*132.0);
				frost += (1.0-smoothstep(0.01,0.19,shard.x))*0.28*spread;
			}
		} else if(damage>0.20){
			bool optic = glass_type==2;
			vec2 shard = cells(at*(optic ? 46.0 : 76.0));
			float cloud = smoothstep(0.24,0.55,damage);
			float edge = min(min(q.x,1.0-q.x),min(q.y,1.0-q.y));
			float detached = smoothstep(0.50,0.99,damage);
			float radius = (optic ? 0.59 : 1.14)*detached;
			float hole = radius*(0.61+0.56*shard.y);
			if (dist<hole && (edge>0.026 || shard.y>0.42)) discard;
			if (!optic && damage>=1.0 && edge>0.035) discard;
			float area = optic ? (1.0-smoothstep(0.055,0.36,dist)) : 1.0;
			float border = 1.0-smoothstep(0.01,0.17,shard.x);
			frost = area*cloud*(0.12+0.27*shard.y+border*0.46);
		}
	}
	float white = clamp(lines*0.81+frost*0.76,0.0,1.0);
	ALBEDO = mix(ALBEDO,vec3(.76,.87,.9),white);
	ROUGHNESS = mix(ROUGHNESS,.575,white);
	EMISSION += vec3(.30,.40,.43)*white;
	ALPHA = mix(ALPHA,1.,white);

	float coverage;
	mix_deposits(soil_pos,soil_n,VERTEX,VIEW,NORMAL,ALBEDO,ROUGHNESS,SPECULAR,EMISSION,coverage);
	METALLIC *= 1.-coverage;
	ALPHA = mix(ALPHA,1.,coverage);
	PREMUL_ALPHA_FACTOR = ALPHA;
}
