shader_type particles;
render_mode disable_force, disable_velocity, keep_data;
uniform vec2 wind;
void process(){
    float age = CUSTOM.y + DELTA * CUSTOM.z;
    CUSTOM.y = age;
    if(age>=1.0 || CUSTOM.z<=0.0) { ACTIVE=false; }
    else {
        float phase = CUSTOM.x * 37.4 + age * 6.6;
        float eddy = TRANSFORM[2].z;
        vec3 curl = vec3(sin(phase),0.32*cos(phase*1.7),cos(phase*0.87));
        vec3 flow = vec3(wind.x,0.,wind.y)*smoothstep(0.,0.22,age);
        TRANSFORM[3].xyz += DELTA*(VELOCITY+flow+curl*eddy*(0.28+age));
        TRANSFORM[3].y=max(0.055,TRANSFORM[3].y);
        VELOCITY.xz *= exp(-1.28*DELTA);
        float ds = CUSTOM.w*DELTA*CUSTOM.z*(1.85-1.7*age);
        TRANSFORM[0].x += ds;
        TRANSFORM[1].y += ds*0.85;
        COLOR.a *= exp(-DELTA*CUSTOM.z*(1.35+smoothstep(.58,1.,age)*9.));
    }
}
