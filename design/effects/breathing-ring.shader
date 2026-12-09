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
