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
    float left=mix(0.475,0.471,smoothstep(0.737,0.775,uv.y));
    float right=mix(0.519,0.523,smoothstep(0.737,0.780,uv.y));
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
