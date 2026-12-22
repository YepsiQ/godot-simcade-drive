// Car frame: +Y up, +Z aft. The water field contains tangent slope and
// coverage, never RGB lighting. The dry branch keeps the underlying BRDF.
uniform int water_zone = 0; // paint, windshield, side, rear, lamp
uniform vec4 water_state;   // film, retained drops, rain clock, incoming
uniform vec4 water_motion;  // gravity, drag with inertia, speed, flow phase
uniform vec4 water_offsets; // integrated downhill / aft travel of two cohorts
uniform vec4 water_shape;   // density, radius, relief, reflection
uniform vec4 water_mix;     // micro share, pinning, trail length, coalescence
uniform vec2 water_glass;   // density, mobility

vec3 seed3(vec2 p) {
	vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
	q+=dot(q,q.yxz+33.33);
	return fract((q.xxy+q.yzz)*q.zyx);
}

// A flattened spherical cap. The receding contact line is asymmetric.
// Derivatives are in metres per pixel, taken before branching on projection.
vec3 cap(vec2 q,float r,float aa,float aspect){
	vec2 local=q*vec2(1.,aspect);
	float d=length(local);
	float mask=(1.-smoothstep(r-aa,r+aa,d))*smoothstep(.20,1.1,r/aa);
	vec2 t=local/max(r,0.00001);
	return vec3(t*vec2(1.,aspect)*inversesqrt(max(.40,1.-.72*dot(t,t))),1.)*mask;
}

vec3 pinned(vec2 uv,float pitch,float amount,float aa,float seed,float gain) {
	vec2 grid=uv/pitch+vec2(seed,seed*.655);
	vec2 cell=floor(grid);
	vec3 a=seed3(cell);
	vec3 b=seed3(cell.yx+47.31);
	// Randomized lifetimes freeze when rain stops. Each bead builds up
	// at a stable site and drains before a new one can appear there.
	float phase=fract(b.x+water_state.z*(.045+.165*a.y));
	float age=smoothstep(.0,.23,phase)*(1.-smoothstep(.86,1.,phase));
	float pick=smoothstep(b.z,b.z+.11,amount);
	float grow=.66+.34*age;
	float radius=pitch*(.076+.147*b.y*b.y)*grow*gain;
	vec2 delta=(fract(grid)-.5-(a.xy-.5)*(.96-2.*radius/pitch))*pitch;
	return cap(delta,radius,aa,.85+.30*a.z)*pick*smoothstep(0.,.21,age);
}

#include "res://addons/simcade_materials/sliding.gdshaderinc"

// The decaying wake removes some of the pinned population in its path.
// Reservoirs advect continuously through cells, not in frame-sized steps.
vec4 moving_bead(vec2 uv,vec2 shift,vec2 flow,float aa,float seed,float size){
	float pitch=.081;
	vec2 grid=(uv-shift)/pitch+vec2(seed,seed*.23);
	vec3 h=seed3(floor(grid));
	vec2 q=(fract(grid)-.5-(h.xy-.5)*.28)*pitch;
	vec2 axis=flow/max(length(flow),.0001);
	vec2 cross_axis=vec2(axis.y,-axis.x);
	float back=-dot(q,axis);
	float along=clamp(back,0.,.028);
	float bend=sin(along*295.+h.x*6.)*along*.043;
	float x=dot(q,cross_axis)+bend;
	float r=.0039*(.77+.68*h.z)*size;
	vec3 head=cap(vec2(x,-back),r,aa,.75);
	float len=.026*water_mix.z*(.63+.37*h.y);
	float line=(1.-smoothstep(0.,max(.0001,len),back))*smoothstep(0.,r,back);
	float width=r*(.20+.29*line);
	float trail=line*(1.-smoothstep(width-aa,width+aa,abs(x)))*min(1.,width/aa);
	vec2 slope=cross_axis*(head.x+trail*x/max(width,aa)*.75)+axis*head.y;
	return vec4(slope,max(head.z,trail),line*(1.-smoothstep(r,1.7*r,abs(x))));
}

