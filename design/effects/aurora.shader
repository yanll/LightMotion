// Broad translucent curtains carry one damped impulse from the left edge.
float3 renderEffect(float2 pixel, float2 size, float time, float intensity, float4 audio, float4 motion) {
    float m=min(size.x,size.y);
    float2 p=(pixel-size*0.5)/m;
    float beat=clamp(motion.x,0.0,1.0);
    float age=-0.17*log(max(beat,0.001));
    float front=-0.52+age*3.5;
    float distance=(p.x-front)/0.20;
    float impulse=exp(-distance*distance)*pow(beat,0.42);
    float displacement=(0.077+0.025*clamp(audio.y/1.35,0.0,1.0))*impulse*sin((p.x-front)*23.0);
    float litFront=exp(-distance*distance*1.3)*pow(beat,0.72);
    float edge=1.0-smoothstep(0.37,0.62,abs(p.x));
    float3 light=float3(0.0,0.0,0.0);
    for(int i=0;i<4;i++) {
        float f=float(i);
        float center=-0.18+f*0.090;
        float resting=0.018*sin(p.x*4.2+f*0.65)+0.009*sin(p.x*8.0-f*0.42);
        float y=center+resting+displacement*(1.0-f*0.08);
        float d=p.y-y;
        float soft=exp(-max(d,0.0)/(0.080+f*0.008)-max(-d,0.0)/0.052);
        float edgeGlow=exp(-abs(d)/0.014);
        float folds=0.74+0.26*sin(p.x*26.0+f*1.4+time*0.26);
        float3 tint=float3(0.95,0.09,0.13);
        if(i==1) tint=float3(0.08,0.78,0.24);
        if(i==2) tint=float3(0.04,0.43,0.95);
        if(i==3) tint=float3(0.55,0.18,0.85);
        float drive=0.65+0.17*clamp(audio.x/1.35,0.0,1.0)+0.18*litFront;
        light+=tint*(0.26*soft*folds+0.18*edgeGlow)*edge*intensity*drive;
        light+=tint*(0.23*soft+0.08*edgeGlow)*litFront*edge*intensity;
    }
    return fxFinish(light);
}
