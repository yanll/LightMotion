// Generated. Edit design/effects/catalog.json and individual shaders.
#pragma once
#include <array>
#include <cstddef>
struct EffectDefinition { const char* id; const wchar_t* name; const wchar_t* description; const char* source; size_t sourceSize; };
static const char kEffectSource0[] = R"LUMA(#define FX_PIXEL_Y_DOWN 1
cbuffer Params : register(b0) { float2 resolution; float time; float intensity; float4 audio; float4 motion; float4 background; };
StructuredBuffer<uint> bgPixels : register(t0);
StructuredBuffer<float> spectrum : register(t1);
struct VertexOut { float4 position : SV_POSITION; };
VertexOut VSMain(uint id : SV_VertexID) {
 float2 p[3]={float2(-1,-1),float2(-1,3),float2(3,-1)};
 VertexOut o; o.position=float4(p[id],0,1); return o;
}
float3 fxBackgroundPixel(int x,int y) {
 uint rgba=bgPixels[2+y*bgPixels[0]+x];
 return float3(float(rgba&255u),float((rgba>>8)&255u),float((rgba>>16)&255u))/255.0;
}
// Center-cropped aspect fill, sampled from the same lossless PNG pixels on every platform.
float3 fxBackgroundColor(float2 pixel, float2 size, float2 imageSize) {
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 source=clamp((pixel-size*0.5)/scale+imageSize*0.5-0.5,float2(0.0,0.0),imageSize-1.0);
    float2 low=floor(source);
    float2 high=min(low+1.0,imageSize-1.0);
    float2 blend=frac(source);
    float3 top=lerp(fxBackgroundPixel(int(low.x),int(low.y)),fxBackgroundPixel(int(high.x),int(low.y)),blend.x);
    float3 bottom=lerp(fxBackgroundPixel(int(low.x),int(high.y)),fxBackgroundPixel(int(high.x),int(high.y)),blend.x);
    return lerp(top,bottom,blend.y);
}
float3 fxOverBackground(float3 effect, float3 background) {
    // Screen blending leaves the original image visible through black regions and preserves bright ring lines.
    return 1.0-(1.0-effect)*(1.0-background);
}
// Audio drives a live grade of the shared photograph instead of swapping images.
float3 fxCyberBackgroundStyle(float3 center, float3 soft, float4 audio, float4 motion) {
    float level=max(max(audio.x,audio.y),max(audio.z,audio.w));
    float energy=clamp(max(level/1.35,motion.x*0.9),0.0,1.0)*step(0.5,motion.z);
    float beat=clamp(motion.x,0.0,1.0);
    float3 color=lerp(center,soft,0.55*energy);
    float y=dot(color,float3(0.299,0.587,0.114));
    float i=dot(color,float3(0.596,-0.274,-0.322));
    float q=dot(color,float3(0.211,-0.523,0.312));
    float angle=energy*0.72+beat*0.10;
    float si=i*cos(angle)-q*sin(angle);
    float sq=i*sin(angle)+q*cos(angle);
    float3 toned=float3(y+0.956*si+0.621*sq,y-0.272*si-0.647*sq,y-1.106*si+1.703*sq);
    float saturation=1.0+0.42*energy;
    toned=y+(toned-y)*saturation;
    float contrast=1.0+0.28*energy+0.12*beat;
    return clamp((toned-0.5)*contrast+0.5,0.0,1.0);
}
// Stage lights follow the PNG's aspect-fill coordinates, so resizing cannot
// make them slide across the scenery. Only their light responds to the audio.
float3 fxCyberBeams(float3 color,float2 pixel,float2 size,float2 imageSize,float time,float intensity,float4 audio,float4 motion,float haloBoost) {
    float enabled=step(0.5,motion.z);
    float level=max(audio.y,max(audio.z,audio.w));
    float beat=clamp(motion.x,0.0,1.0);
    if(enabled<0.5 || max(level,beat)<0.001) return color;
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 aspect=float2(imageSize.x/imageSize.y,1.0);
    float2 source=((pixel-size*0.5)/scale/imageSize+0.5)*aspect;
    float aa=0.65/(scale*imageSize.y);
    float3 light=float3(0.0,0.0,0.0);
    for(int i=0;i<14;i++) {
        // Uneven, crossing diagonals sampled from the source stage, not a radial fan.
        float2 start=float2(0.00,0.54), end=float2(0.30,0.78);
        float3 tint=float3(0.30,0.12,1.0);
        if(i==1) { start=float2(0.00,0.71); end=float2(0.31,0.97); tint=float3(0.12,1.0,0.30); }
        if(i==2) { start=float2(0.02,0.98); end=float2(0.24,0.42); tint=float3(0.85,0.09,0.65); }
        if(i==3) { start=float2(0.24,0.77); end=float2(0.43,0.44); tint=float3(0.08,0.63,1.0); }
        if(i==4) { start=float2(0.07,0.00); end=float2(0.40,0.67); tint=float3(0.10,1.0,0.46); }
        if(i==5) { start=float2(0.52,0.65); end=float2(0.81,0.00); tint=float3(0.77,0.08,1.0); }
        if(i==6) { start=float2(0.63,0.31); end=float2(0.70,0.00); tint=float3(0.45,0.10,1.0); }
        if(i==7) { start=float2(0.61,0.56); end=float2(0.86,0.03); tint=float3(0.12,1.0,0.48); }
        if(i==8) { start=float2(0.72,0.69); end=float2(1.00,0.53); tint=float3(0.92,0.10,0.62); }
        if(i==9) { start=float2(0.65,0.97); end=float2(1.00,0.71); tint=float3(0.10,1.0,0.42); }
        // Central diagonals survive the narrow source crop on phones.
        if(i==10) { start=float2(0.28,0.10); end=float2(0.62,0.76); tint=float3(0.08,0.65,1.0); }
        if(i==11) { start=float2(0.75,0.09); end=float2(0.40,0.80); tint=float3(0.10,1.0,0.42); }
        if(i==12) { start=float2(0.49,0.55); end=float2(0.60,0.02); tint=float3(0.30,0.22,1.0); }
        if(i==13) { start=float2(0.44,0.98); end=float2(0.62,0.38); tint=float3(0.85,0.10,0.65); }
        start*=aspect; end*=aspect;
        float2 segment=end-start;
        float along=dot(source-start,segment)/dot(segment,segment);
        if(along<=0.0 || along>=1.0) continue;
        float2 normal=float2(-segment.y,segment.x)/length(segment);
        float offset=dot(source-start-segment*along,normal);
        // Reject most fragments before evaluating the fine irregularity and glow.
        if(abs(offset)>0.052) continue;
        float seed=float(i)*2.173;
        float bend=sin(along*19.0+seed)*0.00065+sin(along*53.0-seed)*0.00030;
        float distance=abs(offset-bend);
        float width=0.0048+0.0021*(0.5+0.5*sin(along*28.0+seed));
        float core=exp(-distance*distance/(width*width+aa*aa));
        float haze=exp(-distance/0.0095)*0.30;
        float ends=smoothstep(0.0,0.08,along)*(1.0-smoothstep(0.88,1.0,along));
        float broken=0.45+0.55*pow(0.5+0.5*sin(along*36.0+seed),2.0);
        float glint=0.85+0.15*sin(along*11.0-time*1.1+seed);
        float band=audio.y;
        if(i==0 || i==3 || i==6 || i==9) band=audio.w;
        else if(i==2 || i==5 || i==8) band=audio.z;
        float normalized=clamp(band/1.35,0.0,1.0);
        float body=smoothstep(0.02,0.65,normalized);
        float accent=smoothstep(0.16,0.70,normalized);
        // A restrained sustained light leaves enough headroom for a clear beat flash.
        float hit=beat*beat*beat;
        float pulse=clamp(lerp(0.18,0.27,haloBoost)*body
                         +lerp(0.22,0.30,haloBoost)*accent
                         +lerp(0.90,1.00,haloBoost)*hit,0.0,1.0);
        light+=tint*(core+haze)*ends*broken*glint*pulse;
    }
    // Bound the added light independently of sensitivity and beam intersections.
    // Screen blending lets beams cross the scenery, filaments and meter without opaque coverage.
    float peak=max(light.x,max(light.y,light.z));
    light*=lerp(0.62,0.92,haloBoost)/(0.45+peak);
    light*=0.65+0.35*clamp(intensity/1.8,0.0,1.0);
    return 1.0-(1.0-color)*(1.0-light);
}
#define FX_CENTER_SPECTRUM 1
float fxHash(float2 p) {
    return frac(sin(dot(p,float2(127.1,311.7)))*43758.5453);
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

// Fine waveform: 256 FFT bands, drawn as a continuous contour in the upper
// part of the viewport. Frequency runs from bottom to top.
float2 fxSpectrumPosition(float2 pixel,float2 size) {
    float centerY=size.y*(FX_PIXEL_Y_DOWN!=0?0.30:0.70);
    float2 p=(pixel-float2(size.x*0.5,centerY))/min(size.x,size.y);
    return float2(FX_PIXEL_Y_DOWN!=0?-p.y:p.y,p.x);
}
int fxSpectrumIndex(float2 pixel,float2 size) {
    return int(clamp(floor((fxSpectrumPosition(pixel,size).x+0.17)/0.34*256.0),0.0,255.0));
}
float3 fxSpectrumOverlay(float3 color,float2 pixel,float2 size,float2 levels) {
    float m=min(size.x,size.y);
    float2 p=fxSpectrumPosition(pixel,size);
    if(abs(p.x)>0.17 || abs(p.y)>0.075) return color;
    float coordinate=(p.x+0.17)/0.34*256.0;
    float level=lerp(levels.x,levels.y,frac(coordinate));
    // Gentle frequency equalization, independent from the panel meter and ring scatter.
    // Do not normalize each frame to its loudest bin: sustained bass must retain headroom.
    float frequencyPosition=clamp(coordinate/256.0,0.0,1.0);
    float equalizer=lerp(0.62,0.78,smoothstep(0.17,0.55,frequencyPosition));
    equalizer=lerp(equalizer,0.92,smoothstep(0.65,0.90,frequencyPosition));
    float signal=smoothstep(0.035,0.98,clamp(level,0.0,1.0)*equalizer*0.94);
    float response=pow(signal,1.35);
    float edge=1.0-smoothstep(0.145,0.17,abs(p.x));
    float height=0.0004+0.072*response*edge;
    float vertical=abs(p.y)/max(height,0.0001);
    float coverage=1.0-smoothstep(height-0.65/m,height+0.65/m,abs(p.y));
    // Use the same flowing rainbow and luminance balance as the three ring contours.
    float3 palette=fxPalette(frequencyPosition+0.04);
    palette*=palette;
    float luminance=dot(palette,float3(0.2126,0.7152,0.0722));
    palette*=0.72/max(luminance,0.001);
    float3 waveform=fxFinish(palette*(1.0-0.3*smoothstep(0.25,1.0,vertical)));
    float alpha=coverage*(0.7+response*0.25);
    return lerp(color,waveform,alpha);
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
    float3 col=float3(0.0,0.0,0.0);
    float3 scatter=float3(0.0,0.0,0.0);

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
    float3 outputColor=pow(1.0-exp(-max(col,float3(0.0,0.0,0.0))),float3(0.4545,0.4545,0.4545));
    float2 pixelCell=floor(pixel);
    float noise=fxHash(pixelCell+float2(17.0,31.0))-fxHash(pixelCell+float2(113.0,71.0));
    float luminance=dot(outputColor,float3(0.2126,0.7152,0.0722));
    float ditherStrength=smoothstep(0.006,0.12,luminance);
    return clamp(outputColor+noise*(ditherStrength/255.0),0.0,1.0);
}

float4 PSMain(VertexOut v) : SV_TARGET {
 float2 p=v.position.xy-resolution*0.5;
 float index=frac(atan2(p.y,p.x)/6.2831853+0.5)*32.0;
 int lo=int(floor(index));
 float band=lerp(spectrum[lo],spectrum[(lo+1)%32],frac(index));
 float4 ringMotion=motion;ringMotion.w=band;
 float2 effectPixel=v.position.xy;
 float2 effectSize=resolution;
 float3 color=renderEffect(effectPixel,effectSize,time,intensity,audio,ringMotion);

 if(background.x>0.5) {
  float2 imageSize=float2(bgPixels[0],bgPixels[1]);
  float3 background=fxBackgroundColor(v.position.xy,resolution,imageSize);
  color=fxOverBackground(color,background);
 }

 if(motion.z>0.5 && FX_CENTER_SPECTRUM!=0) {
  int fineIndex=fxSpectrumIndex(v.position.xy,resolution);
  float2 fineLevels=float2(spectrum[32+fineIndex],spectrum[32+min(fineIndex+1,255)]);
  color=fxSpectrumOverlay(color,v.position.xy,resolution,fineLevels);
 }
 color=fxCyberBeams(color,v.position.xy,resolution,float2(bgPixels[0],bgPixels[1]),time,intensity,audio,motion,0.0);

 return float4(color,1);
}
)LUMA";
static const char kEffectSource1[] = R"LUMA(#define FX_PIXEL_Y_DOWN 1
cbuffer Params : register(b0) { float2 resolution; float time; float intensity; float4 audio; float4 motion; float4 background; };
StructuredBuffer<uint> bgPixels : register(t0);
StructuredBuffer<float> spectrum : register(t1);
struct VertexOut { float4 position : SV_POSITION; };
VertexOut VSMain(uint id : SV_VertexID) {
 float2 p[3]={float2(-1,-1),float2(-1,3),float2(3,-1)};
 VertexOut o; o.position=float4(p[id],0,1); return o;
}
float3 fxBackgroundPixel(int x,int y) {
 uint rgba=bgPixels[2+y*bgPixels[0]+x];
 return float3(float(rgba&255u),float((rgba>>8)&255u),float((rgba>>16)&255u))/255.0;
}
// Center-cropped aspect fill, sampled from the same lossless PNG pixels on every platform.
float3 fxBackgroundColor(float2 pixel, float2 size, float2 imageSize) {
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 source=clamp((pixel-size*0.5)/scale+imageSize*0.5-0.5,float2(0.0,0.0),imageSize-1.0);
    float2 low=floor(source);
    float2 high=min(low+1.0,imageSize-1.0);
    float2 blend=frac(source);
    float3 top=lerp(fxBackgroundPixel(int(low.x),int(low.y)),fxBackgroundPixel(int(high.x),int(low.y)),blend.x);
    float3 bottom=lerp(fxBackgroundPixel(int(low.x),int(high.y)),fxBackgroundPixel(int(high.x),int(high.y)),blend.x);
    return lerp(top,bottom,blend.y);
}
float3 fxOverBackground(float3 effect, float3 background) {
    // Screen blending leaves the original image visible through black regions and preserves bright ring lines.
    return 1.0-(1.0-effect)*(1.0-background);
}
// Audio drives a live grade of the shared photograph instead of swapping images.
float3 fxCyberBackgroundStyle(float3 center, float3 soft, float4 audio, float4 motion) {
    float level=max(max(audio.x,audio.y),max(audio.z,audio.w));
    float energy=clamp(max(level/1.35,motion.x*0.9),0.0,1.0)*step(0.5,motion.z);
    float beat=clamp(motion.x,0.0,1.0);
    float3 color=lerp(center,soft,0.55*energy);
    float y=dot(color,float3(0.299,0.587,0.114));
    float i=dot(color,float3(0.596,-0.274,-0.322));
    float q=dot(color,float3(0.211,-0.523,0.312));
    float angle=energy*0.72+beat*0.10;
    float si=i*cos(angle)-q*sin(angle);
    float sq=i*sin(angle)+q*cos(angle);
    float3 toned=float3(y+0.956*si+0.621*sq,y-0.272*si-0.647*sq,y-1.106*si+1.703*sq);
    float saturation=1.0+0.42*energy;
    toned=y+(toned-y)*saturation;
    float contrast=1.0+0.28*energy+0.12*beat;
    return clamp((toned-0.5)*contrast+0.5,0.0,1.0);
}
// Stage lights follow the PNG's aspect-fill coordinates, so resizing cannot
// make them slide across the scenery. Only their light responds to the audio.
float3 fxCyberBeams(float3 color,float2 pixel,float2 size,float2 imageSize,float time,float intensity,float4 audio,float4 motion,float haloBoost) {
    float enabled=step(0.5,motion.z);
    float level=max(audio.y,max(audio.z,audio.w));
    float beat=clamp(motion.x,0.0,1.0);
    if(enabled<0.5 || max(level,beat)<0.001) return color;
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 aspect=float2(imageSize.x/imageSize.y,1.0);
    float2 source=((pixel-size*0.5)/scale/imageSize+0.5)*aspect;
    float aa=0.65/(scale*imageSize.y);
    float3 light=float3(0.0,0.0,0.0);
    for(int i=0;i<14;i++) {
        // Uneven, crossing diagonals sampled from the source stage, not a radial fan.
        float2 start=float2(0.00,0.54), end=float2(0.30,0.78);
        float3 tint=float3(0.30,0.12,1.0);
        if(i==1) { start=float2(0.00,0.71); end=float2(0.31,0.97); tint=float3(0.12,1.0,0.30); }
        if(i==2) { start=float2(0.02,0.98); end=float2(0.24,0.42); tint=float3(0.85,0.09,0.65); }
        if(i==3) { start=float2(0.24,0.77); end=float2(0.43,0.44); tint=float3(0.08,0.63,1.0); }
        if(i==4) { start=float2(0.07,0.00); end=float2(0.40,0.67); tint=float3(0.10,1.0,0.46); }
        if(i==5) { start=float2(0.52,0.65); end=float2(0.81,0.00); tint=float3(0.77,0.08,1.0); }
        if(i==6) { start=float2(0.63,0.31); end=float2(0.70,0.00); tint=float3(0.45,0.10,1.0); }
        if(i==7) { start=float2(0.61,0.56); end=float2(0.86,0.03); tint=float3(0.12,1.0,0.48); }
        if(i==8) { start=float2(0.72,0.69); end=float2(1.00,0.53); tint=float3(0.92,0.10,0.62); }
        if(i==9) { start=float2(0.65,0.97); end=float2(1.00,0.71); tint=float3(0.10,1.0,0.42); }
        // Central diagonals survive the narrow source crop on phones.
        if(i==10) { start=float2(0.28,0.10); end=float2(0.62,0.76); tint=float3(0.08,0.65,1.0); }
        if(i==11) { start=float2(0.75,0.09); end=float2(0.40,0.80); tint=float3(0.10,1.0,0.42); }
        if(i==12) { start=float2(0.49,0.55); end=float2(0.60,0.02); tint=float3(0.30,0.22,1.0); }
        if(i==13) { start=float2(0.44,0.98); end=float2(0.62,0.38); tint=float3(0.85,0.10,0.65); }
        start*=aspect; end*=aspect;
        float2 segment=end-start;
        float along=dot(source-start,segment)/dot(segment,segment);
        if(along<=0.0 || along>=1.0) continue;
        float2 normal=float2(-segment.y,segment.x)/length(segment);
        float offset=dot(source-start-segment*along,normal);
        // Reject most fragments before evaluating the fine irregularity and glow.
        if(abs(offset)>0.052) continue;
        float seed=float(i)*2.173;
        float bend=sin(along*19.0+seed)*0.00065+sin(along*53.0-seed)*0.00030;
        float distance=abs(offset-bend);
        float width=0.0048+0.0021*(0.5+0.5*sin(along*28.0+seed));
        float core=exp(-distance*distance/(width*width+aa*aa));
        float haze=exp(-distance/0.0095)*0.30;
        float ends=smoothstep(0.0,0.08,along)*(1.0-smoothstep(0.88,1.0,along));
        float broken=0.45+0.55*pow(0.5+0.5*sin(along*36.0+seed),2.0);
        float glint=0.85+0.15*sin(along*11.0-time*1.1+seed);
        float band=audio.y;
        if(i==0 || i==3 || i==6 || i==9) band=audio.w;
        else if(i==2 || i==5 || i==8) band=audio.z;
        float normalized=clamp(band/1.35,0.0,1.0);
        float body=smoothstep(0.02,0.65,normalized);
        float accent=smoothstep(0.16,0.70,normalized);
        // A restrained sustained light leaves enough headroom for a clear beat flash.
        float hit=beat*beat*beat;
        float pulse=clamp(lerp(0.18,0.27,haloBoost)*body
                         +lerp(0.22,0.30,haloBoost)*accent
                         +lerp(0.90,1.00,haloBoost)*hit,0.0,1.0);
        light+=tint*(core+haze)*ends*broken*glint*pulse;
    }
    // Bound the added light independently of sensitivity and beam intersections.
    // Screen blending lets beams cross the scenery, filaments and meter without opaque coverage.
    float peak=max(light.x,max(light.y,light.z));
    light*=lerp(0.62,0.92,haloBoost)/(0.45+peak);
    light*=0.65+0.35*clamp(intensity/1.8,0.0,1.0);
    return 1.0-(1.0-color)*(1.0-light);
}
#define FX_CENTER_SPECTRUM 0
float fxHash(float2 p) {
    return frac(sin(dot(p,float2(127.1,311.7)))*43758.5453);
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

// Fine waveform: 256 FFT bands, drawn as a continuous contour in the upper
// part of the viewport. Frequency runs from bottom to top.
float2 fxSpectrumPosition(float2 pixel,float2 size) {
    float centerY=size.y*(FX_PIXEL_Y_DOWN!=0?0.30:0.70);
    float2 p=(pixel-float2(size.x*0.5,centerY))/min(size.x,size.y);
    return float2(FX_PIXEL_Y_DOWN!=0?-p.y:p.y,p.x);
}
int fxSpectrumIndex(float2 pixel,float2 size) {
    return int(clamp(floor((fxSpectrumPosition(pixel,size).x+0.17)/0.34*256.0),0.0,255.0));
}
float3 fxSpectrumOverlay(float3 color,float2 pixel,float2 size,float2 levels) {
    float m=min(size.x,size.y);
    float2 p=fxSpectrumPosition(pixel,size);
    if(abs(p.x)>0.17 || abs(p.y)>0.075) return color;
    float coordinate=(p.x+0.17)/0.34*256.0;
    float level=lerp(levels.x,levels.y,frac(coordinate));
    // Gentle frequency equalization, independent from the panel meter and ring scatter.
    // Do not normalize each frame to its loudest bin: sustained bass must retain headroom.
    float frequencyPosition=clamp(coordinate/256.0,0.0,1.0);
    float equalizer=lerp(0.62,0.78,smoothstep(0.17,0.55,frequencyPosition));
    equalizer=lerp(equalizer,0.92,smoothstep(0.65,0.90,frequencyPosition));
    float signal=smoothstep(0.035,0.98,clamp(level,0.0,1.0)*equalizer*0.94);
    float response=pow(signal,1.35);
    float edge=1.0-smoothstep(0.145,0.17,abs(p.x));
    float height=0.0004+0.072*response*edge;
    float vertical=abs(p.y)/max(height,0.0001);
    float coverage=1.0-smoothstep(height-0.65/m,height+0.65/m,abs(p.y));
    // Use the same flowing rainbow and luminance balance as the three ring contours.
    float3 palette=fxPalette(frequencyPosition+0.04);
    palette*=palette;
    float luminance=dot(palette,float3(0.2126,0.7152,0.0722));
    palette*=0.72/max(luminance,0.001);
    float3 waveform=fxFinish(palette*(1.0-0.3*smoothstep(0.25,1.0,vertical)));
    float alpha=coverage*(0.7+response*0.25);
    return lerp(color,waveform,alpha);
}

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

float4 PSMain(VertexOut v) : SV_TARGET {
 float2 p=v.position.xy-resolution*0.5;
 float index=frac(atan2(p.y,p.x)/6.2831853+0.5)*32.0;
 int lo=int(floor(index));
 float band=lerp(spectrum[lo],spectrum[(lo+1)%32],frac(index));
 float4 ringMotion=motion;ringMotion.w=band;
 float2 effectPixel=v.position.xy;
 float2 effectSize=resolution;
 float3 color=renderEffect(effectPixel,effectSize,time,intensity,audio,ringMotion);

 if(background.x>0.5) {
  float2 imageSize=float2(bgPixels[0],bgPixels[1]);
  float3 background=fxBackgroundColor(v.position.xy,resolution,imageSize);
  color=fxOverBackground(color,background);
 }

 if(motion.z>0.5 && FX_CENTER_SPECTRUM!=0) {
  int fineIndex=fxSpectrumIndex(v.position.xy,resolution);
  float2 fineLevels=float2(spectrum[32+fineIndex],spectrum[32+min(fineIndex+1,255)]);
  color=fxSpectrumOverlay(color,v.position.xy,resolution,fineLevels);
 }

 return float4(color,1);
}
)LUMA";
static const char kEffectSource2[] = R"LUMA(#define FX_PIXEL_Y_DOWN 1
cbuffer Params : register(b0) { float2 resolution; float time; float intensity; float4 audio; float4 motion; float4 background; };
StructuredBuffer<uint> bgPixels : register(t0);
StructuredBuffer<float> spectrum : register(t1);
struct VertexOut { float4 position : SV_POSITION; };
VertexOut VSMain(uint id : SV_VertexID) {
 float2 p[3]={float2(-1,-1),float2(-1,3),float2(3,-1)};
 VertexOut o; o.position=float4(p[id],0,1); return o;
}
float3 fxBackgroundPixel(int x,int y) {
 uint rgba=bgPixels[2+y*bgPixels[0]+x];
 return float3(float(rgba&255u),float((rgba>>8)&255u),float((rgba>>16)&255u))/255.0;
}
// Center-cropped aspect fill, sampled from the same lossless PNG pixels on every platform.
float3 fxBackgroundColor(float2 pixel, float2 size, float2 imageSize) {
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 source=clamp((pixel-size*0.5)/scale+imageSize*0.5-0.5,float2(0.0,0.0),imageSize-1.0);
    float2 low=floor(source);
    float2 high=min(low+1.0,imageSize-1.0);
    float2 blend=frac(source);
    float3 top=lerp(fxBackgroundPixel(int(low.x),int(low.y)),fxBackgroundPixel(int(high.x),int(low.y)),blend.x);
    float3 bottom=lerp(fxBackgroundPixel(int(low.x),int(high.y)),fxBackgroundPixel(int(high.x),int(high.y)),blend.x);
    return lerp(top,bottom,blend.y);
}
float3 fxOverBackground(float3 effect, float3 background) {
    // Screen blending leaves the original image visible through black regions and preserves bright ring lines.
    return 1.0-(1.0-effect)*(1.0-background);
}
// Audio drives a live grade of the shared photograph instead of swapping images.
float3 fxCyberBackgroundStyle(float3 center, float3 soft, float4 audio, float4 motion) {
    float level=max(max(audio.x,audio.y),max(audio.z,audio.w));
    float energy=clamp(max(level/1.35,motion.x*0.9),0.0,1.0)*step(0.5,motion.z);
    float beat=clamp(motion.x,0.0,1.0);
    float3 color=lerp(center,soft,0.55*energy);
    float y=dot(color,float3(0.299,0.587,0.114));
    float i=dot(color,float3(0.596,-0.274,-0.322));
    float q=dot(color,float3(0.211,-0.523,0.312));
    float angle=energy*0.72+beat*0.10;
    float si=i*cos(angle)-q*sin(angle);
    float sq=i*sin(angle)+q*cos(angle);
    float3 toned=float3(y+0.956*si+0.621*sq,y-0.272*si-0.647*sq,y-1.106*si+1.703*sq);
    float saturation=1.0+0.42*energy;
    toned=y+(toned-y)*saturation;
    float contrast=1.0+0.28*energy+0.12*beat;
    return clamp((toned-0.5)*contrast+0.5,0.0,1.0);
}
// Stage lights follow the PNG's aspect-fill coordinates, so resizing cannot
// make them slide across the scenery. Only their light responds to the audio.
float3 fxCyberBeams(float3 color,float2 pixel,float2 size,float2 imageSize,float time,float intensity,float4 audio,float4 motion,float haloBoost) {
    float enabled=step(0.5,motion.z);
    float level=max(audio.y,max(audio.z,audio.w));
    float beat=clamp(motion.x,0.0,1.0);
    if(enabled<0.5 || max(level,beat)<0.001) return color;
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 aspect=float2(imageSize.x/imageSize.y,1.0);
    float2 source=((pixel-size*0.5)/scale/imageSize+0.5)*aspect;
    float aa=0.65/(scale*imageSize.y);
    float3 light=float3(0.0,0.0,0.0);
    for(int i=0;i<14;i++) {
        // Uneven, crossing diagonals sampled from the source stage, not a radial fan.
        float2 start=float2(0.00,0.54), end=float2(0.30,0.78);
        float3 tint=float3(0.30,0.12,1.0);
        if(i==1) { start=float2(0.00,0.71); end=float2(0.31,0.97); tint=float3(0.12,1.0,0.30); }
        if(i==2) { start=float2(0.02,0.98); end=float2(0.24,0.42); tint=float3(0.85,0.09,0.65); }
        if(i==3) { start=float2(0.24,0.77); end=float2(0.43,0.44); tint=float3(0.08,0.63,1.0); }
        if(i==4) { start=float2(0.07,0.00); end=float2(0.40,0.67); tint=float3(0.10,1.0,0.46); }
        if(i==5) { start=float2(0.52,0.65); end=float2(0.81,0.00); tint=float3(0.77,0.08,1.0); }
        if(i==6) { start=float2(0.63,0.31); end=float2(0.70,0.00); tint=float3(0.45,0.10,1.0); }
        if(i==7) { start=float2(0.61,0.56); end=float2(0.86,0.03); tint=float3(0.12,1.0,0.48); }
        if(i==8) { start=float2(0.72,0.69); end=float2(1.00,0.53); tint=float3(0.92,0.10,0.62); }
        if(i==9) { start=float2(0.65,0.97); end=float2(1.00,0.71); tint=float3(0.10,1.0,0.42); }
        // Central diagonals survive the narrow source crop on phones.
        if(i==10) { start=float2(0.28,0.10); end=float2(0.62,0.76); tint=float3(0.08,0.65,1.0); }
        if(i==11) { start=float2(0.75,0.09); end=float2(0.40,0.80); tint=float3(0.10,1.0,0.42); }
        if(i==12) { start=float2(0.49,0.55); end=float2(0.60,0.02); tint=float3(0.30,0.22,1.0); }
        if(i==13) { start=float2(0.44,0.98); end=float2(0.62,0.38); tint=float3(0.85,0.10,0.65); }
        start*=aspect; end*=aspect;
        float2 segment=end-start;
        float along=dot(source-start,segment)/dot(segment,segment);
        if(along<=0.0 || along>=1.0) continue;
        float2 normal=float2(-segment.y,segment.x)/length(segment);
        float offset=dot(source-start-segment*along,normal);
        // Reject most fragments before evaluating the fine irregularity and glow.
        if(abs(offset)>0.052) continue;
        float seed=float(i)*2.173;
        float bend=sin(along*19.0+seed)*0.00065+sin(along*53.0-seed)*0.00030;
        float distance=abs(offset-bend);
        float width=0.0048+0.0021*(0.5+0.5*sin(along*28.0+seed));
        float core=exp(-distance*distance/(width*width+aa*aa));
        float haze=exp(-distance/0.0095)*0.30;
        float ends=smoothstep(0.0,0.08,along)*(1.0-smoothstep(0.88,1.0,along));
        float broken=0.45+0.55*pow(0.5+0.5*sin(along*36.0+seed),2.0);
        float glint=0.85+0.15*sin(along*11.0-time*1.1+seed);
        float band=audio.y;
        if(i==0 || i==3 || i==6 || i==9) band=audio.w;
        else if(i==2 || i==5 || i==8) band=audio.z;
        float normalized=clamp(band/1.35,0.0,1.0);
        float body=smoothstep(0.02,0.65,normalized);
        float accent=smoothstep(0.16,0.70,normalized);
        // A restrained sustained light leaves enough headroom for a clear beat flash.
        float hit=beat*beat*beat;
        float pulse=clamp(lerp(0.18,0.27,haloBoost)*body
                         +lerp(0.22,0.30,haloBoost)*accent
                         +lerp(0.90,1.00,haloBoost)*hit,0.0,1.0);
        light+=tint*(core+haze)*ends*broken*glint*pulse;
    }
    // Bound the added light independently of sensitivity and beam intersections.
    // Screen blending lets beams cross the scenery, filaments and meter without opaque coverage.
    float peak=max(light.x,max(light.y,light.z));
    light*=lerp(0.62,0.92,haloBoost)/(0.45+peak);
    light*=0.65+0.35*clamp(intensity/1.8,0.0,1.0);
    return 1.0-(1.0-color)*(1.0-light);
}
#define FX_CENTER_SPECTRUM 1
float fxHash(float2 p) {
    return frac(sin(dot(p,float2(127.1,311.7)))*43758.5453);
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

// Fine waveform: 256 FFT bands, drawn as a continuous contour in the upper
// part of the viewport. Frequency runs from bottom to top.
float2 fxSpectrumPosition(float2 pixel,float2 size) {
    float centerY=size.y*(FX_PIXEL_Y_DOWN!=0?0.30:0.70);
    float2 p=(pixel-float2(size.x*0.5,centerY))/min(size.x,size.y);
    return float2(FX_PIXEL_Y_DOWN!=0?-p.y:p.y,p.x);
}
int fxSpectrumIndex(float2 pixel,float2 size) {
    return int(clamp(floor((fxSpectrumPosition(pixel,size).x+0.17)/0.34*256.0),0.0,255.0));
}
float3 fxSpectrumOverlay(float3 color,float2 pixel,float2 size,float2 levels) {
    float m=min(size.x,size.y);
    float2 p=fxSpectrumPosition(pixel,size);
    if(abs(p.x)>0.17 || abs(p.y)>0.075) return color;
    float coordinate=(p.x+0.17)/0.34*256.0;
    float level=lerp(levels.x,levels.y,frac(coordinate));
    // Gentle frequency equalization, independent from the panel meter and ring scatter.
    // Do not normalize each frame to its loudest bin: sustained bass must retain headroom.
    float frequencyPosition=clamp(coordinate/256.0,0.0,1.0);
    float equalizer=lerp(0.62,0.78,smoothstep(0.17,0.55,frequencyPosition));
    equalizer=lerp(equalizer,0.92,smoothstep(0.65,0.90,frequencyPosition));
    float signal=smoothstep(0.035,0.98,clamp(level,0.0,1.0)*equalizer*0.94);
    float response=pow(signal,1.35);
    float edge=1.0-smoothstep(0.145,0.17,abs(p.x));
    float height=0.0004+0.072*response*edge;
    float vertical=abs(p.y)/max(height,0.0001);
    float coverage=1.0-smoothstep(height-0.65/m,height+0.65/m,abs(p.y));
    // Use the same flowing rainbow and luminance balance as the three ring contours.
    float3 palette=fxPalette(frequencyPosition+0.04);
    palette*=palette;
    float luminance=dot(palette,float3(0.2126,0.7152,0.0722));
    palette*=0.72/max(luminance,0.001);
    float3 waveform=fxFinish(palette*(1.0-0.3*smoothstep(0.25,1.0,vertical)));
    float alpha=coverage*(0.7+response*0.25);
    return lerp(color,waveform,alpha);
}

// Source-image coordinates keep the floating ring registered to the guitarist
// under the same aspect-fill crop as the stage, including portrait viewports.
float2 fxHalo3DPosition(float2 pixel,float2 size,float2 imageSize) {
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 source=(pixel-size*0.5)/scale+imageSize*0.5;
    float2 anchor=imageSize*float2(0.5,0.785);
    float sceneSize=scale*imageSize.y;
    return (source-anchor)*scale+float2(sceneSize*0.5,sceneSize*0.5);
}

// A small silhouette profile covers only the rear arc at the person's waist.
// It is evaluated in source-image coordinates, never stretched screen space.
float fxHalo3DVisibility(float2 pixel,float2 size,float2 imageSize,float backgroundVisible) {
    if(backgroundVisible<0.5) return 1.0;
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 uv=((pixel-size*0.5)/scale+imageSize*0.5)/imageSize;
    float rear=1.0-smoothstep(0.783,0.787,uv.y);
    float left=lerp(0.475,0.471,smoothstep(0.737,0.775,uv.y));
    float right=lerp(0.519,0.523,smoothstep(0.737,0.780,uv.y));
    float aa=0.75/(imageSize.x*scale);
    float body=smoothstep(left-aa,left+aa,uv.x)*(1.0-smoothstep(right-aa,right+aa,uv.x));
    body*=smoothstep(0.724,0.737,uv.y)*(1.0-smoothstep(0.800,0.815,uv.y));
    return 1.0-body*rear;
}

float3 renderEffect(float2 pixel,float2 size,float time,float intensity,float4 audio,float4 motion) {
    float m=min(size.x,size.y);
    float2 p=(pixel-size*0.5)/m;
    // Invert a pinhole projection for each slowly precessing ring. A second
    // harmonic lifts alternating quarters, so the contour undulates like an
    // unstable spinning top while remaining a closed loop around the player.
    float perspective=0.70;
    if(abs(p.x)>0.90 || abs(p.y)>0.40) return float3(0.0,0.0,0.0);
    float t=time;
    float aa=0.75/m;
    float3 col=float3(0.0,0.0,0.0);
    float3 scatter=float3(0.0,0.0,0.0);
    float centerRadius=1.0;

    for(int i=0;i<3;i++) {
        float f=float(i);
        float band=audio.y;
        if(i==1) band=audio.z;
        else if(i==2) band=audio.w;
        band=clamp(band,0.0,1.35)/1.35;
        float drive=smoothstep(0.06,0.96,band);
        float pulse=drive*0.88+pow(clamp(motion.x,0.0,1.0),3.0)*0.12;

        float phaseOffset=f*2.0943951;
        float tilt=0.125+0.045*sin(t*0.65+f*0.62);
        float sideTilt=0.095*sin(t*0.82+0.45+f*0.37);
        float q=p.y-sideTilt*p.x;
        float denominator=tilt+perspective*q;
        float z=clamp(q/denominator,-0.62,0.62);
        // The shallow wave keeps this projection single-valued. Fixed-point
        // steps recover the raised/lowered world-space contour.
        // Limit the solve to the ring's world-space neighborhood so rays near
        // the horizon cannot fold back into a false distant arc.
        float height=0.0;
        for(int step=0;step<5;step++) {
            float wStep=1.0-perspective*z;
            float angle=atan2(-z,p.x*wStep);
            height=(0.0045+0.0007*sin(t*0.66+f))*sin(2.0*angle-t*0.90+phaseOffset);
            z=clamp((q-height)/denominator,-0.62,0.62);
        }
        float depthFade=1.0-smoothstep(0.46,0.60,abs((q-height)/denominator));
        if(depthFade<=0.0) continue;
        float w=1.0-perspective*z;
        float2 plane=float2(p.x*w,-z);
        float r=length(plane);
        centerRadius=min(centerRadius,r);
        float a=atan2(plane.y,plane.x);
        // Account for both pitch and side tilt when turning world-space
        // radial width into a thin, antialiased line on screen.
        float dzdy=w*w/tilt;
        float dzdx=-sideTilt*dzdy;
        float2 radialGradient=float2(
            (plane.x*(w-p.x*perspective*dzdx)+z*dzdx)/max(r,0.0001),
            (plane.x*(-p.x*perspective*dzdy)+z*dzdy)/max(r,0.0001));
        float distanceScale=1.0/max(length(radialGradient),0.0001);
        float projectedScale=1.0/w;
        float rotationSpeed=0.044;
        if(i==1) rotationSpeed=0.064;
        else if(i==2) rotationSpeed=0.032;
        float ringAngle=a+t*rotationSpeed;
        float idleWave=(0.0084+0.0014*sin(t*1.25+phaseOffset))*sin(ringAngle*3.0+phaseOffset)
                      +(0.0056+0.0010*sin(t*0.92-phaseOffset))*sin(ringAngle*7.0+phaseOffset*1.7)
                      +(0.0036+0.0006*sin(t*1.48+phaseOffset))*sin(ringAngle*11.0-phaseOffset*0.6);
        float figureEight=0.014*sin(2.0*a+t*0.70+phaseOffset);
        float radialOffset=r-0.244-idleWave-figureEight;
        if(abs(radialOffset)>0.28) continue;
        float d=abs(radialOffset)*distanceScale;

        float huePhase=ringAngle/6.2831853+0.065*sin(ringAngle*3.0)+f*0.055;
        float3 color=fxPalette(huePhase+0.04);
        color=color*color;
        float luminance=dot(color,float3(0.2126,0.7152,0.0722));
        color*=0.72/max(luminance,0.001);

        float core=exp(-pow(d/(0.00040*projectedScale+aa*0.6),2.0));
        float filament=exp(-d/(0.0008*projectedScale+aa*0.65));
        float tightGlow=exp(-d/(0.0034*projectedScale));
        float energy=intensity*(0.94+0.06*(0.5+0.5*sin(t*1.05)));
        // Match the life ring's scattered light in world space: it follows
        // the same perspective plane and remains narrow at the distant edge.
        float scatterWidth=(0.001+0.060*pulse)*distanceScale;
        if(radialOffset<0.0) scatterWidth*=0.5;
        float scatterFade=1.0-smoothstep(0.20,0.28,abs(radialOffset));
        float scatteredGlow=exp(-d/max(scatterWidth,0.00001))*scatterFade*1.5*pow(pulse,1.15);
        col+=color*(core*1.65+filament*1.10+tightGlow*0.18)*energy*depthFade;
        scatter+=color*scatteredGlow*energy*depthFade*smoothstep(0.06,0.13,r);
    }

    float boundsFade=(1.0-smoothstep(0.76,0.90,abs(p.x)))
                    *(1.0-smoothstep(0.30,0.40,abs(p.y)));
    col*=smoothstep(0.190,0.207,centerRadius)*boundsFade;
    float scatterPeak=max(scatter.x,max(scatter.y,scatter.z));
    scatter*=0.65/(0.65+scatterPeak);
    col+=scatter*boundsFade;
    float3 outputColor=pow(1.0-exp(-max(col,float3(0.0,0.0,0.0))),float3(0.4545,0.4545,0.4545));
    float2 pixelCell=floor(pixel);
    float noise=fxHash(pixelCell+float2(17.0,31.0))-fxHash(pixelCell+float2(113.0,71.0));
    float luminance=dot(outputColor,float3(0.2126,0.7152,0.0722));
    float ditherStrength=smoothstep(0.006,0.12,luminance);
    return clamp(outputColor+noise*(ditherStrength/255.0),0.0,1.0);
}

float4 PSMain(VertexOut v) : SV_TARGET {
 float2 p=v.position.xy-resolution*0.5;
 float index=frac(atan2(p.y,p.x)/6.2831853+0.5)*32.0;
 int lo=int(floor(index));
 float band=lerp(spectrum[lo],spectrum[(lo+1)%32],frac(index));
 float4 ringMotion=motion;ringMotion.w=band;
 float2 effectPixel=v.position.xy;
 float2 effectSize=resolution;
 effectPixel=fxHalo3DPosition(v.position.xy,resolution,float2(bgPixels[0],bgPixels[1]));
 float haloSize=max(resolution.x/float(bgPixels[0]),resolution.y/float(bgPixels[1]))*float(bgPixels[1]);
 effectSize=float2(haloSize,haloSize);
 float3 color=renderEffect(effectPixel,effectSize,time,intensity,audio,ringMotion);
 color*=fxHalo3DVisibility(v.position.xy,resolution,float2(bgPixels[0],bgPixels[1]),background.x);

 if(background.x>0.5) {
  float2 imageSize=float2(bgPixels[0],bgPixels[1]);
  float3 background=fxBackgroundColor(v.position.xy,resolution,imageSize);
  color=fxOverBackground(color,background);
 }

 if(motion.z>0.5 && FX_CENTER_SPECTRUM!=0) {
  int fineIndex=fxSpectrumIndex(v.position.xy,resolution);
  float2 fineLevels=float2(spectrum[32+fineIndex],spectrum[32+min(fineIndex+1,255)]);
  color=fxSpectrumOverlay(color,v.position.xy,resolution,fineLevels);
 }
 color=fxCyberBeams(color,v.position.xy,resolution,float2(bgPixels[0],bgPixels[1]),time,intensity,audio,motion,1.0);

 return float4(color,1);
}
)LUMA";
static const char kEffectSource3[] = R"LUMA(#define FX_PIXEL_Y_DOWN 1
cbuffer Params : register(b0) { float2 resolution; float time; float intensity; float4 audio; float4 motion; float4 background; };
StructuredBuffer<uint> bgPixels : register(t0);
StructuredBuffer<float> spectrum : register(t1);
struct VertexOut { float4 position : SV_POSITION; };
VertexOut VSMain(uint id : SV_VertexID) {
 float2 p[3]={float2(-1,-1),float2(-1,3),float2(3,-1)};
 VertexOut o; o.position=float4(p[id],0,1); return o;
}
float3 fxBackgroundPixel(int x,int y) {
 uint rgba=bgPixels[2+y*bgPixels[0]+x];
 return float3(float(rgba&255u),float((rgba>>8)&255u),float((rgba>>16)&255u))/255.0;
}
// Center-cropped aspect fill, sampled from the same lossless PNG pixels on every platform.
float3 fxBackgroundColor(float2 pixel, float2 size, float2 imageSize) {
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 source=clamp((pixel-size*0.5)/scale+imageSize*0.5-0.5,float2(0.0,0.0),imageSize-1.0);
    float2 low=floor(source);
    float2 high=min(low+1.0,imageSize-1.0);
    float2 blend=frac(source);
    float3 top=lerp(fxBackgroundPixel(int(low.x),int(low.y)),fxBackgroundPixel(int(high.x),int(low.y)),blend.x);
    float3 bottom=lerp(fxBackgroundPixel(int(low.x),int(high.y)),fxBackgroundPixel(int(high.x),int(high.y)),blend.x);
    return lerp(top,bottom,blend.y);
}
float3 fxOverBackground(float3 effect, float3 background) {
    // Screen blending leaves the original image visible through black regions and preserves bright ring lines.
    return 1.0-(1.0-effect)*(1.0-background);
}
// Audio drives a live grade of the shared photograph instead of swapping images.
float3 fxCyberBackgroundStyle(float3 center, float3 soft, float4 audio, float4 motion) {
    float level=max(max(audio.x,audio.y),max(audio.z,audio.w));
    float energy=clamp(max(level/1.35,motion.x*0.9),0.0,1.0)*step(0.5,motion.z);
    float beat=clamp(motion.x,0.0,1.0);
    float3 color=lerp(center,soft,0.55*energy);
    float y=dot(color,float3(0.299,0.587,0.114));
    float i=dot(color,float3(0.596,-0.274,-0.322));
    float q=dot(color,float3(0.211,-0.523,0.312));
    float angle=energy*0.72+beat*0.10;
    float si=i*cos(angle)-q*sin(angle);
    float sq=i*sin(angle)+q*cos(angle);
    float3 toned=float3(y+0.956*si+0.621*sq,y-0.272*si-0.647*sq,y-1.106*si+1.703*sq);
    float saturation=1.0+0.42*energy;
    toned=y+(toned-y)*saturation;
    float contrast=1.0+0.28*energy+0.12*beat;
    return clamp((toned-0.5)*contrast+0.5,0.0,1.0);
}
// Stage lights follow the PNG's aspect-fill coordinates, so resizing cannot
// make them slide across the scenery. Only their light responds to the audio.
float3 fxCyberBeams(float3 color,float2 pixel,float2 size,float2 imageSize,float time,float intensity,float4 audio,float4 motion,float haloBoost) {
    float enabled=step(0.5,motion.z);
    float level=max(audio.y,max(audio.z,audio.w));
    float beat=clamp(motion.x,0.0,1.0);
    if(enabled<0.5 || max(level,beat)<0.001) return color;
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 aspect=float2(imageSize.x/imageSize.y,1.0);
    float2 source=((pixel-size*0.5)/scale/imageSize+0.5)*aspect;
    float aa=0.65/(scale*imageSize.y);
    float3 light=float3(0.0,0.0,0.0);
    for(int i=0;i<14;i++) {
        // Uneven, crossing diagonals sampled from the source stage, not a radial fan.
        float2 start=float2(0.00,0.54), end=float2(0.30,0.78);
        float3 tint=float3(0.30,0.12,1.0);
        if(i==1) { start=float2(0.00,0.71); end=float2(0.31,0.97); tint=float3(0.12,1.0,0.30); }
        if(i==2) { start=float2(0.02,0.98); end=float2(0.24,0.42); tint=float3(0.85,0.09,0.65); }
        if(i==3) { start=float2(0.24,0.77); end=float2(0.43,0.44); tint=float3(0.08,0.63,1.0); }
        if(i==4) { start=float2(0.07,0.00); end=float2(0.40,0.67); tint=float3(0.10,1.0,0.46); }
        if(i==5) { start=float2(0.52,0.65); end=float2(0.81,0.00); tint=float3(0.77,0.08,1.0); }
        if(i==6) { start=float2(0.63,0.31); end=float2(0.70,0.00); tint=float3(0.45,0.10,1.0); }
        if(i==7) { start=float2(0.61,0.56); end=float2(0.86,0.03); tint=float3(0.12,1.0,0.48); }
        if(i==8) { start=float2(0.72,0.69); end=float2(1.00,0.53); tint=float3(0.92,0.10,0.62); }
        if(i==9) { start=float2(0.65,0.97); end=float2(1.00,0.71); tint=float3(0.10,1.0,0.42); }
        // Central diagonals survive the narrow source crop on phones.
        if(i==10) { start=float2(0.28,0.10); end=float2(0.62,0.76); tint=float3(0.08,0.65,1.0); }
        if(i==11) { start=float2(0.75,0.09); end=float2(0.40,0.80); tint=float3(0.10,1.0,0.42); }
        if(i==12) { start=float2(0.49,0.55); end=float2(0.60,0.02); tint=float3(0.30,0.22,1.0); }
        if(i==13) { start=float2(0.44,0.98); end=float2(0.62,0.38); tint=float3(0.85,0.10,0.65); }
        start*=aspect; end*=aspect;
        float2 segment=end-start;
        float along=dot(source-start,segment)/dot(segment,segment);
        if(along<=0.0 || along>=1.0) continue;
        float2 normal=float2(-segment.y,segment.x)/length(segment);
        float offset=dot(source-start-segment*along,normal);
        // Reject most fragments before evaluating the fine irregularity and glow.
        if(abs(offset)>0.052) continue;
        float seed=float(i)*2.173;
        float bend=sin(along*19.0+seed)*0.00065+sin(along*53.0-seed)*0.00030;
        float distance=abs(offset-bend);
        float width=0.0048+0.0021*(0.5+0.5*sin(along*28.0+seed));
        float core=exp(-distance*distance/(width*width+aa*aa));
        float haze=exp(-distance/0.0095)*0.30;
        float ends=smoothstep(0.0,0.08,along)*(1.0-smoothstep(0.88,1.0,along));
        float broken=0.45+0.55*pow(0.5+0.5*sin(along*36.0+seed),2.0);
        float glint=0.85+0.15*sin(along*11.0-time*1.1+seed);
        float band=audio.y;
        if(i==0 || i==3 || i==6 || i==9) band=audio.w;
        else if(i==2 || i==5 || i==8) band=audio.z;
        float normalized=clamp(band/1.35,0.0,1.0);
        float body=smoothstep(0.02,0.65,normalized);
        float accent=smoothstep(0.16,0.70,normalized);
        // A restrained sustained light leaves enough headroom for a clear beat flash.
        float hit=beat*beat*beat;
        float pulse=clamp(lerp(0.18,0.27,haloBoost)*body
                         +lerp(0.22,0.30,haloBoost)*accent
                         +lerp(0.90,1.00,haloBoost)*hit,0.0,1.0);
        light+=tint*(core+haze)*ends*broken*glint*pulse;
    }
    // Bound the added light independently of sensitivity and beam intersections.
    // Screen blending lets beams cross the scenery, filaments and meter without opaque coverage.
    float peak=max(light.x,max(light.y,light.z));
    light*=lerp(0.62,0.92,haloBoost)/(0.45+peak);
    light*=0.65+0.35*clamp(intensity/1.8,0.0,1.0);
    return 1.0-(1.0-color)*(1.0-light);
}
#define FX_CENTER_SPECTRUM 1
float fxHash(float2 p) {
    return frac(sin(dot(p,float2(127.1,311.7)))*43758.5453);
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

// Fine waveform: 256 FFT bands, drawn as a continuous contour in the upper
// part of the viewport. Frequency runs from bottom to top.
float2 fxSpectrumPosition(float2 pixel,float2 size) {
    float centerY=size.y*(FX_PIXEL_Y_DOWN!=0?0.30:0.70);
    float2 p=(pixel-float2(size.x*0.5,centerY))/min(size.x,size.y);
    return float2(FX_PIXEL_Y_DOWN!=0?-p.y:p.y,p.x);
}
int fxSpectrumIndex(float2 pixel,float2 size) {
    return int(clamp(floor((fxSpectrumPosition(pixel,size).x+0.17)/0.34*256.0),0.0,255.0));
}
float3 fxSpectrumOverlay(float3 color,float2 pixel,float2 size,float2 levels) {
    float m=min(size.x,size.y);
    float2 p=fxSpectrumPosition(pixel,size);
    if(abs(p.x)>0.17 || abs(p.y)>0.075) return color;
    float coordinate=(p.x+0.17)/0.34*256.0;
    float level=lerp(levels.x,levels.y,frac(coordinate));
    // Gentle frequency equalization, independent from the panel meter and ring scatter.
    // Do not normalize each frame to its loudest bin: sustained bass must retain headroom.
    float frequencyPosition=clamp(coordinate/256.0,0.0,1.0);
    float equalizer=lerp(0.62,0.78,smoothstep(0.17,0.55,frequencyPosition));
    equalizer=lerp(equalizer,0.92,smoothstep(0.65,0.90,frequencyPosition));
    float signal=smoothstep(0.035,0.98,clamp(level,0.0,1.0)*equalizer*0.94);
    float response=pow(signal,1.35);
    float edge=1.0-smoothstep(0.145,0.17,abs(p.x));
    float height=0.0004+0.072*response*edge;
    float vertical=abs(p.y)/max(height,0.0001);
    float coverage=1.0-smoothstep(height-0.65/m,height+0.65/m,abs(p.y));
    // Use the same flowing rainbow and luminance balance as the three ring contours.
    float3 palette=fxPalette(frequencyPosition+0.04);
    palette*=palette;
    float luminance=dot(palette,float3(0.2126,0.7152,0.0722));
    palette*=0.72/max(luminance,0.001);
    float3 waveform=fxFinish(palette*(1.0-0.3*smoothstep(0.25,1.0,vertical)));
    float alpha=coverage*(0.7+response*0.25);
    return lerp(color,waveform,alpha);
}

// Source-image coordinates keep the floating ring registered to the guitarist
// under the same aspect-fill crop as the stage, including portrait viewports.
float2 fxHalo3DPosition(float2 pixel,float2 size,float2 imageSize) {
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 source=(pixel-size*0.5)/scale+imageSize*0.5;
    float2 anchor=imageSize*float2(0.5,0.785);
    float sceneSize=scale*imageSize.y;
    return (source-anchor)*scale+float2(sceneSize*0.5,sceneSize*0.5);
}

// A small silhouette profile covers only the rear arc at the person's waist.
// It is evaluated in source-image coordinates, never stretched screen space.
float fxHalo3DVisibility(float2 pixel,float2 size,float2 imageSize,float backgroundVisible) {
    if(backgroundVisible<0.5) return 1.0;
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 uv=((pixel-size*0.5)/scale+imageSize*0.5)/imageSize;
    float rear=1.0-smoothstep(0.783,0.787,uv.y);
    float left=lerp(0.475,0.471,smoothstep(0.737,0.775,uv.y));
    float right=lerp(0.519,0.523,smoothstep(0.737,0.780,uv.y));
    float aa=0.75/(imageSize.x*scale);
    float body=smoothstep(left-aa,left+aa,uv.x)*(1.0-smoothstep(right-aa,right+aa,uv.x));
    body*=smoothstep(0.724,0.737,uv.y)*(1.0-smoothstep(0.800,0.815,uv.y));
    return 1.0-body*rear;
}

float3 renderEffect(float2 pixel,float2 size,float time,float intensity,float4 audio,float4 motion) {
    float m=min(size.x,size.y);
    float2 p=(pixel-size*0.5)/m;
    // Invert a pinhole projection for each slowly precessing ring. A second
    // harmonic lifts alternating quarters, so the contour undulates like an
    // unstable spinning top while remaining a closed loop around the player.
    float perspective=0.70;
    if(abs(p.x)>0.90 || abs(p.y)>0.40) return float3(0.0,0.0,0.0);
    float t=time;
    float aa=0.75/m;
    float3 col=float3(0.0,0.0,0.0);
    float3 scatter=float3(0.0,0.0,0.0);
    float centerRadius=1.0;

    for(int i=0;i<3;i++) {
        float f=float(i);
        float band=audio.y;
        if(i==1) band=audio.z;
        else if(i==2) band=audio.w;
        band=clamp(band,0.0,1.35)/1.35;
        float drive=smoothstep(0.06,0.96,band);
        float pulse=drive*0.88+pow(clamp(motion.x,0.0,1.0),3.0)*0.12;

        float phaseOffset=f*2.0943951;
        float tilt=0.125+0.045*sin(t*0.65+f*0.62);
        float sideTilt=0.095*sin(t*0.82+0.45+f*0.37);
        float q=p.y-sideTilt*p.x;
        float denominator=tilt+perspective*q;
        float z=clamp(q/denominator,-0.62,0.62);
        // The shallow wave keeps this projection single-valued. Fixed-point
        // steps recover the raised/lowered world-space contour.
        // Limit the solve to the ring's world-space neighborhood so rays near
        // the horizon cannot fold back into a false distant arc.
        float height=0.0;
        for(int step=0;step<5;step++) {
            float wStep=1.0-perspective*z;
            float angle=atan2(-z,p.x*wStep);
            height=(0.0045+0.0007*sin(t*0.66+f))*sin(2.0*angle-t*0.90+phaseOffset);
            z=clamp((q-height)/denominator,-0.62,0.62);
        }
        float depthFade=1.0-smoothstep(0.46,0.60,abs((q-height)/denominator));
        if(depthFade<=0.0) continue;
        float w=1.0-perspective*z;
        float2 plane=float2(p.x*w,-z);
        float r=length(plane);
        centerRadius=min(centerRadius,r);
        float a=atan2(plane.y,plane.x);
        // Account for both pitch and side tilt when turning world-space
        // radial width into a thin, antialiased line on screen.
        float dzdy=w*w/tilt;
        float dzdx=-sideTilt*dzdy;
        float2 radialGradient=float2(
            (plane.x*(w-p.x*perspective*dzdx)+z*dzdx)/max(r,0.0001),
            (plane.x*(-p.x*perspective*dzdy)+z*dzdy)/max(r,0.0001));
        float distanceScale=1.0/max(length(radialGradient),0.0001);
        float projectedScale=1.0/w;
        float rotationSpeed=0.044;
        if(i==1) rotationSpeed=0.064;
        else if(i==2) rotationSpeed=0.032;
        float ringAngle=a+t*rotationSpeed;
        float idleWave=(0.0084+0.0014*sin(t*1.25+phaseOffset))*sin(ringAngle*3.0+phaseOffset)
                      +(0.0056+0.0010*sin(t*0.92-phaseOffset))*sin(ringAngle*7.0+phaseOffset*1.7)
                      +(0.0036+0.0006*sin(t*1.48+phaseOffset))*sin(ringAngle*11.0-phaseOffset*0.6);
        float figureEight=0.014*sin(2.0*a+t*0.70+phaseOffset);
        float radialOffset=r-0.244-idleWave-figureEight;
        if(abs(radialOffset)>0.28) continue;
        float d=abs(radialOffset)*distanceScale;

        float huePhase=ringAngle/6.2831853+0.065*sin(ringAngle*3.0)+f*0.055;
        float3 color=fxPalette(huePhase+0.04);
        color=color*color;
        float luminance=dot(color,float3(0.2126,0.7152,0.0722));
        color*=0.72/max(luminance,0.001);

        float core=exp(-pow(d/(0.00040*projectedScale+aa*0.6),2.0));
        float filament=exp(-d/(0.0008*projectedScale+aa*0.65));
        float tightGlow=exp(-d/(0.0034*projectedScale));
        float energy=intensity*(0.94+0.06*(0.5+0.5*sin(t*1.05)));
        // Match the life ring's scattered light in world space: it follows
        // the same perspective plane and remains narrow at the distant edge.
        float scatterWidth=(0.001+0.060*pulse)*distanceScale;
        if(radialOffset<0.0) scatterWidth*=0.5;
        float scatterFade=1.0-smoothstep(0.20,0.28,abs(radialOffset));
        float scatteredGlow=exp(-d/max(scatterWidth,0.00001))*scatterFade*1.5*pow(pulse,1.15);
        col+=color*(core*1.65+filament*1.10+tightGlow*0.18)*energy*depthFade;
        scatter+=color*scatteredGlow*energy*depthFade*smoothstep(0.06,0.13,r);
    }

    float boundsFade=(1.0-smoothstep(0.76,0.90,abs(p.x)))
                    *(1.0-smoothstep(0.30,0.40,abs(p.y)));
    col*=smoothstep(0.190,0.207,centerRadius)*boundsFade;
    float scatterPeak=max(scatter.x,max(scatter.y,scatter.z));
    scatter*=0.65/(0.65+scatterPeak);
    col+=scatter*boundsFade;
    float3 outputColor=pow(1.0-exp(-max(col,float3(0.0,0.0,0.0))),float3(0.4545,0.4545,0.4545));
    float2 pixelCell=floor(pixel);
    float noise=fxHash(pixelCell+float2(17.0,31.0))-fxHash(pixelCell+float2(113.0,71.0));
    float luminance=dot(outputColor,float3(0.2126,0.7152,0.0722));
    float ditherStrength=smoothstep(0.006,0.12,luminance);
    return clamp(outputColor+noise*(ditherStrength/255.0),0.0,1.0);
}

float4 PSMain(VertexOut v) : SV_TARGET {
 float2 p=v.position.xy-resolution*0.5;
 float index=frac(atan2(p.y,p.x)/6.2831853+0.5)*32.0;
 int lo=int(floor(index));
 float band=lerp(spectrum[lo],spectrum[(lo+1)%32],frac(index));
 float4 ringMotion=motion;ringMotion.w=band;
 float2 effectPixel=v.position.xy;
 float2 effectSize=resolution;
 effectPixel=fxHalo3DPosition(v.position.xy,resolution,float2(bgPixels[0],bgPixels[1]));
 float haloSize=max(resolution.x/float(bgPixels[0]),resolution.y/float(bgPixels[1]))*float(bgPixels[1]);
 effectSize=float2(haloSize,haloSize);
 float3 color=renderEffect(effectPixel,effectSize,time,intensity,audio,ringMotion);
 color*=fxHalo3DVisibility(v.position.xy,resolution,float2(bgPixels[0],bgPixels[1]),background.x);

 if(background.x>0.5) {
  float2 imageSize=float2(bgPixels[0],bgPixels[1]);
  float3 background=fxBackgroundColor(v.position.xy,resolution,imageSize);
  float level=max(max(audio.x,audio.y),max(audio.z,audio.w));
  float spread=1.0+18.0*clamp(max(level/1.35,motion.x*0.9),0.0,1.0)*step(0.5,motion.z);
  float3 soft=(fxBackgroundColor(v.position.xy+float2(spread,0),resolution,imageSize)+fxBackgroundColor(v.position.xy-float2(spread,0),resolution,imageSize)+fxBackgroundColor(v.position.xy+float2(0,spread),resolution,imageSize)+fxBackgroundColor(v.position.xy-float2(0,spread),resolution,imageSize))*0.25;
  background=fxCyberBackgroundStyle(background,soft,audio,motion);
  color=fxOverBackground(color,background);
 }

 if(motion.z>0.5 && FX_CENTER_SPECTRUM!=0) {
  int fineIndex=fxSpectrumIndex(v.position.xy,resolution);
  float2 fineLevels=float2(spectrum[32+fineIndex],spectrum[32+min(fineIndex+1,255)]);
  color=fxSpectrumOverlay(color,v.position.xy,resolution,fineLevels);
 }
 color=fxCyberBeams(color,v.position.xy,resolution,float2(bgPixels[0],bgPixels[1]),time,intensity,audio,motion,1.0);

 return float4(color,1);
}
)LUMA";
static const std::array<EffectDefinition, 4> kEffects = {{
    {"breathing-ring", L"生命光环", L"三环交织旋转，散光随音乐收放", kEffectSource0, sizeof(kEffectSource0)-1},
    {"aurora", L"极光流带", L"让极光，在指尖缓缓流淌", kEffectSource1, sizeof(kEffectSource1)-1},
    {"halo-3d", L"3D光环", L"三环呈8字波浪起伏，像陀螺般倾转环绕人物，光束随音乐闪耀", kEffectSource2, sizeof(kEffectSource2)-1},
    {"cyber", L"赛博", L"3D光环与五档随音乐变化的赛博舞台", kEffectSource3, sizeof(kEffectSource3)-1},
}};
