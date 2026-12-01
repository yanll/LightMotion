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

float3 renderEffect(float2 pixel, float2 size, float time, float intensity, float4 audio, float4 motion, float outerRing) {
    float m=min(size.x,size.y);
    float2 p=(pixel-size*0.5)/m;
    float t=time+motion.y*0.38;
    // The ring rests small and dim. A detected onset attacks immediately,
    // then the shaped envelope gives it a slower, fluid release.
    float pulse=pow(clamp(motion.x,0.0,1.0),0.30);
    float radius=mix(0.142,0.252,pulse);
    float r=length(p);
    float a=atan2(p.y,p.x);
    float warp=(0.0042*sin(a*3.0+t*0.72)+0.0028*sin(a*7.0-t*0.48)+0.0018*sin(a*11.0+t*0.31))*(0.65+0.30*pulse);
    warp+=sin(a*32.0+t*2.1)*audio.w*0.0028*pulse;
    float d=r-radius-warp;
    float aa=0.75/m;
    float energy=intensity*(0.018+2.05*pulse);
    // Keep unlit pixels truly black; only the effect glow adds background light.
    float3 col=float3(0.0);
    // Continuous chromatic phase around a turbulent, antialiased silhouette.
    float phase=a/6.2831853-t*0.042+0.065*sin(a*3.0+t*0.35);
    float3 hue=fxPalette(phase+0.04);
    hue=hue*hue;
    // Pixel-sized luminous cores stay distinct from the narrower colored glow.
    float coreDistance=d/(0.00065+aa);
    float core=exp(-coreDistance*coreDistance);
    float filament=exp(-abs(d)/(0.0019+aa));
    float bloom=exp(-abs(d)/(0.009+0.006*pulse));
    float outer=exp(-abs(d)/(0.025+0.030*pulse));
    col+=hue*(filament*2.7+bloom*0.72+outer*0.14)*energy;
    col+=(float3(0.62,0.72,0.86)+hue*0.38)*core*0.90*energy;
    // Three offset ribbons travel at independent phases.
    for(int i=0;i<3;i++) {
        float f=float(i);
        float dr=d-(0.006+f*0.004)*(0.65+0.55*pulse)*sin(a*(2.0+f)+t*(0.46-f*0.18)+f*2.1);
        float3 ribbon=fxPalette(phase+f*0.115+0.08);
        col+=ribbon*ribbon*exp(-abs(dr)/(0.0008+aa))*0.58*energy;
    }
    float inside=1.0-smoothstep(radius-0.015,radius+0.008,r);
    float cloud=0.5+0.5*sin(p.x*14.0+sin(p.y*16.0+t*0.6)*1.6-t*0.48);
    float veil=exp(-abs(r-radius*0.78-0.015*sin(a*3.0+t*0.5))/0.023);
    col+=inside*fxPalette(phase+0.14)*veil*(0.018+0.034*cloud)*energy;
    float2 reflection=p-float2(-0.075,-0.115);
    col+=float3(0.13,0.23,0.28)*exp(-dot(reflection,reflection)/0.004)*inside*0.19;
    // Center bars flare with the onset and disappear back into the idle state.
    for(int i=0;i<5;i++) {
        float f=float(i)-2.0;
        float h=0.006+(0.010+0.034*pulse)*(1.0-abs(f)*0.17)*(0.90+0.10*sin(t*1.7+float(i)*0.8));
        float2 q=abs(p-float2(f*0.015,0.0))-float2(0.0022,h);
        float sd=length(max(q,float2(0.0,0.0)))+min(max(q.x,q.y),0.0)-0.002;
        float mark=1.0-smoothstep(-aa,aa,sd);
        col+=float3(0.48,0.83,1.0)*mark*(0.025+1.75*pulse)*intensity;
        col+=float3(0.06,0.18,0.30)*exp(-max(sd,0.0)*190.0)*0.16*energy;
    }
    // Ninety-six radial light blades sample the actual logarithmic spectrum.
    float spoke=abs(fract((a/6.2831853+0.5)*96.0)-0.5);
    float bladeHeight=0.006+motion.w*motion.w*0.070;
    float blade=step(radius+0.024,r)*(1.0-smoothstep(radius+0.024+bladeHeight,radius+0.027+bladeHeight,r));
    blade*=exp(-spoke*spoke*95.0)*motion.z*min(1.0,audio.x*3.0);
    col+=(hue*1.8+float3(0.15,0.23,0.30))*blade*intensity*pulse;
    col+=fxShockwave(r,radius+0.012,pulse,fxPalette(phase+0.15))*intensity*outerRing;
    col*=1.0-0.22*smoothstep(0.25,0.9,r);
    float3 outputColor=pow(1.0-exp(-col),float3(0.4545,0.4545,0.4545));
    // Stable triangular dither breaks up 8-bit color banding in dark glow falloff.
    float2 pixelCell=floor(pixel);
    float noise=fxHash(pixelCell+float2(17.0,31.0))-fxHash(pixelCell+float2(113.0,71.0));
    float luminance=dot(outputColor,float3(0.2126,0.7152,0.0722));
    float ditherStrength=smoothstep(0.006,0.12,luminance);
    return clamp(outputColor+noise*(ditherStrength/255.0),0.0,1.0);
}

fragment float4 effectFragment(VertexOut in [[stage_in]],constant Uniforms& u [[buffer(0)]], constant float* spectrum [[buffer(1)]]) {
 float2 p=in.position.xy-u.resolution*0.5;
 float index=fract(atan2(p.y,p.x)/6.2831853+0.5)*32.0;
 int lo=int(floor(index));
 float band=mix(spectrum[lo],spectrum[(lo+1)%32],fract(index));
 float4 motion=u.motion; motion.w=band;
 return float4(renderEffect(in.position.xy,u.resolution,u.time,u.intensity,u.audio,motion,u.outerRing),1);
}
