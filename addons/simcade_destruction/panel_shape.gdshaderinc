#include "res://addons/simcade_dirt/contamination/deposit_layer.gdshaderinc"
uniform sampler3D dents : filter_linear, repeat_disable;
uniform sampler3D plastic_field : filter_linear, repeat_disable;
uniform bool structural = false;
uniform int panel_kind = 0;
uniform vec4 rail[4];
uniform vec4 lift;
uniform bool body02 = false;
uniform int piece = 0;
uniform vec4 tail[4];
uniform vec4 tail_fold;
uniform vec2 door_limits;
uniform vec4 door_dent;
uniform vec3 low;
uniform vec3 span;
// Authored lengths in metres. The original reference keeps its calibrated defaults.
uniform vec4 sheet_bounds = vec4(-0.90,-2.075,1.54,2.19);
uniform vec4 frame_dims = vec4(0.84,0.84,0.90,2.06);
uniform float pillar_z = 0.19;
uniform vec2 axles = vec2(-1.27,1.27);
uniform mat4 bind_pose;
uniform int response; // 0 sheet metal, 1 flexible plastic, 2 brittle carbon
uniform float flex = 0.0;
uniform vec4 tint : source_color;
uniform float metal;
uniform float rough;
uniform float clear_coat;
uniform float glow;
uniform sampler2D albedo_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform float normal_strength = 0.0;
uniform bool rigid_optic = false;
uniform sampler2D wear_tex : filter_linear, repeat_disable, hint_default_black;
uniform int wear_slot = -1;
uniform int wear_axis;
uniform vec4 wear_layout;
uniform vec4 roof_layout;
uniform float roof_line = 1.09;
uniform bool black_trim = false;
uniform bool paint_on = true;
uniform bool scratches_on = true;
varying float strain;
varying vec3 rest;
varying float stress;

// The hood runs from the cowl to the front member. Interpolate the four
// measured rail endpoints, keeping the two sides independent.
vec4 member_at(float x, out float bend) {
	x *= 0.84/frame_dims.x;
	int i = x < -0.32 ? 0 : (x < 0.32 ? 1 : 2);
	float a = i==0 ? -0.84 : (i==1 ? -0.32 : 0.32);
	float t = clamp((x-a)/(i==1 ? 0.64 : 0.52),0.0,1.0);
	bend = mix(lift[i],lift[i+1],t);
	return mix(rail[i],rail[i+1],t);
}

float ridge_at(float s, float hinge) {
	return max(0.0,min(s/hinge,(1.0-s)/(1.0-hinge)));
}

vec3 hood_sheet(vec3 p, vec3 local_motion) {
	float bend;
	vec4 end = member_at(p.x,bend);
	float s = clamp((sheet_bounds.x-p.z)/max(0.2,sheet_bounds.x-sheet_bounds.y),0.0,1.0);
	float crush = clamp(end.z,0.0,0.50);
	// Two almost inextensible sheet spans meet at the yielded cross section.
	// Solve the triangle using its shortened chord, rather than a radial bump.
	float length0 = max(0.58,sheet_bounds.x-sheet_bounds.y);
	float chord = length0 - crush;
	float hinge = mix(end.w,0.58,smoothstep(0.20,0.50,crush));
	float rear = hinge*length0;
	float nose = length0-rear;
	float projection = (rear*rear - nose*nose + chord*chord)/(2.0*chord);
	float height = sqrt(max(0.0,rear*rear-projection*projection));
	float buckle = smoothstep(0.014,0.088,crush)*bend;
	float peak = ridge_at(s,hinge);
	vec3 u = end.xyz*s;
	u.z += peak*(rear-projection-crush*hinge)*min(1.0,buckle);
	u.y += min(0.39,buckle*height*0.68)*peak;
	// Torn latch clearance and a short opposing fold near the leading flange.
	float edge = max(0.0,(s-hinge)/(1.0-hinge));
	float lip = min(0.098,crush*0.34)*min(1.5,buckle);
	u.y += lip*(0.72*s-0.62*ridge_at(edge,0.68));
	// Between differently shortened rails the outer flange folds back along
	// the diagonal load path. Keep the hinge end seated at the cowl.
	float skew = rail[0].z-rail[3].z;
	float across = -sign(skew)*p.x;
	float pleat = max(0.0,1.0-abs(across-(0.31+0.35*(1.0-s)))/0.14);
	u.y -= min(0.071,abs(skew)*0.31)*pleat*peak*min(1.0,buckle);
	u.x += (0.09*end.x + 0.019*skew)*peak*min(1.3,buckle);
	return u + (local_motion-end.xyz)*0.19*edge*edge;
}

