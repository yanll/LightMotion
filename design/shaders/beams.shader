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
