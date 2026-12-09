#version 450
#define FX_PIXEL_Y_DOWN 0
layout(push_constant) uniform Params { vec2 resolution; float time; float intensity; vec4 audio; vec4 motion; vec4 background; } u;
layout(set=0,binding=0,std430) readonly buffer BackgroundPixels { uint bgPixels[]; };
layout(set=0,binding=1,std430) readonly buffer SpectrumValues { float spectrum[]; };
layout(location=0) out vec4 outColor;
vec3 fxBackgroundPixel(int x,int y) {
 uint rgba=bgPixels[2+y*bgPixels[0]+x];
 return vec3(float(rgba&255u),float((rgba>>8)&255u),float((rgba>>16)&255u))/255.0;
}
// Center-cropped aspect fill, sampled from the same lossless PNG pixels on every platform.
vec3 fxBackgroundColor(vec2 pixel, vec2 size, vec2 imageSize) {
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    vec2 source=clamp((pixel-size*0.5)/scale+imageSize*0.5-0.5,vec2(0.0,0.0),imageSize-1.0);
    vec2 low=floor(source);
    vec2 high=min(low+1.0,imageSize-1.0);
    vec2 blend=fract(source);
    vec3 top=mix(fxBackgroundPixel(int(low.x),int(low.y)),fxBackgroundPixel(int(high.x),int(low.y)),blend.x);
    vec3 bottom=mix(fxBackgroundPixel(int(low.x),int(high.y)),fxBackgroundPixel(int(high.x),int(high.y)),blend.x);
    return mix(top,bottom,blend.y);
}
vec3 fxOverBackground(vec3 effect, vec3 background) {
    // Screen blending leaves the original image visible through black regions and preserves bright ring lines.
    return 1.0-(1.0-effect)*(1.0-background);
}
// Audio drives a live grade of the shared photograph instead of swapping images.
vec3 fxCyberBackgroundStyle(vec3 center, vec3 soft, vec4 audio, vec4 motion) {
    float level=max(max(audio.x,audio.y),max(audio.z,audio.w));
    float energy=clamp(max(level/1.35,motion.x*0.9),0.0,1.0)*step(0.5,motion.z);
    float beat=clamp(motion.x,0.0,1.0);
    vec3 color=mix(center,soft,0.55*energy);
    float y=dot(color,vec3(0.299,0.587,0.114));
    float i=dot(color,vec3(0.596,-0.274,-0.322));
    float q=dot(color,vec3(0.211,-0.523,0.312));
    float angle=energy*0.72+beat*0.10;
    float si=i*cos(angle)-q*sin(angle);
    float sq=i*sin(angle)+q*cos(angle);
    vec3 toned=vec3(y+0.956*si+0.621*sq,y-0.272*si-0.647*sq,y-1.106*si+1.703*sq);
    float saturation=1.0+0.42*energy;
    toned=y+(toned-y)*saturation;
    float contrast=1.0+0.28*energy+0.12*beat;
    return clamp((toned-0.5)*contrast+0.5,0.0,1.0);
}
// Stage lights follow the PNG's aspect-fill coordinates, so resizing cannot
// make them slide across the scenery. Only their light responds to the audio.
vec3 fxCyberBeams(vec3 color,vec2 pixel,vec2 size,vec2 imageSize,float time,float intensity,vec4 audio,vec4 motion,float haloBoost) {
    float enabled=step(0.5,motion.z);
    float level=max(audio.y,max(audio.z,audio.w));
    float beat=clamp(motion.x,0.0,1.0);
    if(enabled<0.5 || max(level,beat)<0.001) return color;
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    vec2 aspect=vec2(imageSize.x/imageSize.y,1.0);
    vec2 source=((pixel-size*0.5)/scale/imageSize+0.5)*aspect;
    float aa=0.65/(scale*imageSize.y);
    vec3 light=vec3(0.0,0.0,0.0);
    for(int i=0;i<14;i++) {
        // Uneven, crossing diagonals sampled from the source stage, not a radial fan.
        vec2 start=vec2(0.00,0.54), end=vec2(0.30,0.78);
        vec3 tint=vec3(0.30,0.12,1.0);
        if(i==1) { start=vec2(0.00,0.71); end=vec2(0.31,0.97); tint=vec3(0.12,1.0,0.30); }
        if(i==2) { start=vec2(0.02,0.98); end=vec2(0.24,0.42); tint=vec3(0.85,0.09,0.65); }
        if(i==3) { start=vec2(0.24,0.77); end=vec2(0.43,0.44); tint=vec3(0.08,0.63,1.0); }
        if(i==4) { start=vec2(0.07,0.00); end=vec2(0.40,0.67); tint=vec3(0.10,1.0,0.46); }
        if(i==5) { start=vec2(0.52,0.65); end=vec2(0.81,0.00); tint=vec3(0.77,0.08,1.0); }
        if(i==6) { start=vec2(0.63,0.31); end=vec2(0.70,0.00); tint=vec3(0.45,0.10,1.0); }
        if(i==7) { start=vec2(0.61,0.56); end=vec2(0.86,0.03); tint=vec3(0.12,1.0,0.48); }
        if(i==8) { start=vec2(0.72,0.69); end=vec2(1.00,0.53); tint=vec3(0.92,0.10,0.62); }
        if(i==9) { start=vec2(0.65,0.97); end=vec2(1.00,0.71); tint=vec3(0.10,1.0,0.42); }
        // Central diagonals survive the narrow source crop on phones.
        if(i==10) { start=vec2(0.28,0.10); end=vec2(0.62,0.76); tint=vec3(0.08,0.65,1.0); }
        if(i==11) { start=vec2(0.75,0.09); end=vec2(0.40,0.80); tint=vec3(0.10,1.0,0.42); }
        if(i==12) { start=vec2(0.49,0.55); end=vec2(0.60,0.02); tint=vec3(0.30,0.22,1.0); }
        if(i==13) { start=vec2(0.44,0.98); end=vec2(0.62,0.38); tint=vec3(0.85,0.10,0.65); }
        start*=aspect; end*=aspect;
        vec2 segment=end-start;
        float along=dot(source-start,segment)/dot(segment,segment);
        if(along<=0.0 || along>=1.0) continue;
        vec2 normal=vec2(-segment.y,segment.x)/length(segment);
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
        float pulse=clamp(mix(0.18,0.27,haloBoost)*body
                         +mix(0.22,0.30,haloBoost)*accent
                         +mix(0.90,1.00,haloBoost)*hit,0.0,1.0);
        light+=tint*(core+haze)*ends*broken*glint*pulse;
    }
    // Bound the added light independently of sensitivity and beam intersections.
    // Screen blending lets beams cross the scenery, filaments and meter without opaque coverage.
    float peak=max(light.x,max(light.y,light.z));
    light*=mix(0.62,0.92,haloBoost)/(0.45+peak);
    light*=0.65+0.35*clamp(intensity/1.8,0.0,1.0);
    return 1.0-(1.0-color)*(1.0-light);
}
#define FX_CENTER_SPECTRUM 0
float fxHash(vec2 p) {
    return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);
}
vec3 fxPalette(float phase) {
    return 0.54+0.46*cos(6.2831853*(vec3(0.0,0.34,0.67)+phase));
}
vec3 fxFinish(vec3 light) {
    return pow(1.0-exp(-max(light,vec3(0.0,0.0,0.0))),vec3(0.4545,0.4545,0.4545));
}
// A local expanding impulse, driven by a detected onset rather than random time.
vec3 fxShockwave(float r, float origin, float beat, vec3 color) {
    float radius=origin+(1.0-beat)*0.23;
    return color*exp(-abs(r-radius)/0.0024)*beat*beat*0.72;
}