vec3 wing_sheet(vec3 p, vec3 local_motion) {
	int outer = p.x<0.0 ? 0 : 3;
	vec4 end = rail[outer];
	float side = sign(p.x);
	float s = clamp((sheet_bounds.x+0.16-p.z)/max(0.3,sheet_bounds.x-sheet_bounds.y-0.015),0.0,1.0);
	float upper = smoothstep(0.25,0.75,p.y);
	float inward = max(0.0,-side*end.x);
	float squeeze = max(0.0,end.z)+0.46*inward;
	// A diagonal yield line runs up from the wheel arch to the lamp seat.
	float hinge = clamp(end.w + (0.70-p.y)*0.46 + side*end.x*0.27,0.47,0.88);
	float peak = ridge_at(s,hinge);
	float bend = min(0.255,squeeze*0.81*lift[outer])*smoothstep(0.01,0.09,squeeze);
	vec3 u = mix(local_motion,end.xyz*s,0.52*upper);
	// The bolted upper flange follows the hood's lateral displacement.
	// Let the outer wheel lip turn out, without pulling the whole top seam apart.
	float flange = upper*(1.0-smoothstep(0.68,0.83,abs(p.x)));
	float curl = peak-0.38*ridge_at(s,min(0.945,hinge+0.16));
	u.x += side*bend*curl*mix(0.71,0.13,flange);
	u.x = mix(u.x,end.x*s+side*0.095*bend*peak,flange);
	u.y += bend*(0.70*peak*upper-0.27*ridge_at(s,0.9));
	u.z -= min(0.075,0.38*bend)*peak;
	// Bolted door seam and sill, free outer lip.
	return u * smoothstep(-0.01,0.16,s)*(0.38+0.62*smoothstep(0.13,0.48,p.y));
}

// 02 reuses the same cage and local 3D field. Separate panel boundaries
// terminate the load at the door frame, wheel arch and rear bulkhead.
vec4 tail_at(float x, out float bend) {
	x *= 0.84/frame_dims.x;
	int i = x < -0.32 ? 0 : (x < 0.32 ? 1 : 2);
	float a = i==0 ? -0.84 : (i==1 ? -0.32 : 0.32);
	float t = clamp((x-a)/(i==1 ? 0.64 : 0.52),0.0,1.0);
	bend = mix(tail_fold[i],tail_fold[i+1],t);
	return mix(tail[i],tail[i+1],t);
}

vec3 lid_sheet(vec3 p, vec3 motion) {
	float bend;
	vec4 rail_end = tail_at(p.x,bend);
	float lid_length = max(0.21,sheet_bounds.w-sheet_bounds.z);
	float s = clamp((p.z-sheet_bounds.z)/lid_length,0.0,1.0);
	float c = min(min(0.32,lid_length*0.63),rail_end.z);
	float k = mix(rail_end.w,0.52,smoothstep(0.13,0.3,c));
	float chord = lid_length-c;
	float back = lid_length*k;
	float front = lid_length-back;
	float x = (back*back-front*front+chord*chord)/(2.0*chord);
	float crease = ridge_at(s,k)*smoothstep(0.01,0.075,c);
	float rise = min(0.21,sqrt(max(0.0,back*back-x*x))*0.62*bend);
	vec3 u = vec3(rail_end.xy,-c)*s;
	u.z -= (back-x-c*k)*crease*min(1.0,bend);
	u.y += rise*crease - min(c,0.15)*0.21*ridge_at(s,0.88)*bend;
	u.x += clamp((tail[0].z-tail[3].z)*0.12,-0.04,0.04)*crease*bend;
	// Tie the lower vertical return into the header, keeping the cowl fixed.
	return mix(u,motion,0.29*s*(1.0-smoothstep(0.67,0.9,p.y)));
}

