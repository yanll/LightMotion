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
    float3 palette=fxPalette(frequencyPosition+0.04);
    palette*=palette;
    float luminance=dot(palette,float3(0.2126,0.7152,0.0722));
    palette*=0.72/max(luminance,0.001);
    float3 waveform=fxFinish(palette*(1.0-0.3*smoothstep(0.25,1.0,vertical)));
    float alpha=coverage*(0.7+response*0.25);
    return mix(color,waveform,alpha);
}
