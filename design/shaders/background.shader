// Center-cropped aspect fill, sampled from the same lossless PNG pixels on every platform.
float3 fxBackgroundColor(float2 pixel, float2 size, float2 imageSize) {
    float scale=max(size.x/imageSize.x,size.y/imageSize.y);
    float2 source=clamp((pixel-size*0.5)/scale+imageSize*0.5-0.5,float2(0.0,0.0),imageSize-1.0);
    float2 low=floor(source);
    float2 high=min(low+1.0,imageSize-1.0);
    float2 blend=fract(source);
    float3 top=mix(fxBackgroundPixel(int(low.x),int(low.y)),fxBackgroundPixel(int(high.x),int(low.y)),blend.x);
    float3 bottom=mix(fxBackgroundPixel(int(low.x),int(high.y)),fxBackgroundPixel(int(high.x),int(high.y)),blend.x);
    return mix(top,bottom,blend.y);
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
    float3 color=mix(center,soft,0.55*energy);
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