vec3 door_sheet(vec3 p, vec3 motion) {
	float t = clamp((p.z-door_limits.x)/(door_limits.y-door_limits.x),0.0,1.0);
	float border = smoothstep(0.0,0.18,t)*(1.0-smoothstep(0.79,1.0,t));
	float h = smoothstep(0.24,0.43,p.y)*(1.0-smoothstep(0.75,0.958,p.y));
	float side = sign(p.x);
	float along = (p.z-door_dent.x);
	float dy = p.y-clamp(door_dent.y,0.41,0.73);
	float compression = max(0.0,-motion.x*side);
	float slope = clamp(motion.z*3.5 + (0.5-t)*0.55,-0.52,0.52);
	float crease = max(0.0,1.0-abs(dy-slope*along)/0.157);
	float contact = clamp(1.0-abs(along)/0.56,0.0,1.0);
	float yielding = door_dent.z*door_dent.w*contact;
	float pinch = 0.48*yielding*crease;
	float inward = min(0.157,compression*0.66+pinch+0.24*door_dent.z*contact);
	float edge = smoothstep(0.68,1.0,t)*door_dent.z;
	vec3 u = vec3(-side*inward*(0.48+0.52*border),motion.y*0.35,motion.z*0.54);
	u.x += side*edge*0.105;
	u.y += 0.125*yielding*border*(0.45-crease);
	u.z -= edge*0.14;
	return u*h;
}

vec3 quarter_sheet(vec3 p, vec3 motion) {
	float side = sign(p.x);
	float s = smoothstep(frame_dims.z,frame_dims.w,p.z);
	float bend;
	vec4 rail_end = tail_at(frame_dims.x*side,bend);
	float load = rail_end.z + max(0.0,-rail_end.x*side)*0.42;
	float belt = smoothstep(0.46,0.76,p.y)*(1.0-smoothstep(0.89,1.13,p.y));
	float arch = smoothstep(0.318,0.50,length(vec2(p.z-axles.y,p.y-0.31)));
	float crease = ridge_at(s,clamp(rail_end.w+(p.y-0.72)*0.45,0.32,0.83));
	vec3 u = mix(motion,vec3(rail_end.xy,-rail_end.z)*s,0.52*belt);
	float fold = min(0.14,load*bend*0.48);
	u.x += side*fold*(crease-0.37*ridge_at(s,0.88))*belt;
	u.y += fold*0.61*crease*belt;
	u.z = max(u.z,-0.37);
	return u*(0.17+0.83*arch)*(1.0-smoothstep(0.95,1.14,p.y));
}

vec3 full_panel(vec3 p,vec3 u) {
	if (piece == 1) return lid_sheet(p,u);
	if (piece == 2) return door_sheet(p,u);
	if (piece == 3) return clamp(u,vec3(-0.118,-0.04,-0.095),vec3(0.118,0.075,0.095));
	if (piece == 4) return clamp(u,vec3(-0.15,-0.09,-0.37),vec3(0.15,0.145,0.04));
	if (piece == 5) {
		// Follow the two trunk mounts. Aerofoil and stays share the same chord.
		float t = clamp((p.x+0.47)/0.94,0.0,1.0);
		vec3 left = lid_sheet(vec3(-0.47,0.94,mix(sheet_bounds.z,sheet_bounds.w,0.82308)),vec3(0.0));
		vec3 right = lid_sheet(vec3(0.47,0.94,mix(sheet_bounds.z,sheet_bounds.w,0.82308)),vec3(0.0));
		return mix(left,right,t);
	}
	if (piece == 6) {
		if (p.z>frame_dims.z) {
			vec3 f = quarter_sheet(p,u);
			return mix(u,f,smoothstep(frame_dims.z,frame_dims.z+0.33,p.z)*smoothstep(0.38,0.67,abs(p.x)));
		}
		float pillar = (1.0-smoothstep(0.06,0.19,abs(p.z-pillar_z)))*smoothstep(0.74,0.94,p.y);
		return u*(1.0-0.83*pillar);
	}
	return u;
}

vec4 deformation(vec3 p) {
	if (rigid_optic) return vec4(0.0);
	vec4 d;
	if (structural) {
		if (panel_kind == 3 || (body02 && piece == 7)) return vec4(0.0); // rigid light assembly
		d = textureLod(plastic_field,(p-low)/span,0.0);
		if (panel_kind == 1) d.xyz = hood_sheet(p,d.xyz);
		if (panel_kind == 2) d.xyz = wing_sheet(p,d.xyz);
		if (body02) d.xyz = full_panel(p,d.xyz);
		else if (panel_kind == 4) d.xyz *= smoothstep(0.21,0.43,p.y)*(1.0-smoothstep(0.83,1.00,p.y));
	} else {
		d = textureLod(dents,(p-low)/span,0.0);
	}
	if (response == 1) {
		d.xyz *= 0.79 + 0.32*flex;
	} else if (response == 2) {
		d.xyz *= (body02 && piece == 5) ? 1.0 : 0.32;
		// The splitter loses stiffness at a short fracture line.
		d.y -= 0.065*smoothstep(0.46,0.69,d.w);
	}
	return d;
}
