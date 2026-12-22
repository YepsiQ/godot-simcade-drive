shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

varying vec4 plume;
varying vec2 phase;

float hash(vec2 p){
	vec3 h=fract(vec3(p.xyx)*vec3(0.1031,0.1030,0.0973));
	h+=dot(h,h.yzx+31.32);
	return fract((h.x+h.y)*h.z);
}
float eddy(vec2 p) {
	vec2 i=floor(p);
	vec2 u=fract(p);
	u=u*u*(3.0-2.0*u);
	return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),
		mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),u.x),u.y);
}
void vertex(){
	vec3 center=MODELVIEW_MATRIX[3].xyz;
	vec2 size=vec2(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz));
	POSITION=PROJECTION_MATRIX*vec4(center+vec3(VERTEX.xy*size,0.0),1.0);
	plume=COLOR;
	phase=INSTANCE_CUSTOM.xy;
}
void fragment(){
	vec2 p=UV*2.0-1.0;
	vec2 q=p*2.15+vec2(phase.x*53.0,phase.y*1.7);
	float fine=eddy(2.13*q+p+phase.y);
	float cloud=0.70*eddy(q+fine*0.45)+0.30*fine;
	float d=length(p)+(0.48-cloud)*0.49;
	float edge=1.0-smoothstep(0.09,0.99,d);
	ALBEDO=plume.rgb*(0.68+0.57*cloud);
	ALPHA=edge*plume.a*(0.30+0.61*cloud);
}
