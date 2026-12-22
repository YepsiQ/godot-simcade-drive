shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D marks : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D vulcanized : hint_normal, filter_linear_mipmap_anisotropic;
uniform float rubber;
varying vec3 p;
varying vec3 n;
void vertex(){
	p=VERTEX;
	n=NORMAL;
}
void fragment(){
	float r=length(p.yz);
	float a=atan(p.z*sign(p.x),p.y);
	vec2 uv=vec2(a*.63+.5,0.5+(.283-r)*35.);
	vec2 span=vec2(.00195,.015625);
	float letter=texture(marks,uv).r;
	vec2 bevel=vec2(texture(marks,uv-vec2(span.x,0)).r-texture(marks,uv+vec2(span.x,0)).r,
		texture(marks,uv-vec2(0,span.y)).r-texture(marks,uv+vec2(0,span.y)).r);
	vec3 radial=normalize(vec3(0,p.yz));
	vec3 along=cross(radial,vec3(sign(p.x),0,0));
	float fade=1.-smoothstep(.0004,.0022,fwidth(r));
	float rib=sin(r*3700.)*fade;
	float rim=(1.-smoothstep(.0005,.00145,abs(r-.261)))+(1.-smoothstep(.0004,.0012,abs(r-.304)));
	float strip=smoothstep(.304,.308,r)*(1.-smoothstep(.32,.323,r));
	float tooth=cos(a*144.+r*52.)*(1.-smoothstep(.002,.01,fwidth(a)));
	NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX*MODEL_MATRIX)*(.24*(along*bevel.x-radial*bevel.y)+.025*radial*rib));
	NORMAL_MAP=texture(vulcanized,UV).rgb;
	NORMAL_MAP_DEPTH=.43;
	float occlusion=mix(.35,1.,smoothstep(.242,.257,r));
	ALBEDO=vec3(.0165,.0175,.019)*occlusion*(1.+.31*letter+.15*rim+.08*rib+.23*tooth*strip);
	ROUGHNESS=clamp(rubber-.08*letter-.11*rim-.04*rib,.28,1.);
	SPECULAR=.28;
}
