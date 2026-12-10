#!/usr/bin/env python3
"""Generate native shaders and catalogs from independent effect definitions."""
from pathlib import Path
import json
import re
import sys
from background_asset import generate as generate_background

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / 'design/effects/catalog.json'
effects = json.loads(CATALOG.read_text())
assert effects, 'The effect catalog cannot be empty'
for field in ('id', 'shader'):
    assert len({e[field] for e in effects}) == len(effects), f'Duplicate {field}'
def effect_source(effect):
    # `source` lets an effect reuse another effect's visual definition and differ only by catalog flags.
    return ROOT / f"design/effects/{effect.get('source', effect['id'])}.shader"

for effect in effects:
    assert re.fullmatch(r'[a-z][a-z0-9-]*', effect['id']), effect
    assert re.fullmatch(r'[A-Z][A-Za-z0-9]*', effect['shader']), effect
    assert effect_source(effect).exists(), f"Missing shader source: {effect}"
generate_background(check="--check" in sys.argv)
common = (ROOT / 'design/shaders/common.shader').read_text()
outputs = {}

def emit(path, content):
    outputs[ROOT / path] = content

def quoted(value):
    return json.dumps(value, ensure_ascii=False)

metal_header = '''#define FX_PIXEL_Y_DOWN 1
#include <metal_stdlib>
using namespace metal;
struct Uniforms { float2 resolution; float time; float intensity; float4 audio; float4 motion; float4 background; };
struct VertexOut { float4 position [[position]]; };
vertex VertexOut effectVertex(uint id [[vertex_id]]) {
 float2 positions[3]={float2(-1,-1),float2(3,-1),float2(-1,3)};
 VertexOut o; o.position=float4(positions[id],0,1); return o;
}
'''
hlsl_header = '''
// Spectrum visual positioning: top edge at 20% from screen top (Y-down coordinate system)
#define SPECTRUM_CENTER_Y (0.20*size.y+0.075*min(size.x,size.y))
#define SPECTRUM_Y_COORD p.y
cbuffer Params : register(b0) { float2 resolution; float time; float intensity; float4 audio; float4 motion; float4 background; };
StructuredBuffer<uint> bgPixels : register(t0);
StructuredBuffer<float> spectrum : register(t1);
struct VertexOut { float4 position : SV_POSITION; };
VertexOut VSMain(uint id : SV_VertexID) {
 float2 p[3]={float2(-1,-1),float2(-1,3),float2(3,-1)};
 VertexOut o; o.position=float4(p[id],0,1); return o;
}
'''
spectrum_common = (ROOT / 'design/shaders/spectrum.shader').read_text()
background_common = (ROOT / 'design/shaders/background.shader').read_text()
beams_common = (ROOT / 'design/shaders/beams.shader').read_text()
# Metal buffers are passed explicitly through helper functions; GLSL/HLSL use global bindings.
metal_background = background_common.replace('float3 fxBackgroundColor(float2 pixel, float2 size, float2 imageSize)',
    'float3 fxBackgroundColor(float2 pixel, float2 size, float2 imageSize, device const uint* bgPixels)').replace('fxBackgroundPixel(', 'fxBackgroundPixel(bgPixels,')
