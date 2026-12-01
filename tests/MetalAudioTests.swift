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
            for music in [false, true] {
                let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 512, height: 512, mipmapped: false)
                desc.storageMode = .shared; desc.usage = [.renderTarget]
                let texture = device.makeTexture(descriptor: desc)!
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                let command = queue.makeCommandBuffer()!
                let encoder = command.makeRenderCommandEncoder(descriptor: pass)!
                var params = RenderUniforms(resolution: SIMD2(512, 512), time: 2.4, intensity: 1)
                if music { params.audio = SIMD4(0.7, 0.9, 0.55, 0.6); params.motion = SIMD4(0.8, 3, 1, 0) }
                let spectrum = (0..<32).map { i -> Float in music ? Float(0.4 + 0.35 * sin(Double(i) * 0.4)) : 0 }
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
            }
            precondition(hashes[0] != hashes[1], "Audio parameters must change the rendered effect")
            print("PASS: \(url.lastPathComponent) compiled, rendered and reacted to audio uniforms")
        }
    }
}
