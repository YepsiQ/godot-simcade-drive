shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform float weave;
varying vec2 face;
void vertex() {
	face = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
}
void fragment() {
	vec2 p = mat2(vec2(0.8,0.6),vec2(-0.6,0.8))*face*310.0;
	float fade = 1.0-smoothstep(0.25,1.0,length(fwidth(p)));
	float warp = step(2.0,mod(floor(p.x)+floor(p.y),4.0));
	float across = mix(p.x,p.y,warp);
	float strand = sin(fract(across)*PI);
	float v = (mix(0.65,1.35,warp)*strand-0.63)*fade;
	ALBEDO = vec3(0.022,0.025,0.028)*(1.0+v*weave);
	METALLIC = 0.34;
	ROUGHNESS = 0.38-0.12*v*weave;
	CLEARCOAT = 0.86;
	CLEARCOAT_ROUGHNESS = 0.055;
}