metal_background = """float3 fxBackgroundPixel(device const uint* bgPixels,int x,int y) {
 uint rgba=bgPixels[2+y*bgPixels[0]+x];
 return float3(float(rgba&255u),float((rgba>>8)&255u),float((rgba>>16)&255u))/255.0;
}
""" + metal_background
native_background = """float3 fxBackgroundPixel(int x,int y) {
 uint rgba=bgPixels[2+y*bgPixels[0]+x];
 return float3(float(rgba&255u),float((rgba>>8)&255u),float((rgba>>16)&255u))/255.0;
}
""" + background_common
hlsl_sources = []
for effect in effects:
    body = common + '\n' + spectrum_common + '\n' + effect_source(effect).read_text()
    beam_boost = '1.0' if effect.get('brightBeams') else '0.0'
    layout = ''' float2 effectPixel=FX_PIXEL;
 float2 effectSize=FX_SIZE;
'''
    visibility = ''
    if effect.get('orbitsFigure'):
        layout += ''' effectPixel=fxHalo3DPosition(FX_PIXEL,FX_SIZE,float2(bgPixels[0],bgPixels[1]));
 float haloSize=max(FX_SIZE.x/float(bgPixels[0]),FX_SIZE.y/float(bgPixels[1]))*float(bgPixels[1]);
 effectSize=float2(haloSize,haloSize);
'''
        visibility = ' color*=fxHalo3DVisibility(FX_PIXEL,FX_SIZE,float2(bgPixels[0],bgPixels[1]),FX_BACKGROUND.x);\n'
    def scene(code, pixel, size, background, glsl=False):
        result = code.replace('FX_PIXEL',pixel).replace('FX_SIZE',size).replace('FX_BACKGROUND',background)
        return result.replace('float2','vec2').replace('float3','vec3').replace('float4','vec4') if glsl else result
    spectrum_overlay = ''' if(u.motion.z>0.5) {
  int fineIndex=fxSpectrumIndex(FX_PIXEL,FX_SIZE);
  float2 fineLevels=float2(spectrum[32+fineIndex],spectrum[32+min(fineIndex+1,255)]);
  color=fxSpectrumOverlay(color,FX_PIXEL,FX_SIZE,fineLevels);
 }
'''
    cyber_background_metal = '''  if(u.background.x>0.5) {
  float2 imageSize=float2(bgPixels[0],bgPixels[1]);
  float3 background=fxBackgroundColor(in.position.xy,u.resolution,imageSize,bgPixels);
  float level=max(max(u.audio.x,u.audio.y),max(u.audio.z,u.audio.w));
  float spread=1.0+18.0*clamp(max(level/1.35,u.motion.x*0.9),0.0,1.0)*step(0.5,u.motion.z);
  float3 soft=(fxBackgroundColor(in.position.xy+float2(spread,0),u.resolution,imageSize,bgPixels)+fxBackgroundColor(in.position.xy-float2(spread,0),u.resolution,imageSize,bgPixels)+fxBackgroundColor(in.position.xy+float2(0,spread),u.resolution,imageSize,bgPixels)+fxBackgroundColor(in.position.xy-float2(0,spread),u.resolution,imageSize,bgPixels))*0.25;
  background=fxCyberBackgroundStyle(background,soft,u.audio,u.motion);
  color=fxOverBackground(color,background);
 }
'''
    cyber_background = ''' if(u.background.x>0.5) {
  float2 imageSize=float2(bgPixels[0],bgPixels[1]);
  float3 background=fxBackgroundColor(FX_PIXEL,FX_SIZE,imageSize);
  float level=max(max(u.audio.x,u.audio.y),max(u.audio.z,u.audio.w));
  float spread=1.0+18.0*clamp(max(level/1.35,u.motion.x*0.9),0.0,1.0)*step(0.5,u.motion.z);
  float3 soft=(fxBackgroundColor(FX_PIXEL+float2(spread,0),FX_SIZE,imageSize)+fxBackgroundColor(FX_PIXEL-float2(spread,0),FX_SIZE,imageSize)+fxBackgroundColor(FX_PIXEL+float2(0,spread),FX_SIZE,imageSize)+fxBackgroundColor(FX_PIXEL-float2(0,spread),FX_SIZE,imageSize))*0.25;
  background=fxCyberBackgroundStyle(background,soft,u.audio,u.motion);
  color=fxOverBackground(color,background);
 }
'''
    ordinary_background = ''' if(u.background.x>0.5) {
  float2 imageSize=float2(bgPixels[0],bgPixels[1]);
  float3 background=fxBackgroundColor(FX_PIXEL,FX_SIZE,imageSize);
  color=fxOverBackground(color,background);
 }
'''
    ordinary_background_metal = ordinary_background.replace(
        'fxBackgroundColor(FX_PIXEL,FX_SIZE,imageSize)',
        'fxBackgroundColor(FX_PIXEL,FX_SIZE,imageSize,bgPixels)')
    restyles = effect.get('restylesBackground', False)
    assert 'float3 renderEffect(' in body, f"Missing renderEffect: {effect['id']}"
    emit(f"apple/Resources/Effects/{effect['shader']}.metal", metal_header + metal_background + beams_common + body + '''
fragment float4 effectFragment(VertexOut in [[stage_in]],constant Uniforms& u [[buffer(0)]], constant float* spectrum [[buffer(1)]], device const uint* bgPixels [[buffer(2)]]) {
''' + scene(layout,'in.position.xy','u.resolution','u.background') + ''' float3 color=renderEffect(effectPixel,effectSize,u.time,u.intensity,u.audio,u.motion);
''' + scene(visibility,'in.position.xy','u.resolution','u.background') + '''
''' + (cyber_background_metal if restyles else ordinary_background_metal.replace('FX_PIXEL','in.position.xy').replace('FX_SIZE','u.resolution')) + '''
''' + scene(spectrum_overlay,'in.position.xy','u.resolution','u.background') + ''' color=fxCyberBeams(color,in.position.xy,u.resolution,float2(bgPixels[0],bgPixels[1]),u.time,u.intensity,u.audio,u.motion,'''+beam_boost+''');
 return float4(color,1);
}
''')
    glsl = (native_background + beams_common + body).replace('atan2(', 'atan(').replace('float2', 'vec2').replace('float3', 'vec3').replace('float4', 'vec4')
    emit(f"android/app/src/main/shaders/{effect['id']}.frag", '''#version 450
#define FX_PIXEL_Y_DOWN 0
layout(push_constant) uniform Params { vec2 resolution; float time; float intensity; vec4 audio; vec4 motion; vec4 background; } u;
layout(push_constant) uniform Params { vec2 resolution; float time; float intensity; vec4 audio; vec4 motion; vec4 background; } u;
layout(set=0,binding=0,std430) readonly buffer BackgroundPixels { uint bgPixels[]; };
layout(set=0,binding=1,std430) readonly buffer SpectrumValues { float spectrum[]; };
layout(location=0) out vec4 outColor;
''' + glsl + '''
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
''' + scene(layout,'scenePixel','sceneSize','u.background',True) + ''' vec3 color=renderEffect(effectPixel,effectSize,u.time,u.intensity,u.audio,u.motion);
''' + scene(visibility,'scenePixel','sceneSize','u.background',True) + '''
''' + (scene(cyber_background,'scenePixel','sceneSize','u.background',True) if restyles else scene(ordinary_background,'scenePixel','sceneSize','u.background',True)) + '''
''' + scene(spectrum_overlay,'scenePixel','sceneSize','u.background',True) + ''' color=fxCyberBeams(color,scenePixel,sceneSize,vec2(bgPixels[0],bgPixels[1]),u.time,u.intensity,u.audio,u.motion,'''+beam_boost+''');
 outColor=vec4(color,1);
}
''')
    hlsl_overlay = scene(spectrum_overlay,'v.position.xy','resolution','background').replace('u.motion','motion')
    hlsl = hlsl_header + (native_background + beams_common + body).replace('fract(', 'frac(').replace('mix(', 'lerp(') + '''
float4 PSMain(VertexOut v) : SV_TARGET {
''' + scene(layout,'v.position.xy','resolution','background') + ''' float3 color=renderEffect(effectPixel,effectSize,time,intensity,audio,motion);
''' + scene(visibility,'v.position.xy','resolution','background') + '''
''' + (cyber_background.replace('u.background','background').replace('u.audio','audio').replace('u.motion','motion').replace('FX_PIXEL','v.position.xy').replace('FX_SIZE','resolution') if restyles else ordinary_background.replace('u.background','background').replace('u.audio','audio').replace('u.motion','motion').replace('FX_PIXEL','v.position.xy').replace('FX_SIZE','resolution')) + '''
''' + hlsl_overlay.replace('mix(', 'lerp(').replace('fract(', 'frac(') + ''' color=fxCyberBeams(color,v.position.xy,resolution,float2(bgPixels[0],bgPixels[1]),time,intensity,audio,motion,'''+beam_boost+''');
 return float4(color,1);
}
'''
    emit(f"windows/shaders/{effect['shader']}.hlsl", hlsl)
    hlsl_sources.append(hlsl)

