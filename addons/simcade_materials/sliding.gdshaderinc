// The original 00A candidate can slide at rest. Its three neighbours
// have independent wind-only release histories.
// The source and travelling cap share the exact 00 seed, radius and age.
// Each slot uses its own continuous history, independent of the global phase.
uniform sampler2D slide_table : filter_nearest, repeat_disable;
uniform bool use_release = true;
uniform float air_pressure;

vec2 release_site(vec2 group){
	vec2 release_corner=step(vec2(.5),seed3(group+7.12).xy);
	vec2 a=group*2.+release_corner;
	vec2 b=group*2.+1.-release_corner;
	// Compare diagonal candidates so that larger beads release first.
	return seed3(a.yx+47.31).y>seed3(b.yx+47.31).y?a:b;
}

vec2 carried(vec2 integrals,vec2 gravity,vec2 wind,float turn, bool side){
	vec2 v=gravity*integrals.x+wind*integrals.y;
	v+=vec2(-v.y,v.x)*turn;
	// Lengthen only the downstream part. Use accumulated displacement,
	// never current speed, so braking cannot pull a bead back upstream.
	float len=length(v);
	float extra=max(0.,len-.021);
	vec2 old=v*(1.-extra/(len+.00001)*extra/(extra+.015));
	vec2 uv=side?v.yx:v;
	float aft=max(0.,uv.y-.082);
	uv.y-=aft*aft/(aft+.026);
	float reverse=max(0.,-uv.y-.023);
	uv.y+=reverse*reverse/(reverse+.012);
	float crosswind=max(0.,abs(uv.x)-.024);
	uv.x-=sign(uv.x)*crosswind*crosswind/(crosswind+.009);
	return mix(old,side?uv.yx:uv,smoothstep(.0,.048,integrals.y));
}

vec4 slide_site(vec2 cell,vec2 grid,vec2 gravity,vec2 wind,int zone,
		float amount,float size,float aa){
	vec3 b=seed3(cell.yx+47.31);
	float pick=smoothstep(b.z,b.z+.11,amount);
	if(pick<.001) return vec4(0.);
	vec3 a=seed3(cell);
	float phase=fract(b.x+water_state.z*(.045+.165*a.y));
	float age=smoothstep(.0,.23,phase)*(1.-smoothstep(.86,1.,phase));
	float gain=size*(1.+water_mix.w*.15*water_state.y);
	float radius=.0268*(.076+.147*b.y*b.y)*(.66+.34*age)*gain;
	vec2 q=(grid-cell-.5-(a.xy-.5)*(.96-2.*radius/.0268))*.0268;
	bool side=zone==2 || zone==6;
	vec2 dist=side?q.yx:q;
	if(abs(dist.x)>.054 || dist.y<-.054 || dist.y>.134) return vec4(0.);
	bool extra=any(notEqual(cell,release_site(floor(cell*.5))));
	int bank=zone+(extra?8:0);
	int index=int(floor(b.y*8.))*24+int(a.z*24.);
	vec4 head=texelFetch(slide_table,ivec2(index,bank*2),0);
	vec4 wake=texelFetch(slide_table,ivec2(index,bank*2+1),0);
	vec2 pos=carried(head.xy,gravity,wind,wake.z,side);
	vec2 lag=carried(wake.xy,gravity,wind,wake.z,side);
	if(head.z<=.0001) return vec4(0.);
	vec2 velocity=pos-lag;
	float pressure=air_pressure*length(wind);
	float stretch=smoothstep(.025,1.05,pressure)*.38+smoothstep(.8,9.,pressure)*.62;
	float speed=length(velocity);
	float slip=smoothstep(.0001,.007,speed);
	float tensile=stretch*slip;
	// Even a pinned cap yields slightly under sub-threshold pressure.
	// Apply after measuring slip so this cannot inject velocity.
	float shear=pressure/(.38+pressure);
	vec2 lean=wind/max(.45,length(wind))*(.0036*shear*b.y*b.y*size);
	pos+=lean*(1.-slip);
	float opacity=pick*smoothstep(0.,.21,age)*head.z;
	// A nearby small contact joins the main cap before it overcomes grip.
	float r=radius*head.w*mix(.27,1.,sqrt(head.z));
	vec2 offset=q-pos;
	vec2 lateral=vec2(cos(a.x*TAU),sin(a.x*TAU));
	float join=clamp(wake.w,0.,1.);
	vec3 satellite=cap(offset-lateral*r*(1.62-.97*join),r*.42,aa,1.)*
		smoothstep(.0,.34,join)*(1.-smoothstep(.44,.9,join));
	vec3 bead=cap(offset,r,aa,.85+.30*a.z);
	float cleared=0.;
	if(speed>.00001){
		vec2 dir=velocity/speed;
		vec2 across=vec2(dir.y,-dir.x);
		float x=dot(offset,across);
		float back=-dot(offset,dir);
		// Stretch along the actual velocity and recover the round cap as
		// the contact pins again. Keep most volume at the leading edge.
		vec3 oval=cap(vec2(x,-back),r*(1.-.11*slip-.16*tensile),aa,1.-.31*slip-.34*tensile);
		bead=mix(bead,vec3(across*oval.x+dir*oval.y,oval.z),slip);
		float length_m=min(speed*1.48,.021+.016*tensile)*water_mix.z;
		float decay=1.-smoothstep(.0,max(length_m,.00001),back);
		float thickness=r*(.07+.26*decay)*head.z;
		float side=x+back*wake.z*.38;
		float trail=decay*smoothstep(.28*r,r,back)*slip;
		float cover=(1.-smoothstep(thickness-aa,thickness+aa,abs(side)))*min(1.,thickness/aa);
		float line=trail*cover*(1.-bead.z);
		bead+=vec3(across*side/max(aa,thickness)*.54,.65)*line;
		cleared=trail*(1.-smoothstep(.78*r,1.75*r,abs(side)));
	}
	bead+=satellite*(1.-bead.z);
	return vec4(bead,cleared)*opacity;
}

vec3 natural_sheet(vec2 uv,vec2 gravity,vec2 wind,int zone,float aa,float amount,float size,float pin){
	float scour=smoothstep(.55,10.5,air_pressure*length(wind));
	float mass=amount*pin;
	vec3 small_drop=vec3(0.);
	if(aa<.0022*size) small_drop=pinned(uv,.0053,mass*(1.+.29*scour)*water_mix.x*1.9,aa,3.07,size);
	vec3 medium=pinned(uv,.0127,mass,aa,28.37,size);
	vec3 base=small_drop*(1.-medium.z)+medium;
	vec2 grid=uv/.0268+vec2(52.93,52.93*.655);
	vec2 origin=floor(grid);
	float quantity=mass*(1.-water_mix.x)*1.84;
	bool side=zone==2 || zone==6;
	vec4 moving=vec4(0.);
	// Scan upstream along the local chart (+Z on top/side, inclined on glass).
	// 5 pitches of reach include 108 mm travel plus room for the stretched cap.
	// Transverse and reverse travel stay within two pitches.
	for(int i=0;i<40;i++){
		vec2 delta=vec2(float(i%5)-2.,float(i/5)-5.);
		vec2 source=origin+(side?delta.yx:delta);
		vec4 drop=slide_site(source,grid,gravity,wind,zone,quantity,size,aa);
		moving=mix(moving,drop,smoothstep(.0,.07,drop.z+drop.w)*(1.-moving.z));
	}
	base*=1.-clamp(moving.w*water_mix.w+moving.z,0.,1.);
	return base+moving.xyz;
}
