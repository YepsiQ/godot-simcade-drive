
	soil_pos = (to_shell * vec4(VERTEX, 1.0)).xyz;
	soil_n = normalize(mat3(to_shell) * NORMAL);

	mat3 frame = mat3(bind_pose);
	mat3 back = inverse(frame);
	rest = (bind_pose*vec4(VERTEX,1.0)).xyz;
	vec4 d = deformation(rest);
	stress = d.w;
	VERTEX += back*d.xyz;
	// Two columns of the deformation Jacobian in the authored tangent frame.
	// Central differences give a stable normal on both sides of a crease.
	vec3 t = TANGENT;
	if (dot(t,t)<0.1 || abs(dot(t,NORMAL))>0.999) {
		t = cross(NORMAL, abs(NORMAL.y)<0.9 ? vec3(0,1,0) : vec3(1,0,0));
	}
	t = normalize(t-NORMAL*dot(NORMAL,t));
	vec3 b = cross(NORMAL,t);
	float hand = dot(b,BINORMAL)<0.0 ? -1.0 : 1.0;
	float step_m = structural ? 0.014 : 0.041;
	vec3 u = normalize(frame*t)*step_m;
	vec3 v = normalize(frame*b)*step_m;
	vec3 du = back*(2.0*u + deformation(rest+u).xyz - deformation(rest-u).xyz);
	vec3 dv = back*(2.0*v + deformation(rest+v).xyz - deformation(rest-v).xyz);
	// Reuse both derivatives of the live or frozen 3D displacement field.
	strain = clamp((length(frame*du-2.0*u)+length(frame*dv-2.0*v))/(4.0*step_m),0.0,1.0);
	vec3 n = cross(du,dv);
	if (dot(n,n)>1e-11) {
		NORMAL = normalize(n);
		TANGENT = normalize(du);
		BINORMAL = hand*cross(NORMAL,TANGENT);
	}
