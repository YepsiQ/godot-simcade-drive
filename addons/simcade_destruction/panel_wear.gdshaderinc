	if (wear_slot>=0 && (paint_on || scratches_on)) {
		int tile = wear_slot;
		vec4 region = wear_layout;
		vec2 p = wear_axis==1 ? rest.zy : (wear_axis==2 ? rest.xz : rest.xy);
		if (tile==13 && roof_layout.z>0.0) {
			tile = rest.x<0.0 ? 13 : 14;
			if (rest.y>roof_line) {
				tile = 15;
				p = rest.xz;
				region = roof_layout;
			}
		}
		vec2 local = clamp((p-region.xy)/region.zw,vec2(0.001),vec2(0.999));
		vec2 origin = vec2(float(tile%4),floor(float(tile)*0.25));
		vec4 abrasion = texture(wear_tex,(origin+local)*0.25);
		int surface = black_trim ? 1 : response;
		float scratch = scratches_on ? abrasion.g : 0.0;
		float loss = paint_on ? abrasion.r : 0.0;
		// A flake boundary follows a locally stretched fold. Without a
		// contact or a high strain gradient, the coating stays intact.
		float fold = smoothstep(0.12,0.55,strain);
		float stress_band = smoothstep(0.025,0.21,stress);
		float bend = fold*max(stress_band,abrasion.b);
		// One yield threshold keeps adjacent flat paint free of contour bands.
		float fracture = abs(strain+stress*0.21-0.39+0.026*(abrasion.b-abrasion.a));
		float fissure = (1.0-smoothstep(0.009,0.038,fracture))*max(bend,abrasion.b);
		loss = paint_on ? max(loss,clamp(fissure*1.45,0.0,1.0)) : 0.0;
		float edge = paint_on ? abrasion.a : 0.0;
		vec3 substrate = mix(vec3(0.24,0.27,0.29),vec3(0.56,0.57,0.58),edge);
		vec3 score = vec3(0.68,0.69,0.65);
		float exposed_metal = 0.87;
		if (surface==1) {
			// Dark polymer beneath the colour coat, whitening at scored edges.
			substrate = mix(vec3(0.012,0.016,0.020),vec3(0.066,0.073,0.081),edge);
			score = vec3(0.41,0.40,0.37);
			exposed_metal = 0.0;
		} else if (surface==2) {
			// Two crossed fibre directions are only exposed inside the chip.
			vec2 tow = vec2(p.x+p.y,p.x-p.y);
			float fibre = pow(abs(sin(tow.x*839.0)*cos(tow.y*67.0)),3.0);
			loss = max(loss,paint_on ? fibre*max(abrasion.b,bend) : 0.0);
			substrate = mix(vec3(0.018,0.024,0.032),vec3(0.55,0.59,0.62),fibre);
			score = vec3(0.26+fibre*0.42);
			exposed_metal = 0.12;
		}
		float wear = max(loss,scratch);
		ALBEDO = mix(mix(base.rgb,substrate,loss),score,0.74*scratch);
		METALLIC = mix(metal,exposed_metal,loss);
		ROUGHNESS = mix(ROUGHNESS,surface==0 ? 0.53 : 0.78,wear);
		CLEARCOAT *= 1.0-wear;
	}

	float coverage;
	mix_deposits(soil_pos,soil_n,VERTEX,VIEW,NORMAL,ALBEDO,ROUGHNESS,SPECULAR,EMISSION,coverage);
	METALLIC *= 1.-coverage;
	CLEARCOAT *= 1.-coverage;
