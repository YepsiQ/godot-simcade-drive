shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
uniform bool lit;
varying vec3 axis;
varying vec3 radius;
void vertex(){
	float s=sign(MODEL_MATRIX[3].x);
	vec3 forward=normalize(vec3(0.34*s,0.08,-1.0));
	mat3 mv=mat3(MODELVIEW_MATRIX);
	axis=mv*forward;
	vec3 rel=VERTEX-vec3(-s*0.03473,-0.05059,-0.06455);
	radius=mv*(rel-forward*dot(rel,forward))/0.0355;
}
void fragment(){
	float r=length(radius);
	vec3 ray=refract(-VIEW,normalize(NORMAL),1./1.53);
	vec3 local=radius+0.44*(ray-axis*dot(ray,axis));
	float aperture=length(local);
	float bull=1.-smoothstep(0.43,0.67,aperture);
	float film=pow(1.-clamp(dot(VIEW,NORMAL),0.,1.),2.);
	float ring=1.-smoothstep(0.015,0.078,abs(r-0.88));
	vec3 iris=mix(vec3(0.003,0.009,0.017),vec3(0.034,0.076,0.155),film);
	ALBEDO=iris+vec3(0.025,0.065,0.095)*ring+vec3(0.022,0.016,0.038)*bull;
	ROUGHNESS=0.052+0.06*ring;
	SPECULAR=0.53;
	CLEARCOAT=0.48;
	CLEARCOAT_ROUGHNESS=0.032;
	EMISSION=lit?vec3(0.88,0.94,1.0)*(16.0*bull+0.68*ring):vec3(0.);
}