emit('android/app/src/main/shaders/fullscreen.vert', '''#version 450
void main() {
 vec2 positions[3]=vec2[](vec2(-1,-1),vec2(3,-1),vec2(-1,3));
 gl_Position=vec4(positions[gl_VertexIndex],0,1);
}
''')
swift = '''// Generated by scripts/generate-shaders.py. Edit design/effects/catalog.json.
import Foundation

struct EffectDefinition: Identifiable, Equatable {
    let id: String
    let name: String
    let description: String
    let shader: String
    /// The effect's look is the audio-restyled photograph, so selecting it turns the background on.
    let restylesBackground: Bool
    static let all: [EffectDefinition] = [
'''
for e in effects:
    swift += '        EffectDefinition(' + ', '.join(f'{key}: {quoted(e[key])}' for key in ('id','name','description','shader')) + ', restylesBackground: ' + str(e.get('restylesBackground',False)).lower() + '),\n'
swift += '    ]\n}\n'
emit('apple/Shared/Effects/EffectCatalog.generated.swift', swift)
kotlin = '''// Generated by scripts/generate-shaders.py. Edit design/effects/catalog.json.
package studio.luma.breath.effects

data class EffectDefinition(val id: String, val name: String, val description: String, val restylesBackground: Boolean)
object EffectCatalog {
    val all = listOf(
'''
for e in effects:
    kotlin += '        EffectDefinition(' + ', '.join(quoted(e[k]) for k in ('id','name','description')) + ', ' + str(e.get('restylesBackground',False)).lower() + '),\n'
