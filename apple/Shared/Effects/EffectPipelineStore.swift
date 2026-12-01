import Metal
import Foundation

/// Owns all compilation and cached pipeline lifetimes on one serial queue.
final class EffectPipelineStore {
    private let device: MTLDevice
    private let pixelFormat: MTLPixelFormat
    private let compilationQueue = DispatchQueue(label: "studio.luma.effects.compilation", qos: .userInitiated)
    private var cache: [String: MTLRenderPipelineState] = [:]

    init(device: MTLDevice, pixelFormat: MTLPixelFormat) {
        self.device = device
        self.pixelFormat = pixelFormat
    }

    func initialPipeline(for effect: EffectDefinition) throws -> MTLRenderPipelineState {
        try compilationQueue.sync { try pipeline(for: effect) }
    }

    func load(_ effect: EffectDefinition, completion: @escaping (Result<MTLRenderPipelineState, Error>) -> Void) {
        compilationQueue.async {
            let result = Result { try self.pipeline(for: effect) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func pipeline(for effect: EffectDefinition) throws -> MTLRenderPipelineState {
        if let pipeline = cache[effect.id] { return pipeline }
        guard let url = Bundle.main.url(forResource: effect.shader, withExtension: "metal", subdirectory: "Effects") else {
            throw NSError(domain: "Luma", code: 2, userInfo: [NSLocalizedDescriptionKey: "缺少特效文件：\(effect.name)"])
        }
        let source = try String(contentsOf: url, encoding: .utf8)
        let library = try device.makeLibrary(source: source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "effectVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "effectFragment")
        descriptor.colorAttachments[0].pixelFormat = pixelFormat
        let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        cache[effect.id] = pipeline
        return pipeline
    }
}
