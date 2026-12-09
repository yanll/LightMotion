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