vec3 sheet(vec2 uv,vec2 gravity,vec2 wind,float aa,float amount,float size,float mobility,float pin,int zone){
	if(use_release) return natural_sheet(uv,gravity,wind,zone,aa,amount,size,pin);
	vec2 flow=gravity*water_motion.x+wind*water_motion.y*2.35;
	float moving=smoothstep(.035,.72,length(flow)*mobility)*min(1.,amount*1.6);
	vec4 track=vec4(0.);
	if(moving>.001){
		float blend=sin(PI*water_motion.w);
		vec2 d0=gravity*water_offsets.x+wind*water_offsets.y;
		vec2 d1=gravity*water_offsets.z+wind*water_offsets.w;
		vec4 a=moving_bead(uv,d0*mobility,flow,aa,18.91,size);
		vec4 b=moving_bead(uv,d1*mobility*.78,flow,aa,76.54,size);
		track=mix(b,a,blend*blend)*moving;
	}
	float mass=amount*pin;
	float join=water_mix.w;
	float gather=1.+join*(.15*water_state.y+.22*track.z);
	vec3 s=vec3(0.);
	if(aa<.0022*size) s=pinned(uv,.0053,mass*water_mix.x*1.9,aa,3.07,size);
	vec3 m=pinned(uv,.0127,mass,aa,28.37,size);
	vec3 l=pinned(uv,.0268,mass*(1.-water_mix.x)*1.84,aa,52.93,size*gather);
	// Micro drops join the larger cap and thin out in its slipstream.
	vec3 field=(s*(1.-m.z)+m)*(1.-l.z)+l;
	field*=1.-clamp(track.w*join+track.z,0.,1.);
	return field+track.xyz;
}

vec4 water_field(vec3 p,vec3 n,float aa){
	if(water_state.y<=.001 || water_shape.x<=.0 || aa>.024) return vec4(0.);
	bool glass=water_zone>0 && water_zone<4;
	bool lamp=water_zone==4;
	float density=water_shape.x*water_state.y*(glass?water_glass.x:1.);
	float size=water_shape.y*(lamp?.62:1.);
	float pin=clamp(.82+.22*water_mix.y-.17*water_motion.z,.33,1.2);
	float drag=water_zone==1?1.64:(water_zone==3?.48:1.);
	float mobility=(glass?water_glass.y:1.)*(lamp?.51:1.);
	vec3 g=vec3(0.,-1.,0.);
	vec3 a=vec3(p.x*.22,0.,drag);
	g-=n*dot(n,g);
	a-=n*dot(n,a);
	// An inclined chart keeps the whole windshield continuous across 45°.
	// The rear window slopes down in +Z, the front rises in +Z.
	vec3 out_slope=vec3(0.);
	float coverage=0.;
	if(water_zone==1 || water_zone==3){
		vec3 t=water_zone==1?normalize(vec3(0.,.62,1.)):normalize(vec3(0.,-.29,1.));
		vec3 f=sheet(vec2(p.x,dot(p,t)),vec2(g.x,dot(g,t)),vec2(a.x,dot(a,t)),aa,density,size,mobility,pin,water_zone==1?4:5);
		out_slope=vec3(f.x,0.,0.)+t*f.y;
		coverage=f.z;
	}else{
		vec3 w=n*n;
		w=w*w*w;
		w/=max(.0001,dot(w,vec3(1.)));
		if(w.x>.002){
			vec3 f=sheet(p.zy,g.zy,a.zy,aa,density*.87,size,mobility,pin,glass?6:(lamp?7:2));
			out_slope.zy+=w.x*f.xy;
			coverage+=w.x*f.z;
		}
		if(w.y>.002){
			float roof=smoothstep(1.16,1.29,p.y);
			vec3 f=sheet(p.xz,g.xz,a.xz*(.88+.38*roof),aa,density*(1.08+.15*roof),size,mobility,pin,lamp?7:(roof>.5?1:0));
			out_slope.xz+=w.y*f.xy;
			coverage+=w.y*f.z;
		}
		if(w.z>.002){
			vec3 f=sheet(p.xy,g.xy,a.xy,aa,density*.91,size,mobility,pin,lamp?7:3);
			out_slope.xy+=w.z*f.xy;
			coverage+=w.z*f.z;
		}
	}
	out_slope-=n*dot(n,out_slope);
	out_slope*=water_shape.z/max(1.,length(out_slope));
	return vec4(out_slope,clamp(coverage,0.,1.));
}

vec3 water_normal(vec3 n,vec3 slope,vec3 eye){
	// Prevent the reflected ray from flipping under the body at grazing angles.
	vec3 h=n+slope;
	return normalize(h+eye*max(0.,.035-dot(h,eye)));
}
