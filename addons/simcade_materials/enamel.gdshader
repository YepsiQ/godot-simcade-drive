shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back;

// A smooth dielectric coat above an absorbing colour layer and oriented flakes.
// Only the metallic family uses this pass. Non-metallic recipes remain in paint.
uniform vec3 primary : source_color;
uniform float base_rough;
uniform float coat;
uniform float coat_rough;
#include "res://addons/simcade_destruction/panel_shape.gdshaderinc"
uniform float flakes;
uniform float grain_mm;
uniform float sparkle;
uniform float flop;
uniform float micro;
uniform float peel;
uniform float sharpness;
uniform float fresnel;
uniform float optical_depth;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
#include "res://addons/simcade_materials/water.gdshaderinc"
uniform mat4 world_to_car;
varying vec3 position_car;
varying vec3 axis;
varying vec3 film_normal;
varying vec3 base_f0;
varying float film_alpha;
varying float film_weight;
varying float film_f0;

void vertex(){
#include "res://addons/simcade_destruction/panel_vertex.gdshaderinc"
	mat4 to_car = world_to_car * MODEL_MATRIX;
	position_car = rest;
	axis = abs(mat3(to_car)*NORMAL);
}

vec4 field(vec3 p,vec3 w){
	return texture(grain,p.zy)*w.x+texture(grain,p.xz)*w.y+texture(grain,p.xy)*w.z;
}
float schlick5(float x){
	float x2 = x*x;
	return x*x2*x2;
}

void fragment(){
	vec3 n = normalize(NORMAL);
	vec3 w = axis*axis*axis*axis;
	w /= max(dot(w,vec3(1.)),0.00001);
	float eye = clamp(dot(n,VIEW),0.0,1.0);
	float mm = 1000.0*max(length(dFdx(position_car)),length(dFdy(position_car)));
	// Micro relief is band-limited and object-locked. No UV-dependent tangent flips.
	vec4 orange = field(position_car*0.78,w);
	vec4 fines = field(position_car*2.96,w);
	mat3 to_view = mat3(VIEW_MATRIX)*transpose(mat3(world_to_car));
	float near_mask = 1.0-smoothstep(0.70,3.5,mm);
	vec3 ripple = to_view*(orange.xyz-0.5);
	film_normal = normalize(n+ripple*0.016*peel*near_mask);
	vec4 drop = water_field(position_car,transpose(to_view)*n,mm*.00042);
	float wet = water_state.x;
	if(drop.w>0.0){
		film_normal = water_normal(film_normal,to_view*drop.xyz,VIEW);
		vec3 transmitted = refract(-VIEW,film_normal,1.0/1.333);
		eye = mix(eye,clamp(dot(-transmitted,n),0.,1.),drop.w);
	}
	NORMAL = film_normal;
	float pitch_mm = max(grain_mm*0.67,0.12);
	vec4 flake = field(position_car*(1000.0/(512.0*pitch_mm)),w);
	float resolved = 1.0-smoothstep(0.48,1.75,mm/pitch_mm);
	float pop = smoothstep(1.0-flakes*0.79,1.07-flakes*0.79,flake.a) * resolved;
	vec3 grain_axis = to_view*(flake.rgb-0.5);
	grain_axis -= dot(grain_axis,n)*n;
	vec3 flake_n = normalize(n+grain_axis*0.72);
	float alignment = pow(max(0.0,dot(flake_n,VIEW)),8.0);
	float glint = pop*sparkle*alignment;
	vec3 perturb = 0.19*pop*grain_axis;
	NORMAL_MAP = vec3(0.5+0.5*vec2(dot(perturb,TANGENT),dot(perturb,BINORMAL)),1.0);

	// Beer attenuation evaluated with the refracted path length, normalized
	// per hue. Neutrals keep their value while saturated edges deepen.
	float peak = max(max(primary.r,primary.g),primary.b);
	vec3 hue = primary/max(peak,0.0005);
	float angle = inversesqrt(1.0-(1.0-eye*eye)/2.31);
	vec3 optical_density = -log(max(hue,vec3(0.012)));
	vec3 transmission = exp(-optical_density*optical_depth*(0.22+(angle-1.0)*flop*1.6));
	float face = 0.44+0.70*eye*eye;
	vec3 dye = primary*transmission*mix(1.0,face,flop);
	float fraction = clamp(0.62*metal+0.09*flakes+0.20*glint,0.0,0.76);
	// Integrate unresolved flake scattering into the broad base, never emission.
	vec3 powder = mix(dye,sqrt(dye)*0.86,0.36);
	vec3 pigment = mix(dye,powder,flakes*(0.15+0.18*(1.0-resolved)));
	pigment = mix(pigment,mix(powder,vec3(0.78),0.44),min(0.65,glint));
	ALBEDO = clamp(pigment,vec3(0.),vec3(1.));
	METALLIC = fraction;
	SPECULAR = 0.31;
	base_f0 = mix(vec3(0.015),ALBEDO,fraction);
	float scatter = mix(0.053,0.013,resolved)*flakes;
	ROUGHNESS = clamp((sqrt(base_rough*base_rough+scatter*scatter)+micro*(fines.a-0.5)*0.095*near_mask-0.085*glint)/sharpness,0.14,0.84);
	film_f0 = 0.041*fresnel;
	film_weight = clamp(coat*fresnel,0.0,1.0);
	film_alpha = clamp((0.004+0.10*coat_rough)/(sharpness*sharpness),0.004,0.11);
	// Water replaces the exposed coat interface. Never add a second lobe.
	ROUGHNESS = max(.10,ROUGHNESS*(1.-.19*wet-.18*drop.w));
	film_f0 = mix(film_f0,.0204,drop.w);
	film_alpha = max(.004,film_alpha*(1.-.31*wet)+.019*drop.w);
	film_weight = mix(film_weight,clamp(.64*water_shape.w,0.,1.),drop.w);
	SPECULAR = mix(SPECULAR,.34*water_shape.w,drop.w);
	EMISSION = vec3(0.);
	vec4 base = vec4(ALBEDO,1.);
	CLEARCOAT = film_weight;
	CLEARCOAT_ROUGHNESS = clamp((film_alpha-0.001)/0.099,0.003,1.0);
#include "res://addons/simcade_destruction/panel_wear.gdshaderinc"
	film_weight = CLEARCOAT;
	film_normal = NORMAL;
	base_f0 = mix(vec3(.015),ALBEDO,METALLIC);
}

