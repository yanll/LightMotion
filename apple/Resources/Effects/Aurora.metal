#include <metal_stdlib>
using namespace metal;
struct Uniforms { float2 resolution; float time; float intensity; float4 audio; float4 motion; float outerRing; };
struct VertexOut { float4 position [[position]]; };
vertex VertexOut effectVertex(uint id [[vertex_id]]) {
 float2 positions[3]={float2(-1,-1),float2(3,-1),float2(-1,3)};
 VertexOut o; o.position=float4(positions[id],0,1); return o;
}
float fxHash(float2 p) {
    return fract(sin(dot(p,float2(127.1,311.7)))*43758.5453);
}
float3 fxPalette(float phase) {
    return 0.54+0.46*cos(6.2831853*(float3(0.0,0.34,0.67)+phase));
}
float3 fxFinish(float3 light) {
    return pow(1.0-exp(-max(light,float3(0.0,0.0,0.0))),float3(0.4545,0.4545,0.4545));
}
// A local expanding impulse, driven by a detected onset rather than random time.
float3 fxShockwave(float r, float origin, float beat, float3 color) {
    float radius=origin+(1.0-beat)*0.23;
    return color*exp(-abs(r-radius)/0.0024)*beat*beat*0.72;
}

// Six separate ribbons create a broad, flowing aurora curtain.
float3 renderEffect(float2 pixel, float2 size, float time, float intensity, float4 audio, float4 motion, float outerRing) {
    float m=min(size.x,size.y);
    float2 p=(pixel-size*0.5)/m;
    time+=motion.y*0.48;
    float aa=0.85/m;
    float envelope=exp(-pow(abs(p.x)/0.43,4.0));
    float3 light=float3(0.003,0.006,0.014);
    light+=float3(0.006,0.024,0.025)*exp(-dot(p,p)*5.0);
    for(int i=0;i<6;i++) {
        float f=float(i);
        float y=0.074*(1.0+audio.y*1.2)*sin(p.x*8.0+time*0.55+f*0.45);
        y+=0.028*sin(p.x*18.0-time*0.37+f*0.8)+(f-2.5)*0.027;
        y+=0.012*audio.z*sin(p.x*43.0+time*2.3+f);
        float d=p.y-y;
        float curtain=exp(-abs(d)/0.027);
        float core=d/(0.0009+aa);
        float striation=0.65+0.35*sin(p.x*84.0+sin(p.x*12.0+time)*2.0+f*0.8);
        float3 color=fxPalette(0.28+f*0.055+p.x*0.20-time*0.025+audio.w*0.09);
        color=color*color;
        float drive=1.0+audio.x*0.85+motion.x*1.3;
        light+=color*curtain*0.48*striation*envelope*intensity*drive;
        light+=(float3(0.18,0.22,0.25)+color*0.82)*exp(-core*core)*1.70*envelope*intensity*drive;
        light+=color*exp(-abs(d-0.04)/0.058)*0.07*envelope*intensity;
        // High frequencies produce traveling sparks along the six light ribbons.
        float spark=pow(0.5+0.5*cos(p.x*145.0-time*(4.0+f)+f*9.0),28.0);
        light+=(color+float3(0.2,0.3,0.4))*exp(-abs(d)/0.003)*spark*audio.w*3.0*envelope*intensity;
    }
    float streak=abs(p.x-(1.0-motion.x)*1.2+0.6);
    light+=float3(0.12,0.35,0.55)*exp(-streak/0.012)*exp(-abs(p.y)/0.20)*motion.x*audio.x*intensity;
    return fxFinish(light);
}

fragment float4 effectFragment(VertexOut in [[stage_in]],constant Uniforms& u [[buffer(0)]], constant float* spectrum [[buffer(1)]]) {
 float2 p=in.position.xy-u.resolution*0.5;
 float index=fract(atan2(p.y,p.x)/6.2831853+0.5)*32.0;
 int lo=int(floor(index));
 float band=mix(spectrum[lo],spectrum[(lo+1)%32],fract(index));
 float4 motion=u.motion; motion.w=band;
 return float4(renderEffect(in.position.xy,u.resolution,u.time,u.intensity,u.audio,motion,u.outerRing),1);
}
