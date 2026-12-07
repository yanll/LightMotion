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
