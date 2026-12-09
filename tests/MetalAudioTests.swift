import Metal
import Foundation
import AppKit

@main
struct MetalAudioTests {
    static func precondition(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() { fputs("FAIL: \(message)\n",stderr); exit(1) }
    }
    static func main() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            print("UNAVAILABLE: Metal GPU is not accessible in this execution session.")
            exit(77)
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let backgroundData = try Data(contentsOf: root.appendingPathComponent("apple/Resources/Background/bg.rgba"))
        let background = backgroundData.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! }
        let cyberData = try (1...5).map { try Data(contentsOf: root.appendingPathComponent("apple/Resources/Background/cyber-\($0).rgba")) }
        let cyberBuffers = cyberData.map { data in data.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! } }
        precondition(cyberData.allSatisfy { $0.count == 8 + 2048*1152*4 }, "Cyber backgrounds must share the 2048x1152 RGBA layout")
        precondition(Set(cyberData.map { $0.hashValue }).count == 5, "Cyber backgrounds must contain five distinct scenes")
        let shaders = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("apple/Resources/Effects"), includingPropertiesForKeys: nil).filter { $0.pathExtension == "metal" }
        for url in shaders {
            let source = try String(contentsOf: url, encoding: .utf8)
            let beamBoost = ["Halo3D.metal", "Cyber.metal"].contains(url.lastPathComponent) ? "1.0" : "0.0"
            // Isolate the background light from the existing rings and spectrum.
            let beamTestSource = """
            fragment float4 beamTestFragment(VertexOut in [[stage_in]],constant Uniforms& u [[buffer(0)]],device const uint* bgPixels [[buffer(2)]]) {
                float2 imageSize=float2(bgPixels[0],bgPixels[1]);
                float3 background=float3(0.0);
                if(u.background.x>0.5) background=fxBackgroundColor(in.position.xy,u.resolution,imageSize,bgPixels);
                if(u.background.y>0.5) background=fxCyberBeams(background,in.position.xy,u.resolution,imageSize,u.time,u.intensity,u.audio,u.motion,\(beamBoost));
                return float4(background,1);
            }
            """
            let library = try device.makeLibrary(source: source + beamTestSource, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "effectVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "effectFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            if url.lastPathComponent == "Cyber.metal" {
                var sceneHashes = [UInt64]()
                for (index, scene) in cyberBuffers.enumerated() {
                    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:320,height:180,mipmapped:false)
                    desc.storageMode = .shared; desc.usage = [.renderTarget]
                    let texture = device.makeTexture(descriptor:desc)!
                    let pass = MTLRenderPassDescriptor();pass.colorAttachments[0].texture=texture;pass.colorAttachments[0].storeAction = .store
                    let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor:pass)!
                    var params = RenderUniforms(resolution:SIMD2(320,180),time:2.4,intensity:1)
                    params.background.x = 1
                    let spectrum = [Float](repeating:0,count:288)
                    encoder.setRenderPipelineState(pipeline)
                    encoder.setFragmentBytes(&params,length:MemoryLayout<RenderUniforms>.stride,index:0)
                    spectrum.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!,length:$0.count,index:1) }
                    encoder.setFragmentBuffer(scene,offset:0,index:2)
                    encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
                    encoder.endEncoding();command.commit();command.waitUntilCompleted()
                    if let error=command.error { throw error }
                    var pixels=[UInt8](repeating:0,count:320*180*4)
                    texture.getBytes(&pixels,bytesPerRow:320*4,from:MTLRegionMake2D(0,0,320,180),mipmapLevel:0)
                    var hash:UInt64=1469598103934665603
                    for pixel in pixels { hash=(hash ^ UInt64(pixel)) &* 1099511628211 }
                    sceneHashes.append(hash)
                    if index == 0 && CommandLine.arguments.contains("--previews") {
                        var rgba=pixels
                        for i in stride(from:0,to:rgba.count,by:4) { rgba.swapAt(i,i+2) }
                        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:320,pixelsHigh:180,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:320*4,bitsPerPixel:32)!
                        rgba.withUnsafeBufferPointer { bitmap.bitmapData!.update(from:$0.baseAddress!,count:rgba.count) }
                        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/private/tmp/luma-cyber-stage-1.png"))
                    }
                }
                precondition(Set(sceneHashes).count == 5, "Cyber stages must render five distinct images")
                print("PASS: five Cyber backgrounds render as distinct scenes")
            }
            // Keep scatter regression checks independent of the intentionally overlapping beams.
            // The real production pipeline is exercised separately with the PNG both shown and hidden.
            let scatterSource = source.split(separator:"\n",omittingEmptySubsequences:false).filter { !$0.contains("color=fxCyberBeams(") }.joined(separator:"\n")
            let scatterLibrary = try device.makeLibrary(source:scatterSource,options:nil)
            let scatterDescriptor = MTLRenderPipelineDescriptor()
            scatterDescriptor.vertexFunction = scatterLibrary.makeFunction(name:"effectVertex")
            scatterDescriptor.fragmentFunction = scatterLibrary.makeFunction(name:"effectFragment")
            scatterDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            let scatterPipeline = try device.makeRenderPipelineState(descriptor:scatterDescriptor)
            var hashes = [UInt64]()
            var outerLightPixels = [Int]()
            var innerLightPixels = [Int]()
            var outerBrightness = [UInt8]()
            let isRing = url.lastPathComponent == "BreathingRing.metal"
            let isHalo3D = ["Halo3D.metal", "Cyber.metal"].contains(url.lastPathComponent)
            var silentPixels = [UInt8]()
            let strengths: [Float] = isRing ? [0, 0.35, 1] : [0, 1]
            for strength in strengths {
                let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 512, height: 512, mipmapped: false)
                desc.storageMode = .shared; desc.usage = [.renderTarget]
                let texture = device.makeTexture(descriptor: desc)!
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                let command = queue.makeCommandBuffer()!
                let encoder = command.makeRenderCommandEncoder(descriptor: pass)!
                // Test the ring at the maximum UI light level, including worst-case audio input.
                var params = RenderUniforms(resolution: SIMD2(512, 512), time: 2.4, intensity: isRing ? 1.8 : 1)
                params.audio = SIMD4(repeating: strength * 1.35)
                params.motion = SIMD4(strength, strength * 3, strength > 0 ? 1 : 0, 0)
                let spectrum = (0..<288).map { i -> Float in strength * Float(0.4 + 0.35 * sin(Double(i) * 0.4)) }
                encoder.setFragmentBuffer(background, offset: 0, index: 2)
                encoder.setRenderPipelineState(scatterPipeline)
                encoder.setFragmentBytes(&params, length: MemoryLayout<RenderUniforms>.stride, index: 0)
                spectrum.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
                if let error = command.error { throw error }
                var pixels = [UInt8](repeating: 0, count: 512 * 512 * 4)
                texture.getBytes(&pixels, bytesPerRow: 512 * 4, from: MTLRegionMake2D(0, 0, 512, 512), mipmapLevel: 0)
                var hash: UInt64 = 1469598103934665603
                for value in pixels { hash = (hash ^ UInt64(value)) &* 1099511628211 }
                precondition(pixels.enumerated().contains { $0.offset % 4 != 3 && $0.element > 100 }, "Render is blank: \(url.lastPathComponent)")
                hashes.append(hash)
                if strength == 0 { silentPixels = pixels }
                if CommandLine.arguments.contains("--previews") && isRing {
                    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:512,pixelsHigh:512,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:512*4,bitsPerPixel:32)!
                    var rgba = pixels
                    for i in stride(from:0,to:rgba.count,by:4) { rgba.swapAt(i,i+2) }
                    rgba.withUnsafeBufferPointer { bitmap.bitmapData!.update(from:$0.baseAddress!,count:rgba.count) }
                    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/private/tmp/luma-new-scatter-\(Int(strength*100)).png"))
                }
                if isRing {
                    if strength > 0 {
                        let spectrumCenter = (138*512+256)*4
                        precondition(max(pixels[spectrumCenter],max(pixels[spectrumCenter+1],pixels[spectrumCenter+2])) > 30,"Real spectrum must light the upper waveform")
                    }
                    var outerCount = 0
                    var innerCount = 0
                    var outerPeak: UInt8 = 0
                    for y in 0..<512 {
                        for x in 0..<512 {
                            let r = hypot((Float(x) + 0.5 - 256) / 512, (Float(y) + 0.5 - 256) / 512)
                            let offset = (y * 512 + x) * 4
                            let brightness = max(pixels[offset], max(pixels[offset + 1], pixels[offset + 2]))
                            let spectrumPixel = strength > 0 && abs(Float(x)+0.5-256)/512 < 0.075 && abs(Float(y)+0.5-512*0.30)/512 < 0.17
                            if r < 0.19 && !spectrumPixel { precondition(brightness == 0, "Scatter must preserve the black center outside the upper waveform") }
                            if !spectrumPixel {
                                if r > 0.19 && r < 0.21 && brightness > 16 { innerCount += 1 }
                                if r > 0.285 && brightness > 24 { outerCount += 1 }
                                if r > 0.27 { outerPeak = max(outerPeak, brightness) }
                            }
                        }
                    }
                    outerLightPixels.append(outerCount)
                    innerLightPixels.append(innerCount)
                    outerBrightness.append(outerPeak)
                }
            }
            precondition(hashes[0] != hashes[1], "Audio parameters must change the rendered effect")
            if isRing {
                print("Ring metrics: \(outerLightPixels), \(innerLightPixels), \(outerBrightness)"); fflush(stdout)
                precondition(outerLightPixels[0] == 0, "Silence must have no wide scatter")
                precondition(outerLightPixels[2] > outerLightPixels[1] + 1000, "Strong music must visibly expand scattered light")
                precondition(innerLightPixels[2] > innerLightPixels[0] + 200, "Audio scatter must reach a small part of the inner black rim")
                precondition(outerBrightness[2] > 160 && outerBrightness[2] < 200, "Bloom must remain visibly bright while leaving headroom for the three filaments at maximum light level")
                print("PASS: ring scatter stays balanced at maximum light level, expands outside and gently inside, and preserves the black center (outer pixels: \(outerLightPixels), inner pixels: \(innerLightPixels), outer brightness: \(outerBrightness))")
            }
            if isRing {
                func renderCenter(_ fine:Float, panel:Float = 0, enabled:Bool = true, activeBands:Range<Int> = 0..<256) throws -> [UInt8] {
                    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:512,height:512,mipmapped:false)
                    descriptor.storageMode = .shared; descriptor.usage = [.renderTarget]
                    let texture = device.makeTexture(descriptor:descriptor)!
                    let pass = MTLRenderPassDescriptor();pass.colorAttachments[0].texture = texture;pass.colorAttachments[0].storeAction = .store
                    let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor:pass)!
                    var params = RenderUniforms(resolution:SIMD2(512,512),time:2.4,intensity:1.8)
                    params.motion.z = enabled ? 1 : 0
                    var spectrum = [Float](repeating:panel,count:32)+[Float](repeating:0,count:256)
                    for band in activeBands { spectrum[32+band] = fine }
                    encoder.setRenderPipelineState(pipeline)
                    encoder.setFragmentBytes(&params,length:MemoryLayout<RenderUniforms>.stride,index:0)
                    spectrum.withUnsafeMutableBytes { encoder.setFragmentBytes($0.baseAddress!,length:$0.count,index:1) }
                    encoder.setFragmentBuffer(background,offset:0,index:2)
                    encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
                    encoder.endEncoding();command.commit();command.waitUntilCompleted()
                    if let error = command.error { throw error }
                    var pixels = [UInt8](repeating:0,count:512*512*4)
                    texture.getBytes(&pixels,bytesPerRow:512*4,from:MTLRegionMake2D(0,0,512,512),mipmapLevel:0)
                    return pixels
                }
                let low = try renderCenter(0.1), high = try renderCenter(1)
                let panelChanged = try renderCenter(1,panel:1), off = try renderCenter(1,enabled:false)
                precondition(panelChanged == high,"Center waveform must use its independent 256 bands")
                var lowCount = 0, highCount = 0
                var bandAreas = [Int](repeating:0,count:3)
                let spectrumY:Float = 512*0.30
                for y in 0..<512 { for x in 0..<512 {
                    let offset = (y*512+x)*4
                    let px = abs(Float(x)+0.5-256)/512, py = abs(Float(y)+0.5-spectrumY)/512
                    if px>0.075 || py>0.17 {
                        for channel in 0..<4 { precondition(high[offset+channel] == off[offset+channel],"Vertical waveform must stay in the upper viewport") }
                    } else {
                        if max(low[offset],max(low[offset+1],low[offset+2]))>24 { lowCount += 1 }
                        if max(high[offset],max(high[offset+1],high[offset+2]))>24 {
                            highCount += 1
                            let position = (Float(y)+0.5-spectrumY)/512
                            if position > -0.12 && position < -0.08 { bandAreas[0] += 1 }
                            if position > -0.02 && position < 0.02 { bandAreas[1] += 1 }
                            if position > 0.08 && position < 0.12 { bandAreas[2] += 1 }
                        }
                    }
                } }
                precondition(highCount>lowCount*2,"Fine waveform amplitude must respond visibly to signal strength")
                print("Spectrum band areas: \(bandAreas), lit pixels \(lowCount)/\(highCount)");fflush(stdout)
                precondition(bandAreas[2]<bandAreas[1] && bandAreas[2]<bandAreas[0],"Spectrum EQ must attenuate low bands and preserve headroom")
                let bassOnly = try renderCenter(1,activeBands:0..<64)
                var upperEnergy = 0, lowerEnergy = 0
                for y in 66..<240 { for x in 220..<292 {
                    let offset = (y*512+x)*4
                    let brightness = max(0,Int(max(bassOnly[offset],max(bassOnly[offset+1],bassOnly[offset+2])))
                                          - Int(max(off[offset],max(off[offset+1],off[offset+2]))))
                    if Float(y) < spectrumY { upperEnergy += brightness } else { lowerEnergy += brightness }
                } }
                precondition(lowerEnergy>upperEnergy*2,"Rotated frequency axis must run from low at the bottom to high at the top")
                for y in 75..<234 {
                    let offset=(y*512+256)*4
                    precondition(max(high[offset],max(high[offset+1],high[offset+2]))>30,"Adjacent spectrum bands must form a continuous waveform")
                }
                let oldCenter=(256*512+256)*4
                precondition(high[oldCenter..<oldCenter+4]==off[oldCenter..<oldCenter+4],"Waveform must move above the old center")
                print("PASS: continuous upper 256-band waveform, shared ring palette, balanced EQ and responsive amplitude")

                let beamDescriptor = MTLRenderPipelineDescriptor()
                beamDescriptor.vertexFunction = library.makeFunction(name:"effectVertex")
                beamDescriptor.fragmentFunction = library.makeFunction(name:"beamTestFragment")
                beamDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
                let beamPipeline = try device.makeRenderPipelineState(descriptor:beamDescriptor)
                func renderStage(_ strength:Float,width:Int,height:Int,beams:Bool = true,audioEnabled:Bool = true,composite:Bool = false,beat:Float? = nil,backgroundVisible:Bool = true) throws -> [UInt8] {
                    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:width,height:height,mipmapped:false)
                    descriptor.storageMode = .shared;descriptor.usage = [.renderTarget]
                    let texture = device.makeTexture(descriptor:descriptor)!
                    let pass = MTLRenderPassDescriptor();pass.colorAttachments[0].texture = texture;pass.colorAttachments[0].storeAction = .store
                    let command = queue.makeCommandBuffer()!,encoder = command.makeRenderCommandEncoder(descriptor:pass)!
                    var params = RenderUniforms(resolution:SIMD2(Float(width),Float(height)),time:2.4,intensity:1.8)
                    params.background.x = backgroundVisible ? 1 : 0
                    params.background.y = beams ? 1 : 0
                    params.audio = SIMD4(repeating:strength*1.35)
                    params.motion = SIMD4(beat ?? strength,0,audioEnabled ? 1 : 0,0)
                    let spectrum = [Float](repeating:0,count:32)+(0..<256).map { strength*Float(0.3+0.3*sin(Double($0)*0.4)) }
                    encoder.setRenderPipelineState(composite ? pipeline : beamPipeline)
                    encoder.setFragmentBytes(&params,length:MemoryLayout<RenderUniforms>.stride,index:0)
                    spectrum.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!,length:$0.count,index:1) }
                    encoder.setFragmentBuffer(background,offset:0,index:2)
                    encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
                    encoder.endEncoding();command.commit();command.waitUntilCompleted()
                    if let error = command.error { throw error }
                    var pixels = [UInt8](repeating:0,count:width*height*4)
                    texture.getBytes(&pixels,bytesPerRow:width*4,from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)
                    return pixels
                }
                for (width,height) in [(512,512),(960,540),(384,680)] {
                    let reference = try renderStage(0,width:width,height:height,beams:false)
                    let silence = try renderStage(0,width:width,height:height)
                    let disabled = try renderStage(1,width:width,height:height,audioEnabled:false)
                    let soft = try renderStage(0.25,width:width,height:height)
                    let loud = try renderStage(1,width:width,height:height)
                    let steady = try renderStage(0.45,width:width,height:height,beat:0)
                    let beatFlash = try renderStage(0.45,width:width,height:height,beat:1)
                    let beatTail = try renderStage(0.45,width:width,height:height,beat:0.4)
                    precondition(silence == reference && disabled == reference,"Beams must disappear exactly in silence or when audio is disabled")
                    let blackSilence = try renderStage(0,width:width,height:height,backgroundVisible:false)
                    let blackDisabled = try renderStage(1,width:width,height:height,audioEnabled:false,backgroundVisible:false)
                    let blackMusic = try renderStage(0.45,width:width,height:height,beat:0,backgroundVisible:false)
                    let blackBeat = try renderStage(0.45,width:width,height:height,beat:1,backgroundVisible:false)
                    precondition(blackSilence == blackDisabled,"Black background must stay dark with silence or disabled audio")
                    var blackEnergy = 0, blackBeatEnergy = 0
                    for index in stride(from:0,to:blackMusic.count,by:4) { for channel in 0..<3 {
                        precondition(blackSilence[index+channel] == 0,"Hidden background must not leak PNG pixels")
                        blackEnergy += Int(blackMusic[index+channel])
                        blackBeatEnergy += Int(blackBeat[index+channel])
                    } }
                    precondition(blackEnergy>1000 && blackBeatEnergy>blackEnergy*2,"Beams must respond to music and beats with the background hidden")
                    // Exercise the actual app fragment, not only the isolated beam helper.
                    let blackScene = try renderStage(0.45,width:width,height:height,composite:true,beat:1,backgroundVisible:false)
                    let silentScene = try renderStage(0,width:width,height:height,composite:true,backgroundVisible:false)
                    var outsideEnergy = 0
                    for y in 0..<height { for x in 0..<width {
                        let radius = hypot((Float(x)+0.5-Float(width)*0.5)/Float(min(width,height)),(Float(y)+0.5-Float(height)*0.5)/Float(min(width,height)))
                        if radius>0.40 { for channel in 0..<3 {
                            let index=(y*width+x)*4+channel
                            outsideEnergy += max(0,Int(blackScene[index])-Int(silentScene[index]))
                        } }
                    } }
                    precondition(outsideEnergy>1000,"The production fragment must draw audio beams beyond the ring with the PNG hidden")
                    print("PASS: background-hidden music beams, beat contrast, silent black and production composition \(width)x\(height)")
                    var softEnergy = 0,loudEnergy = 0,litPixels = 0,peak = 0
                    var steadyEnergy = 0,beatEnergy = 0,tailEnergy = 0,steadyPeak = 0,beatPeak = 0,beatPixels = 0
                    var ringCrossings = 0,meterCrossings = 0
                    for y in 0..<height { for x in 0..<width {
                        let index = (y*width+x)*4
                        let radius = hypot((Float(x)+0.5-Float(width)*0.5)/Float(min(width,height)),(Float(y)+0.5-Float(height)*0.5)/Float(min(width,height)))
                        var changed = false
                        for channel in 0..<3 {
                            let delta = Int(loud[index+channel])-Int(reference[index+channel])
                            precondition(delta>=0,"Beams must preserve background details")
                            let px=abs(Float(x)+0.5-Float(width)*0.5)/Float(min(width,height))
                            if delta>=4 && abs(radius-0.244)<=0.028 { ringCrossings += 1 }
                            if delta>=4 && px<=0.075 && abs(Float(y)+0.5-Float(height)*0.30)/Float(min(width,height))<=0.17 { meterCrossings += 1 }
                            softEnergy += Int(soft[index+channel])-Int(reference[index+channel])
                            loudEnergy += delta;peak = max(peak,delta);changed = changed || delta>1
                            let steadyDelta=Int(steady[index+channel])-Int(reference[index+channel])
                            let beatDelta=Int(beatFlash[index+channel])-Int(reference[index+channel])
                            steadyEnergy += steadyDelta;beatEnergy += beatDelta
                            tailEnergy += Int(beatTail[index+channel])-Int(reference[index+channel])
                            steadyPeak=max(steadyPeak,steadyDelta);beatPeak=max(beatPeak,beatDelta)
                        }
                        if changed { litPixels += 1 }
                        if (0..<3).contains(where:{ Int(beatFlash[index+$0])-Int(steady[index+$0])>=8 }) { beatPixels += 1 }
                    } }
                    precondition(loudEnergy>softEnergy*2 && litPixels>500,"Beams must remain visible after portrait cropping")
                    precondition(steadyPeak>=20 && beatPeak>=50 && beatPixels>100,"Ordinary music and beat flashes must be perceptible, not just nonzero pixels")
                    precondition(beatEnergy>steadyEnergy*2,"At the same band level, a beat must visibly flash the beams")
                    precondition(tailEnergy*2<steadyEnergy*3,"Beam beat flashes must quickly settle near the sustained light instead of remaining bright")
                    precondition(ringCrossings>10 && meterCrossings>10,"Beams must cross the rings and central spectrum instead of masking them out")
                    print("Beam metrics \(width)x\(height): music +\(steadyPeak), beat +\(beatPeak), max +\(peak), lit \(litPixels), beat pixels \(beatPixels)");fflush(stdout)
                    precondition(peak<=159 && litPixels<width*height/3,"Added beams must stay sparse and bounded without obscuring the stage")
                    print("PASS: cyber beams \(width)x\(height), visible music / beat peaks +\(steadyPeak) / +\(beatPeak), \(beatPixels) flashing pixels, silence and overlapping beams (max +\(peak))")
                }
                if CommandLine.arguments.contains("--previews") {
                    for strength:Float in [0,0.35,1] {
                        let width = 960,height = 540
                        var pixels = try renderStage(strength,width:width,height:height,composite:true)
                        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:width*4,bitsPerPixel:32)!
                        for i in stride(from:0,to:pixels.count,by:4) { pixels.swapAt(i,i+2) }
                        pixels.withUnsafeBufferPointer { bitmap.bitmapData!.update(from:$0.baseAddress!,count:pixels.count) }
                        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/private/tmp/luma-cyber-beams-\(Int(strength*100)).png"))
                    }
                    // Matched band levels and identical time isolate the musical beat from ring motion.
                    for (name,beat) in [("steady",Float(0)),("beat",Float(1))] {
                        let width=384,height=680
                        var pixels=try renderStage(0.45,width:width,height:height,composite:true,beat:beat)
                        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:width*4,bitsPerPixel:32)!
                        for i in stride(from:0,to:pixels.count,by:4) { pixels.swapAt(i,i+2) }
                        pixels.withUnsafeBufferPointer { bitmap.bitmapData!.update(from:$0.baseAddress!,count:pixels.count) }
                        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/private/tmp/luma-cyber-beams-\(name).png"))
                    }
                }
            }
            if isHalo3D {
                // Isolate projection and person occlusion from the image, waveform and beams.
                let haloSource = source + """
                fragment float4 haloTestFragment(VertexOut in [[stage_in]],constant Uniforms& u [[buffer(0)]],device const uint* bgPixels [[buffer(2)]]) {
                    float2 imageSize=float2(bgPixels[0],bgPixels[1]);
                    float sceneSize=max(u.resolution.x/imageSize.x,u.resolution.y/imageSize.y)*imageSize.y;
                    float2 pixel=fxHalo3DPosition(in.position.xy,u.resolution,imageSize);
                    float3 color=renderEffect(pixel,float2(sceneSize),u.time,u.intensity,u.audio,u.motion);
                    color*=fxHalo3DVisibility(in.position.xy,u.resolution,imageSize,u.background.x);
                    return float4(color,1);
                }
                """
                let haloLibrary = try device.makeLibrary(source:haloSource,options:nil)
                let haloDescriptor = MTLRenderPipelineDescriptor()
                haloDescriptor.vertexFunction = haloLibrary.makeFunction(name:"effectVertex")
                haloDescriptor.fragmentFunction = haloLibrary.makeFunction(name:"haloTestFragment")
                haloDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
                let haloPipeline = try device.makeRenderPipelineState(descriptor:haloDescriptor)
                func renderHalo(_ strength:Float = 0,width:Int,height:Int,at time:Float = 2.4,occlusion:Bool = false,composite:Bool = false,backgroundVisible:Bool = true,fine:Float = 0,beams:Bool = false,band:Int? = nil) throws -> [UInt8] {
                    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:width,height:height,mipmapped:false)
                    desc.storageMode = .shared;desc.usage = [.renderTarget]
                    let texture = device.makeTexture(descriptor:desc)!
                    let pass = MTLRenderPassDescriptor();pass.colorAttachments[0].texture = texture;pass.colorAttachments[0].storeAction = .store
                    let command = queue.makeCommandBuffer()!,encoder = command.makeRenderCommandEncoder(descriptor:pass)!
                    var u = RenderUniforms(resolution:SIMD2(Float(width),Float(height)),time:time,intensity:1.8)
                    u.background.x = (composite ? backgroundVisible : occlusion) ? 1 : 0
                    u.audio = SIMD4(repeating:strength*1.35)
                    if let band = band { u.audio = .zero;u.audio[band] = strength*1.35 }
                    // No beat or beams: isolate each band's scatter and the center spectrum.
                    u.motion.z = fine>0 || beams ? 1 : 0
                    let spectrum = [Float](repeating:0,count:32)+[Float](repeating:fine,count:256)
                    encoder.setRenderPipelineState(composite ? pipeline : haloPipeline)
                    encoder.setFragmentBytes(&u,length:MemoryLayout<RenderUniforms>.stride,index:0)
                    spectrum.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!,length:$0.count,index:1) }
                    encoder.setFragmentBuffer(background,offset:0,index:2)
                    encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
                    encoder.endEncoding();command.commit();command.waitUntilCompleted()
                    if let error = command.error { throw error }
                    var pixels = [UInt8](repeating:0,count:width*height*4)
                    texture.getBytes(&pixels,bytesPerRow:width*4,from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)
                    return pixels
                }
                func brightness(_ pixels:[UInt8],_ x:Int,_ y:Int,_ width:Int)->Int {
                    let index=(y*width+x)*4
                    return Int(max(pixels[index],max(pixels[index+1],pixels[index+2])))
                }
                func saveHalo(_ pixels:[UInt8],width:Int,height:Int,name:String) throws {
                    var rgba=pixels
                    for i in stride(from:0,to:rgba.count,by:4) { rgba.swapAt(i,i+2) }
                    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:width*4,bitsPerPixel:32)!
                    rgba.withUnsafeBufferPointer { bitmap.bitmapData!.update(from:$0.baseAddress!,count:rgba.count) }
                    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/private/tmp/luma-halo-3d-\(name).png"))
                }
                for (width,height) in [(960,540),(512,512),(384,680)] {
                    let full=try renderHalo(width:width,height:height)
                    if CommandLine.arguments.contains("--previews") { try saveHalo(full,width:width,height:height,name:"black-\(width)") }
                    let masked=try renderHalo(width:width,height:height,occlusion:true)
                    let weak=try renderHalo(0.25,width:width,height:height)
                    let loud=try renderHalo(1,width:width,height:height)
                    let scale=max(Float(width)/2548,Float(height)/1438)
                    let scene=scale*1438, cy=Float(height)*0.5+0.285*scene
                    var x0=width,x1=0,y0=height,y1=0,near=0,far=0,hidden=0,front=0
                    var weakBloom=0,loudBloom=0
                    for y in 0..<height { for x in 0..<width {
                        let light=brightness(full,x,y,width)
                        if light>160 {
                            x0=min(x0,x);x1=max(x1,x);y0=min(y0,y);y1=max(y1,y)
                            let depth=Int(abs(Float(y)+0.5-cy))
                            if Float(y)+0.5>cy { near=max(near,depth) } else { far=max(far,depth) }
                        }
                        if brightness(masked,x,y,width)+30<light { hidden += 1;precondition(Float(y)<cy,"Only the rear arc may be hidden by the person") }
                        if Float(y)>cy && light>160 { front += 1;precondition(brightness(masked,x,y,width)==light,"Front arc must pass in front of the person") }
                        let original=brightness(full,x,y,width)
                        if original<24 && brightness(weak,x,y,width)>32 { weakBloom += 1 }
                        if original<24 && brightness(loud,x,y,width)>32 { loudBloom += 1 }
                    } }
                    let ratio=Float(y1-y0)/Float(x1-x0)
                    print("3D halo metrics \(width)x\(height): bounds \(x0),\(y0)–\(x1),\(y1), ratio \(ratio), near/far \(near)/\(far), hidden \(hidden), bloom \(weakBloom)/\(loudBloom)");fflush(stdout)
                    precondition(ratio>0.055 && ratio<0.20,"3D halo must retain a shallow perspective projection while tilting")
                    precondition(abs(Float(y0+y1)*0.5-cy)<scene*0.012,"Halo must follow the person's source-image anchor")
                    if width>height { precondition(near>far,"Perspective must enlarge the near arc") }
                    precondition(hidden>3 && front>100,"Rear arc must be occluded while the front arc remains visible")
                    precondition(loudBloom>weakBloom+50,"3D scatter must visibly expand with music")
                    let later=try renderHalo(width:width,height:height,at:10.4)
                    let movingPixels=zip(full,later).enumerated().filter { $0.offset%4 != 3 && abs(Int($0.element.0)-Int($0.element.1))>32 }.count
                    precondition(movingPixels>150,"3D contour must visibly precess and undulate over time")
                    for band in 1...3 {
                        let single=try renderHalo(1,width:width,height:height,band:band)
                        precondition(single != full && single != loud,"Each of the three bands must independently drive its own scatter")
                    }
                    let noMeter=try renderHalo(width:width,height:height,composite:true,backgroundVisible:false)
                    let meter=try renderHalo(width:width,height:height,composite:true,backgroundVisible:false,fine:1)
                    let musicNoBeams=try renderHalo(0.45,width:width,height:height,composite:true,backgroundVisible:false)
                    let musicBeams=try renderHalo(0.45,width:width,height:height,composite:true,backgroundVisible:false,beams:true)
                    let beamGain=zip(musicNoBeams,musicBeams).enumerated().reduce(0) { total,item in
                        total + (item.offset%4 == 3 ? 0 : max(0,Int(item.element.1)-Int(item.element.0)))
                    }
                    precondition(beamGain>20000,"3D effect must visibly add its brighter audio beams")
                    precondition(noMeter==full,"Hiding the background must restore complete rings without a person mask")
                    precondition(meter != noMeter,"3D halo must retain the independent fine spectrum")
                    for y in 0..<height { for x in 0..<width {
                        if abs((Float(x)+0.5-Float(width)*0.5)/Float(min(width,height)))>0.075 || abs((Float(y)+0.5-Float(height)*0.30)/Float(min(width,height)))>0.17 {
                            let index=(y*width+x)*4
                            precondition(meter[index..<index+4]==noMeter[index..<index+4],"Fine spectrum must stay in the upper viewport")
                        }
                    } }
                    if CommandLine.arguments.contains("--previews") {
                        try saveHalo(loud,width:width,height:height,name:"scatter-\(width)")
                        try saveHalo(later,width:width,height:height,name:"tilted-\(width)")
                        try saveHalo(try renderHalo(width:width,height:height,composite:true),width:width,height:height,name:"stage-\(width)")
                        try saveHalo(try renderHalo(1,width:width,height:height,composite:true,fine:1),width:width,height:height,name:"music-\(width)")
                    }
                    print("PASS: 3D projection, source-aligned crop, rear-person occlusion, three-band scatter, fine spectrum and background toggle \(width)x\(height)")
                }
            }
            // The background toggle changes only compositing: black effect regions show the image;
            // switching it off removes the PNG while retaining audio beams when audio is active.
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:512,height:512,mipmapped:false)
            desc.storageMode = .shared; desc.usage = [.renderTarget]
            let texture = device.makeTexture(descriptor:desc)!
            let pass = MTLRenderPassDescriptor();pass.colorAttachments[0].texture = texture;pass.colorAttachments[0].storeAction = .store
            let command = queue.makeCommandBuffer()!, encoder = command.makeRenderCommandEncoder(descriptor:pass)!
            var params = RenderUniforms(resolution:SIMD2(512,512),time:2.4,intensity:isRing ? 1.8 : 1)
            params.background.x = 1
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&params,length:MemoryLayout<RenderUniforms>.stride,index:0)
            var zeros = [Float](repeating:0,count:288)
            zeros.withUnsafeMutableBytes { encoder.setFragmentBytes($0.baseAddress!,length:$0.count,index:1) }
            encoder.setFragmentBuffer(background,offset:0,index:2)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
            encoder.endEncoding();command.commit();command.waitUntilCompleted()
            if let error = command.error { throw error }
            var pixels = [UInt8](repeating:0,count:512*512*4)
            texture.getBytes(&pixels,bytesPerRow:512*4,from:MTLRegionMake2D(0,0,512,512),mipmapLevel:0)
            precondition(pixels != silentPixels,"Background toggle must change the composition")
            if !isHalo3D { precondition(zip(pixels,silentPixels).allSatisfy { Int($0.0)+1 >= Int($0.1) },"Background must preserve effect brightness") }
            // At the center the ring contributes zero; compare GPU sampling against the PNG's four center texels.
            if isRing {
                let bytes = [UInt8](backgroundData)
                func word(_ offset:Int)->Int { Int(bytes[offset]) | Int(bytes[offset+1])<<8 | Int(bytes[offset+2])<<16 | Int(bytes[offset+3])<<24 }
                let width = word(0), height = word(4)
                let scale = max(512.0/Double(width),512.0/Double(height))
                let sx = (256.5-256)/scale+Double(width)/2-0.5
                let sy = (256.5-256)/scale+Double(height)/2-0.5
                let x = Int(sx), y = Int(sy), fx = sx-Double(x), fy = sy-Double(y)
                for channel in 0..<3 {
                    func sample(_ dx:Int,_ dy:Int)->Double { Double(bytes[8+((y+dy)*width+x+dx)*4+channel]) }
                    let top = sample(0,0)*(1-fx)+sample(1,0)*fx
                    let bottom = sample(0,1)*(1-fx)+sample(1,1)*fx
                    let expected = top*(1-fy)+bottom*fy
                    precondition(abs(Double(pixels[(256*512+256)*4+2-channel])-expected)<2,"Background aspect-fill sampling must match source pixels")
                }
            }
            if CommandLine.arguments.contains("--previews") && isRing {
                let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:512,pixelsHigh:512,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:512*4,bitsPerPixel:32)!
                for i in stride(from:0,to:pixels.count,by:4) { pixels.swapAt(i,i+2) }
                pixels.withUnsafeBufferPointer { bitmap.bitmapData!.update(from:$0.baseAddress!,count:pixels.count) }
                try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/private/tmp/luma-background.png"))
            }
            print("PASS: background toggle, aspect-fill sampling and additive light composition")
            print("PASS: \(url.lastPathComponent) compiled, rendered and reacted to audio uniforms")
        }
    }
}