// Fine waveform: 256 FFT bands, drawn as a continuous contour in the upper
// part of the viewport. Frequency runs from bottom to top.
vec2 fxSpectrumPosition(vec2 pixel,vec2 size) {
    float centerY=size.y*(FX_PIXEL_Y_DOWN!=0?0.30:0.70);
    vec2 p=(pixel-vec2(size.x*0.5,centerY))/min(size.x,size.y);
    return vec2(FX_PIXEL_Y_DOWN!=0?-p.y:p.y,p.x);
}
int fxSpectrumIndex(vec2 pixel,vec2 size) {
    return int(clamp(floor((fxSpectrumPosition(pixel,size).x+0.17)/0.34*256.0),0.0,255.0));
}
vec3 fxSpectrumOverlay(vec3 color,vec2 pixel,vec2 size,vec2 levels) {
    float m=min(size.x,size.y);
    vec2 p=fxSpectrumPosition(pixel,size);
    if(abs(p.x)>0.17 || abs(p.y)>0.075) return color;
    float coordinate=(p.x+0.17)/0.34*256.0;
    float level=mix(levels.x,levels.y,fract(coordinate));
    // Gentle frequency equalization, independent from the panel meter and ring scatter.
    // Do not normalize each frame to its loudest bin: sustained bass must retain headroom.
    float frequencyPosition=clamp(coordinate/256.0,0.0,1.0);
    float equalizer=mix(0.62,0.78,smoothstep(0.17,0.55,frequencyPosition));
    equalizer=mix(equalizer,0.92,smoothstep(0.65,0.90,frequencyPosition));
    float signal=smoothstep(0.035,0.98,clamp(level,0.0,1.0)*equalizer*0.94);
    float response=pow(signal,1.35);
    float edge=1.0-smoothstep(0.145,0.17,abs(p.x));
    float height=0.0004+0.072*response*edge;
    float vertical=abs(p.y)/max(height,0.0001);
    float coverage=1.0-smoothstep(height-0.65/m,height+0.65/m,abs(p.y));
    // Use the same flowing rainbow and luminance balance as the three ring contours.
    vec3 palette=fxPalette(frequencyPosition+0.04);
    palette*=palette;
    float luminance=dot(palette,vec3(0.2126,0.7152,0.0722));
    palette*=0.72/max(luminance,0.001);
    vec3 waveform=fxFinish(palette*(1.0-0.3*smoothstep(0.25,1.0,vertical)));
    float alpha=coverage*(0.7+response*0.25);
    return mix(color,waveform,alpha);
}

