#define FX_PIXEL_Y_DOWN 1
#include <metal_stdlib>
using namespace metal;
struct Uniforms { float2 resolution; float time; float intensity; float4 audio; float4 motion; float4 background; };
struct VertexOut { float4 position [[position]]; };
vertex VertexOut effectVertex(uint id [[vertex_id]]) {
 float2 positions[3]={float2(-1,-1),float2(3,-1),float2(-1,3)};
 VertexOut o; o.position=float4(positions[id],0,1); return o;
}
float3 fxBackgroundPixel(device const uint* bgPixels,int x,int y) {
 uint rgba=bgPixels[2+y*bgPixels[0]+x];
 return float3(float(rgba&255u),float((rgba>>8)&255u),float((rgba>>16)&255u))/255.0;
}
// Center-cropped aspect fill, sampled from the same lossless PNG pixels on every platform.
float3 fxBackgroundColor(float2 pixel, float2 size, float2 imageSize, device const uint* bgPixels) {
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 source=clamp((pixel-size*0.5)/scale+imageSize*0.5-0.5,float2(0.0),imageSize-1.0);
    float2 low=floor(source);
    float2 high=min(low+1.0,imageSize-1.0);
    float2 blend=fract(source);
    float3 top=mix(fxBackgroundPixel(bgPixels,int(low.x),int(low.y)),fxBackgroundPixel(bgPixels,int(high.x),int(low.y)),blend.x);
    float3 bottom=mix(fxBackgroundPixel(bgPixels,int(low.x),int(high.y)),fxBackgroundPixel(bgPixels,int(high.x),int(high.y)),blend.x);
    return mix(top,bottom,blend.y);
}
float3 fxOverBackground(float3 effect, float3 background) {
    // Screen blending leaves the original image visible through black regions and preserves bright ring lines.
    return 1.0-(1.0-effect)*(1.0-background);
}
// Fine center waveform: 256 real FFT bands, rotated clockwise 270 degrees.
// Frequency runs from bottom to top; the panel meter keeps its original layout.
float2 fxSpectrumPosition(float2 pixel,float2 size) {
    float2 p=(pixel-size*0.5)/min(size.x,size.y);
    return float2(-p.y,p.x);
}
int fxSpectrumIndex(float2 pixel,float2 size) {
    return int(clamp(floor((fxSpectrumPosition(pixel,size).x+0.17)/0.34*256.0),0.0,255.0));
}
float3 fxSpectrumOverlay(float3 color,float2 pixel,float2 size,float level) {
    float m=min(size.x,size.y);
    float2 p=fxSpectrumPosition(pixel,size);
    if(abs(p.x)>0.17 || abs(p.y)>0.075) return color;
    float coordinate=(p.x+0.17)/0.34*256.0;
    float taper=pow(max(0.0,1.0-abs(fract(coordinate)-0.5)*2.0),0.6);
    // Gentle frequency equalization, independent from the panel meter and ring scatter.
    // Do not normalize each frame to its loudest bin: sustained bass must retain headroom.
    float frequencyPosition=clamp(coordinate/256.0,0.0,1.0);
    float equalizer=mix(0.62,0.78,smoothstep(0.17,0.55,frequencyPosition));
    equalizer=mix(equalizer,0.92,smoothstep(0.65,0.90,frequencyPosition));
    float signal=smoothstep(0.035,0.98,clamp(level,0.0,1.0)*equalizer*0.94);
    float response=pow(signal,1.35);
    float edge=1.0-smoothstep(0.145,0.17,abs(p.x));
    float height=0.0004+0.072*response*(0.35+0.65*taper)*edge;
    float vertical=abs(p.y)/max(height,0.0001);
    float coverage=1.0-smoothstep(height-0.65/m,height+0.65/m,abs(p.y));
    float3 warm=mix(float3(1.0,0.92,0.04),float3(1.0,0.27,0.015),smoothstep(0.15,1.0,vertical));
    float3 cool=mix(float3(0.88,1.0,0.03),float3(0.12,0.85,0.38),smoothstep(0.12,1.0,vertical));
    // Rotating the original overlay places warm peaks on the left, cool on the right.
    float3 waveform=p.y<0.0?warm:cool;
    float alpha=coverage*(0.7+response*0.25);
    return mix(color,waveform,alpha);
}
#define FX_CENTER_SPECTRUM 1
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
    float3 scatter=float3(0.0);

    // Three separate closed contours; audio changes only their scattered light, never their shape or rotation.
    for(int i=0;i<3;i++) {
        float f=float(i);
        float band=audio.y;
        if(i==1) band=audio.z;
        else if(i==2) band=audio.w;
        band=clamp(band,0.0,1.35)/1.35;
        float drive=smoothstep(0.06,0.96,band);
        float pulse=drive*0.88+pow(clamp(motion.x,0.0,1.0),3.0)*0.12;

        float phaseOffset=f*2.0943951;
        float rotationSpeed=0.044;
        if(i==1) rotationSpeed=0.064;
        else if(i==2) rotationSpeed=0.032;
        float ringAngle=a+t*rotationSpeed;
        // Integer angular harmonics meet exactly at the seam, so the contour stays closed at every audio level.
        float idleWave=(0.0084+0.0014*sin(t*1.25+phaseOffset))*sin(ringAngle*3.0+phaseOffset)
                      +(0.0056+0.0010*sin(t*0.92-phaseOffset))*sin(ringAngle*7.0+phaseOffset*1.7)
                      +(0.0036+0.0006*sin(t*1.48+phaseOffset))*sin(ringAngle*11.0-phaseOffset*0.6);
        // Equal base radii let phase-shifted waves cross instead of forming nested rings.
        float ringRadius=0.244;
        float radialOffset=r-ringRadius-idleWave;
        float d=abs(radialOffset);

        // Keep all three rings equally luminous while retaining the flowing rainbow palette.
        float huePhase=ringAngle/6.2831853+0.065*sin(ringAngle*3.0)+f*0.055;
        float3 color=fxPalette(huePhase+0.04);
        color=color*color;
        float luminance=dot(color,float3(0.2126,0.7152,0.0722));
        color*=0.72/max(luminance,0.001);

        float core=exp(-pow(d/(0.00040+aa*0.6),2.0));
        float filament=exp(-d/(0.0008+aa*0.65));
        float tightGlow=exp(-d/0.0034);
        float energy=intensity*(0.94+0.06*(0.5+0.5*sin(t*1.05)));
        // Silence adds no scatter; music opens both its reach and brightness without changing the line core.
        // Inner scatter has one third of the outward reach, leaving most of the center dark.
        float scatterWidth=0.001+(radialOffset<0.0?0.008:0.024)*pulse;
        float scatteredGlow=exp(-d/scatterWidth)*1.5*pow(pulse,1.15);
        col+=color*(core*1.65+filament*1.10+tightGlow*0.18)*energy;
        scatter+=color*scatteredGlow*energy;
    }

    // Keep the line treatment; let only audio scatter feather a little into the black inner rim.
    col*=smoothstep(0.190,0.207,r);
    // Bound the combined bloom in linear light, preserving its hue and contrast with all three filaments.
    float scatterPeak=max(scatter.x,max(scatter.y,scatter.z));
    scatter*=0.65/(0.65+scatterPeak);
    col+=scatter*smoothstep(0.190,0.220,r);
    float3 outputColor=pow(1.0-exp(-max(col,float3(0.0))),float3(0.4545));
    float2 pixelCell=floor(pixel);
    float noise=fxHash(pixelCell+float2(17.0,31.0))-fxHash(pixelCell+float2(113.0,71.0));
    float luminance=dot(outputColor,float3(0.2126,0.7152,0.0722));
    float ditherStrength=smoothstep(0.006,0.12,luminance);
    return clamp(outputColor+noise*(ditherStrength/255.0),0.0,1.0);
}

fragment float4 effectFragment(VertexOut in [[stage_in]],constant Uniforms& u [[buffer(0)]], constant float* spectrum [[buffer(1)]], device const uint* bgPixels [[buffer(2)]]) {
 float2 p=in.position.xy-u.resolution*0.5;
 float index=fract(atan2(p.y,p.x)/6.2831853+0.5)*32.0;
 int lo=int(floor(index));
 float band=mix(spectrum[lo],spectrum[(lo+1)%32],fract(index));
 float4 motion=u.motion; motion.w=band;
 float3 color=renderEffect(in.position.xy,u.resolution,u.time,u.intensity,u.audio,motion);
 if(u.background.x>0.5) color=fxOverBackground(color,fxBackgroundColor(in.position.xy,u.resolution,float2(bgPixels[0],bgPixels[1]),bgPixels));
 if(u.motion.z>0.5 && FX_CENTER_SPECTRUM!=0) color=fxSpectrumOverlay(color,in.position.xy,u.resolution,spectrum[32+fxSpectrumIndex(in.position.xy,u.resolution)]);
 return float4(color,1);
}
