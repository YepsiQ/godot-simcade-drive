shader_type spatial;
render_mode cull_disabled, depth_draw_never, skip_vertex_transform, specular_disabled, fog_disabled;
uniform sampler2D positive : filter_linear_mipmap,repeat_disable;
uniform sampler2D negative : filter_linear_mipmap,repeat_disable;
uniform sampler2D scene_z : hint_depth_texture,filter_nearest,repeat_disable;
uniform float softness=0.35;
uniform float contrast=1.;
uniform float scatter=0.36;
varying vec4 tint;
varying vec4 rotation;
varying float timeline;
varying vec3 lit_pos;
varying vec3 lit_neg;

void vertex(){
    float seed=INSTANCE_CUSTOM.x;
    float age=INSTANCE_CUSTOM.y;
    float angle=seed*6.283185+(seed-0.5)*age*1.9;
    float mirror=seed>0.5?-1.:1.;
    vec2 axis=vec2(cos(angle),sin(angle));
    rotation=vec4(axis*mirror,-axis.y,axis.x);
    vec2 offset=mat2(rotation.xy,rotation.zw)*VERTEX.xy;
    vec2 size=vec2(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz));
    VERTEX=MODELVIEW_MATRIX[3].xyz+vec3(offset*size,0.);
    NORMAL=vec3(0.,0.,1.);
    tint=COLOR;
    tint.a*=smoothstep(0.,0.045,age);
    timeline=clamp(age*(0.68+0.31*seed)+0.21*fract(seed*17.),0.,1.)*63.;
}
vec2 atlas(float frame,vec2 uv){
    return (vec2(mod(frame,8.),floor(frame*0.125))+uv)*0.125;
}
void fragment(){
    vec2 p=atlas(floor(timeline),UV);
    vec2 q=atlas(min(floor(timeline)+1.,63.),UV);
    float u=fract(timeline);
    vec4 a=mix(texture(positive,p),texture(positive,q),u);
    vec3 b=mix(texture(negative,p).rgb,texture(negative,q).rgb,u);
    if(a.a*tint.a<0.002)discard;
    float depth=textureLod(scene_z,SCREEN_UV,0.).r;
    vec4 scene=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
    float fade=smoothstep(0.,softness,VERTEX.z-scene.z/max(scene.w,0.00001));
    lit_pos=a.rgb;
    lit_neg=b;
    ALBEDO=tint.rgb;
    ROUGHNESS=1.;
    ALPHA=clamp(a.a*tint.a*fade,0.,0.94);
}
void light(){
    vec3 d=vec3(dot(rotation.xy,LIGHT.xy),dot(rotation.zw,LIGHT.xy),LIGHT.z);
    vec3 trans=mix(lit_neg,lit_pos,step(vec3(0.),d));
    float transmission=dot(d*d,trans);
    float phase=(1.-scatter*scatter)/pow(max(.12,1.+scatter*scatter+2.*scatter*dot(LIGHT,VIEW)),1.5);
    float response=max(.06,mix(.62,transmission,contrast));
    DIFFUSE_LIGHT+=LIGHT_COLOR*ATTENUATION*response*mix(1.,min(phase,3.8),0.56)*0.31831;
}