// Broad translucent curtains carry one damped impulse from the left edge.
vec3 renderEffect(vec2 pixel, vec2 size, float time, float intensity, vec4 audio, vec4 motion) {
    float m=min(size.x,size.y);
    vec2 p=(pixel-size*0.5)/m;
    float beat=clamp(motion.x,0.0,1.0);
    float age=-0.17*log(max(beat,0.001));
    float front=-0.52+age*3.5;
    float distance=(p.x-front)/0.20;
    float impulse=exp(-distance*distance)*pow(beat,0.42);
    float displacement=(0.077+0.025*clamp(audio.y/1.35,0.0,1.0))*impulse*sin((p.x-front)*23.0);
    float litFront=exp(-distance*distance*1.3)*pow(beat,0.72);
    float edge=1.0-smoothstep(0.37,0.62,abs(p.x));
    vec3 light=vec3(0.0,0.0,0.0);
    for(int i=0;i<4;i++) {
        float f=float(i);
        float center=-0.18+f*0.090;
        float resting=0.018*sin(p.x*4.2+f*0.65)+0.009*sin(p.x*8.0-f*0.42);
        float y=center+resting+displacement*(1.0-f*0.08);
        float d=p.y-y;
        float soft=exp(-max(d,0.0)/(0.080+f*0.008)-max(-d,0.0)/0.052);
        float edgeGlow=exp(-abs(d)/0.014);
        float folds=0.74+0.26*sin(p.x*26.0+f*1.4+time*0.26);
        vec3 tint=vec3(0.95,0.09,0.13);
        if(i==1) tint=vec3(0.08,0.78,0.24);
        if(i==2) tint=vec3(0.04,0.43,0.95);
        if(i==3) tint=vec3(0.55,0.18,0.85);
        float drive=0.65+0.17*clamp(audio.x/1.35,0.0,1.0)+0.18*litFront;
        light+=tint*(0.26*soft*folds+0.18*edgeGlow)*edge*intensity*drive;
        light+=tint*(0.23*soft+0.08*edgeGlow)*litFront*edge*intensity;
    }
    return fxFinish(light);
}

void main() {
 vec2 scenePixel=gl_FragCoord.xy;
 vec2 sceneSize=u.resolution;
 if(u.background.y==1.0) {
  scenePixel=vec2(gl_FragCoord.y,u.resolution.x-gl_FragCoord.x);
  sceneSize=u.resolution.yx;
 } else if(u.background.y==2.0) {
  scenePixel=u.resolution-gl_FragCoord.xy;
 } else if(u.background.y==3.0) {
  scenePixel=vec2(u.resolution.y-gl_FragCoord.y,gl_FragCoord.x);
  sceneSize=u.resolution.yx;
 }
 vec2 effectPixel=scenePixel;
 vec2 effectSize=sceneSize;
 vec3 color=renderEffect(effectPixel,effectSize,u.time,u.intensity,u.audio,u.motion);

 if(u.background.x>0.5) {
  vec2 imageSize=vec2(bgPixels[0],bgPixels[1]);
  vec3 background=fxBackgroundColor(scenePixel,sceneSize,imageSize);
  color=fxOverBackground(color,background);
 }

 if(u.motion.z>0.5 && FX_CENTER_SPECTRUM!=0) {
  int fineIndex=fxSpectrumIndex(scenePixel,sceneSize);
  vec2 fineLevels=vec2(spectrum[32+fineIndex],spectrum[32+min(fineIndex+1,255)]);
  color=fxSpectrumOverlay(color,scenePixel,sceneSize,fineLevels);
 }

 outColor=vec4(color,1);
}
