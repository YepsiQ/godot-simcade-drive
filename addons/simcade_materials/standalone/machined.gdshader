shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform float alloy;
uniform bool rotor;
varying vec3 p;
varying vec3 n;
void vertex(){
	p=VERTEX;
	n=NORMAL;
}
void fragment(){
	float r=length(p.yz);
	float band=1.-smoothstep(.00018,.0019,fwidth(r));
	float face=smoothstep(.52,.99,abs(n.x));
	float lathe=band*(0.55*sin(r*6800.)+0.28*sin(r*4070.)+0.17*cos(r*1630.));
	if(rotor){
		float angle=atan(p.z,p.y);
		float sweep=smoothstep(.087,.096,r);
		float holes=0.;
		for (int j=0;j<3;j++){
			float row=float(j);
			float a=fract(angle*3.81972+row*0.18)-0.5;
			float h=length(vec2(a*r*.261799,r-.109-.017*row));
			holes+=1.-smoothstep(.0018,.0036,h);
		}
		float ac=clamp(1.-holes*.92*face,.04,1.);
		ALBEDO=vec3(.32,.297,.272)*ac*(.8+.17*lathe)*sweep;
		METALLIC=.85;
		ROUGHNESS=.39-.1*lathe+(1.-ac)*.19;
		AO=.64*ac;
		AO_LIGHT_AFFECT=.62;
	} else {
		float barrel=smoothstep(.201,.212,r)*(1.-smoothstep(.071,.108,abs(p.x)));
		float lip=smoothstep(.227,.229,r);
		float diamond_cut=max(lip,face*smoothstep(.048,.078,abs(p.x)));
		float groove=1.-smoothstep(.00035,.0014,abs(r-.233));
		vec3 aluminum=mix(vec3(.094,.105,.124),vec3(.405,.412,.423),diamond_cut);
		ALBEDO=aluminum*(1.-0.69*barrel)*(1.-0.60*groove)*(1.+0.048*lathe);
		ROUGHNESS=mix(.35,.225,diamond_cut)-lip*.062+barrel*.16+lathe*.024;
		METALLIC=alloy;
		CLEARCOAT=.36;
		CLEARCOAT_ROUGHNESS=.127;
		AO=1.-.54*barrel;
	}
}