// Correlated Smith visibility times GGX NDF. Godot still supplies native
// filtered IBL, probe clearcoat and LTC rectangle lights.
float ggx(float nh,float nl,float nv,float alpha){
	float a2 = alpha*alpha;
	float d = (1.0-nh*nh)+nh*nh*a2;
	float vis = nl*sqrt(nv*nv*(1.0-a2)+a2)+nv*sqrt(nl*nl*(1.0-a2)+a2);
	return a2/(2.0*PI*max(d*d,1e-10)*max(vis,0.0001));
}
void light(){
	vec3 h = normalize(LIGHT+VIEW);
	float vh = clamp(dot(VIEW,h),0.,1.);
	float f = schlick5(1.0-vh);
	vec3 fb = mix(base_f0,vec3(1.),f);
	float nv = max(dot(NORMAL,VIEW),0.001);
	float nl = max(dot(NORMAL,LIGHT),0.0);
	float nh = clamp(dot(NORMAL,h),0.,1.);
	float cv = clamp(dot(film_normal,VIEW),0.001,1.);
	float cl = clamp(dot(film_normal,LIGHT),0.,1.);
	float ch = clamp(dot(film_normal,h),0.,1.);
	float fc = film_weight*mix(film_f0,1.0,f);
	float enter = 1.0-film_weight*mix(film_f0,1.0,schlick5(1.0-cl));
	float leave = 1.0-film_weight*mix(film_f0,1.0,schlick5(1.0-cv));
	float loss = enter*leave;
	vec3 incoming = LIGHT_COLOR*ATTENUATION;
	DIFFUSE_LIGHT += incoming*nl*loss*(1.0-METALLIC)*(1.0-fb)/PI;
	vec3 base = fb*ggx(nh,nl,nv,ROUGHNESS*ROUGHNESS)*nl*loss;
	float width = sqrt(film_alpha*film_alpha+0.00030);
	float top = fc*ggx(ch,cl,cv,width)*cl;
	SPECULAR_LIGHT += incoming*(base+vec3(top))*SPECULAR_AMOUNT;
}
