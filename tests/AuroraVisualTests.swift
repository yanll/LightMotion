import AppKit
import Metal

struct AuroraUniforms {
    var resolution: SIMD2<Float>
    var time: Float
    var intensity: Float
    var audio: SIMD4<Float>
    var motion: SIMD4<Float>
    var background = SIMD4<Float>.zero
}

@main
enum AuroraVisualTests {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let source = try String(contentsOf: root.appendingPathComponent("apple/Resources/Effects/Aurora.metal"), encoding: .utf8)
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            fatalError("Metal GPU unavailable")
        }
        let library = try device.makeLibrary(source: source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "effectVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "effectFragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let width = 640, height = 480
        let backgroundWords: [UInt32] = [1, 1, 0]
        let background = device.makeBuffer(bytes: backgroundWords, length: backgroundWords.count * 4)!
        let spectrum = [Float](repeating: 0, count: 288)

        func render(_ name: String, beat: Float, audio: SIMD4<Float>) throws -> [UInt8] {
            let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            textureDescriptor.storageMode = .shared
            textureDescriptor.usage = [.renderTarget]
            let texture = device.makeTexture(descriptor: textureDescriptor)!
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            let command = queue.makeCommandBuffer()!
            let encoder = command.makeRenderCommandEncoder(descriptor: pass)!
            var uniforms = AuroraUniforms(resolution: SIMD2(Float(width), Float(height)), time: 2.4, intensity: 1.8, audio: audio, motion: SIMD4(beat, 0, beat > 0 ? 1 : 0, 0))
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<AuroraUniforms>.stride, index: 0)
            spectrum.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
            encoder.setFragmentBuffer(background, offset: 0, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            command.commit()
            command.waitUntilCompleted()
            if let error = command.error { throw error }
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            if CommandLine.arguments.contains("--previews") {
                for index in stride(from: 0, to: pixels.count, by: 4) { pixels.swapAt(index, index + 2) }
                let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32)!
                pixels.withUnsafeBufferPointer { image.bitmapData!.update(from: $0.baseAddress!, count: pixels.count) }
                try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "/private/tmp/luma-aurora-\(name).png"))
                for index in stride(from: 0, to: pixels.count, by: 4) { pixels.swapAt(index, index + 2) }
            }
            return pixels
        }

        let music = SIMD4<Float>(0.5, 0.55, 0.3, 0.2)
        let silent = try render("silent", beat: 0, audio: .zero)
        let resting = try render("resting", beat: 0, audio: music)
        let onset = try render("onset", beat: 0.65, audio: music)
        let traveling = try render("traveling", beat: 0.18, audio: music)
        precondition(onset != traveling && onset != silent, "Beat must change the aurora")
        func motionCenter(_ pixels: [UInt8]) -> Double {
            var weighted = 0.0, total = 0.0
            for y in 90..<390 {
                for x in 0..<width {
                    let index = (y * width + x) * 4
                    let change = (0..<3).reduce(0) { $0 + abs(Int(pixels[index + $1]) - Int(resting[index + $1])) }
                    weighted += Double(x * change)
                    total += Double(change)
                }
            }
            return weighted / max(total, 1)
        }
        precondition(motionCenter(traveling) > motionCenter(onset) + 100, "Beat wave must travel from left to right")
        let edgeEnergy = (0..<width).reduce(0) { total, x in
            let top = x * 4
            let bottom = ((height - 1) * width + x) * 4
            return total + (0..<3).reduce(0) { $0 + Int(silent[top + $1]) + Int(silent[bottom + $1]) }
        }
        let middleEnergy = (0..<width).reduce(0) { total, x in
            let index = ((height / 2) * width + x) * 4
            return total + (0..<3).reduce(0) { $0 + Int(silent[index + $1]) }
        }
        precondition(edgeEnergy * 4 < middleEnergy, "Curtain must fade into the dark stage")
        let channels = (0..<3).map { channel in
            stride(from: 0, to: onset.count, by: 4).reduce(0) { $0 + Int(onset[$1 + channel]) }
        }
        precondition(channels.allSatisfy { $0 > 100_000 }, "Red, green, and blue must all be visible")
        print("PASS: Aurora renders fading RGB curtains and a left-to-right beat wave")
    }
}
