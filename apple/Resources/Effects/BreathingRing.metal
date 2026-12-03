#define FX_PIXEL_Y_DOWN 1
#include <metal_stdlib>
using namespace metal;
struct Uniforms { float2 resolution; float time; float intensity; float4 audio; float4 motion; };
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

float3 renderEffect(float2 pixel, float2 size, float time, float intensity, float4 audio, float4 motion) {
    float m=min(size.x,size.y);
    float2 p=(pixel-size*0.5)/m;
    float t=time;
    float r=length(p);
    float a=atan2(p.y,p.x);
#if FX_PIXEL_Y_DOWN
    a=-a;
#endif
    float aa=0.75/m;
    float3 col=float3(0.0);

    // Three separate closed contours; frequency energy changes each ring's shape, not its brightness.
    for(int i=0;i<3;i++) {
        float f=float(i);
        float band=audio.y;
        if(i==1) band=audio.z;
        else if(i==2) band=audio.w;
        band=clamp(band,0.0,1.35)/1.35;

        float phaseOffset=f*2.0943951;
        float rotationSpeed=0.044;
        if(i==1) rotationSpeed=0.064;
        else if(i==2) rotationSpeed=0.032;
        float ringAngle=a+t*rotationSpeed;
        // Integer angular harmonics meet exactly at the seam, so the contour stays closed at every audio level.
        float idleWave=(0.0042+0.0007*sin(t*1.25+phaseOffset))*sin(ringAngle*3.0+phaseOffset)
                      +(0.0028+0.0005*sin(t*0.92-phaseOffset))*sin(ringAngle*7.0+phaseOffset*1.7)
                      +(0.0018+0.0003*sin(t*1.48+phaseOffset))*sin(ringAngle*11.0-phaseOffset*0.6);
        float drive=pow(band,0.78);
        float waveSpeed=0.55+drive*1.8;
        float musicWave=drive*(0.020*sin(ringAngle*3.0+t*waveSpeed+phaseOffset+0.5)
                              +0.010*sin(ringAngle*7.0-t*waveSpeed*0.72+phaseOffset*1.7)
                              +0.005*sin(ringAngle*11.0+t*waveSpeed*0.46-phaseOffset*0.6));
        // Equal base radii let phase-shifted waves cross instead of forming nested rings.
        float ringRadius=0.244+drive*0.008;
        float d=abs(r-ringRadius-idleWave-musicWave);

        // Keep all three rings equally luminous while retaining the flowing rainbow palette.
        float huePhase=ringAngle/6.2831853+0.065*sin(ringAngle*3.0)+f*0.055;
        float3 color=fxPalette(huePhase+0.04);
        color=color*color;
        float luminance=dot(color,float3(0.2126,0.7152,0.0722));
        color*=0.72/max(luminance,0.001);

        float core=exp(-pow(d/(0.00055+aa*0.7),2.0));
        float filament=exp(-d/(0.0011+aa*0.8));
        float tightGlow=exp(-d/0.0045);
        float energy=intensity*(0.94+0.06*(0.5+0.5*sin(t*1.05)));
        col+=color*(core*1.65+filament*1.10+tightGlow*0.18)*energy;
    }

    // Preserve a clean, unlit center while keeping a tight antialiased edge around each ring.
    col*=smoothstep(0.190,0.207,r);
    float3 outputColor=pow(1.0-exp(-max(col,float3(0.0))),float3(0.4545));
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
 return float4(renderEffect(in.position.xy,u.resolution,u.time,u.intensity,u.audio,motion),1);
}