kotlin += '    )\n}\n'
emit('android/app/src/main/java/studio/luma/breath/effects/EffectCatalog.kt', kotlin)
emit('android/app/src/main/cpp/effects.generated.h', '// Generated. Edit design/effects/catalog.json.\n#pragma once\n#include <array>\nstatic constexpr std::array<const char*, ' + str(len(effects)) + '> kFragmentAssets = {\n' + ',\n'.join('    "shaders/' + e['id'] + '.frag.spv"' for e in effects) + '\n};\n')
windows = '// Generated. Edit design/effects/catalog.json and individual shaders.\n#pragma once\n#include <array>\n#include <cstddef>\nstruct EffectDefinition { const char* id; const wchar_t* name; const wchar_t* description; const char* source; size_t sourceSize; bool restylesBackground; };\n'
for i, source in enumerate(hlsl_sources):
    windows += f'static const char kEffectSource{i}[] = R"LUMA({source})LUMA";\n'
windows += f'static const std::array<EffectDefinition, {len(effects)}> kEffects = {{{{\n'
for i, e in enumerate(effects):
    flag = 'true' if e.get('restylesBackground') else 'false'
    windows += f'    {{{quoted(e["id"])}, L{quoted(e["name"])}, L{quoted(e["description"])}, kEffectSource{i}, sizeof(kEffectSource{i})-1, {flag}}},\n'
windows += '}};\n'
emit('windows/src/effects.generated.h', windows)

checking = '--check' in sys.argv
stale = []
for path, content in outputs.items():
    if checking:
        if not path.exists() or path.read_text() != content:
            stale.append(str(path.relative_to(ROOT)))
    else:
        path.parent.mkdir(parents=True, exist_ok=True)
        # Keep unchanged inputs stable while native compilers or verification read them.
        if not path.exists() or path.read_text() != content:
            path.write_text(content)
if stale:
    sys.exit('Generated files are stale:\n' + '\n'.join(stale))
print(f'{"Verified" if checking else "Generated"} {len(effects)} independent effects for Metal / Vulkan / D3D12 and native catalogs.')
