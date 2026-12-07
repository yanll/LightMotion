import Metal
import Foundation

@main
struct MetalAudioTests {
    static func main() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            print("UNAVAILABLE: Metal GPU is not accessible in this execution session.")
            exit(77)
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let shaders = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("apple/Resources/Effects"), includingPropertiesForKeys: nil).filter { $0.pathExtension == "metal" }
        for url in shaders {
            let library = try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "effectVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "effectFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            var hashes = [UInt64]()
            var outerLightPixels = [Int]()
            var innerLightPixels = [Int]()
            var outerBrightness = [UInt8]()
            let isRing = url.lastPathComponent == "BreathingRing.metal"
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
                let spectrum = (0..<32).map { i -> Float in strength * Float(0.4 + 0.35 * sin(Double(i) * 0.4)) }
                encoder.setRenderPipelineState(pipeline)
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
                if isRing {
                    var outerCount = 0
                    var innerCount = 0
                    var outerPeak: UInt8 = 0
                    for y in 0..<512 {
                        for x in 0..<512 {
                            let r = hypot((Float(x) + 0.5 - 256) / 512, (Float(y) + 0.5 - 256) / 512)
                            let offset = (y * 512 + x) * 4
                            let brightness = max(pixels[offset], max(pixels[offset + 1], pixels[offset + 2]))
                            if r < 0.16 { precondition(brightness == 0, "Scatter must preserve the black center") }
                            if r > 0.165 && r < 0.19 && brightness > 16 { innerCount += 1 }
                            if r > 0.32 && brightness > 24 { outerCount += 1 }
                            if r > 0.30 { outerPeak = max(outerPeak, brightness) }
                        }
                    }
                    outerLightPixels.append(outerCount)
                    innerLightPixels.append(innerCount)
                    outerBrightness.append(outerPeak)
                }
            }
            precondition(hashes[0] != hashes[1], "Audio parameters must change the rendered effect")
            if isRing {
                precondition(outerLightPixels[0] == 0, "Silence must have no wide scatter")
                precondition(outerLightPixels[2] > outerLightPixels[1] + 1000, "Strong music must visibly expand scattered light")
                precondition(innerLightPixels[0] == 0 && innerLightPixels[2] > 500, "Audio scatter must reach a small part of the inner black rim")
                precondition(outerBrightness[2] > 160 && outerBrightness[2] < 200, "Bloom must remain visibly bright while leaving headroom for the three filaments at maximum light level")
                print("PASS: ring scatter stays balanced at maximum light level, expands outside and gently inside, and preserves the black center (outer pixels: \(outerLightPixels), inner pixels: \(innerLightPixels), outer brightness: \(outerBrightness))")
            }
            print("PASS: \(url.lastPathComponent) compiled, rendered and reacted to audio uniforms")
        }
    }
}
