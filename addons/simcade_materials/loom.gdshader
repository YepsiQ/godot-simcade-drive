shader_type spatial;
render_mode specular_schlick_ggx;
#include "res://addons/simcade_materials/water.gdshaderinc"
uniform mat4 world_to_car;
uniform float weave;
varying vec3 p;
varying vec3 n;
void vertex(){
	p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	n=MODEL_NORMAL_MATRIX*NORMAL;
}
void fragment(){
	// 2x2 twill wraps from the crown over the trailing edge of the lip.
	vec2 uv=vec2(p.x,p.z-p.y*0.78);
	vec2 q=mat2(vec2(0.866,0.5),vec2(-0.5,0.866))*uv/0.00245;
	float vis=1.0-smoothstep(0.32,1.35,length(fwidth(q)));
	float warp=step(2.,mod(floor(q.x)-floor(q.y),4.));
	float tow=mix(q.x,q.y,warp);
	float hump=sin(fract(tow)*PI);
	float filament=sin(tow*31.41593)*(1.-smoothstep(.04,.18,fwidth(tow)));
	vec3 dir=mat3(VIEW_MATRIX)*normalize(vec3(1.-warp,-n.z*warp,n.y*warp)+vec3(0.0001));
	float sheen=pow(1.-abs(dot(dir,VIEW)),3.);
	float pattern=vis*weave*((0.47+sheen)*hump-0.53+0.065*filament);
	ALBEDO=vec3(.019,.022,.024)*(1.+pattern);
	METALLIC=.36;
	ROUGHNESS=.37-.16*pattern;
	NORMAL_MAP=vec3(.5+.065*vis*weave*cos(fract(tow)*PI)*vec2(1.-warp,warp),1.);
	CLEARCOAT=.87;
	mat3 to_eye=mat3(VIEW_MATRIX)*transpose(mat3(world_to_car));
	vec4 drop=water_field((world_to_car*vec4(p,1.)).xyz,transpose(to_eye)*normalize(NORMAL),.42*max(length(dFdx(p)),length(dFdy(p))));
	if(drop.w>0.) NORMAL=water_normal(NORMAL,to_eye*drop.xyz,VIEW);
	CLEARCOAT = mix(CLEARCOAT,min(1.,.64*water_shape.w),drop.w);
	ROUGHNESS *= 1.-.19*water_state.x;
	CLEARCOAT_ROUGHNESS=.059-.017*water_state.x;
}
