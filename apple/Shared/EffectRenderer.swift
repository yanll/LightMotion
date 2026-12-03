import Foundation
import MetalKit

struct RenderUniforms {
    var resolution: SIMD2<Float>
    var time: Float
    var intensity: Float
    var audio = SIMD4<Float>.zero
    var motion = SIMD4<Float>.zero
}

final class EffectRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private(set) var pipeline: MTLRenderPipelineState
    private(set) var effect: EffectDefinition
    private let pipelineStore: EffectPipelineStore
    private var selectionGeneration = 0
    private let inflight = DispatchSemaphore(value: 3)
    private var lastTick: CFTimeInterval = CACurrentMediaTime()
    private var elapsed: Float = 0
    var intensity: Float = 1
    var audioFeatures = AudioFeatures.silent
    var audioEnabled = false
    var audioSensitivity: Float = 1.5
    private var audioLevels = SIMD4<Float>.zero
    private var audioBeat: Float = 0
    private var audioDrive: Float = 0
    private var spectrum = [Float](repeating: 0, count: 32)
    var running = true { didSet { lastTick = CACurrentMediaTime() } }

    init(view: MTKView, effect: EffectDefinition = EffectDefinition.all[0]) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw NSError(domain: "Luma", code: 1, userInfo: [NSLocalizedDescriptionKey: "设备不支持 Metal"])
        }
        self.device = device
        self.queue = queue
        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        view.autoResizeDrawable = true
        view.framebufferOnly = true
        self.effect = effect
        self.pipelineStore = EffectPipelineStore(device: device, pixelFormat: view.colorPixelFormat)
        self.pipeline = try pipelineStore.initialPipeline(for: effect)
        super.init()
        view.delegate = self
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 120
    }

    // Compile off the UI thread. The generation check discards stale rapid selections.
    func select(_ effect: EffectDefinition, completion: @escaping (Result<Void, Error>) -> Void) {
        selectionGeneration += 1
        let generation = selectionGeneration
        pipelineStore.load(effect) { [weak self] result in
            guard let self = self, generation == self.selectionGeneration else { return }
            switch result {
            case .success(let pipeline):
                self.pipeline = pipeline
                self.effect = effect
                self.elapsed = 0
                self.lastTick = CACurrentMediaTime()
                completion(.success(()))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard inflight.wait(timeout: .now()) == .success else { return }
        guard let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor,
              let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            inflight.signal(); return
        }
        let now = CACurrentMediaTime()
        let dt = Float(min(max(now - lastTick, 0), 0.1))
        if running { elapsed += dt }
        lastTick = now
        updateAudio(delta: dt)
        var params = RenderUniforms(resolution: SIMD2(Float(drawable.texture.width), Float(drawable.texture.height)), time: elapsed, intensity: intensity)
        params.audio = audioLevels
        params.motion = SIMD4(audioBeat, audioDrive, audioEnabled ? 1 : 0, 0)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&params, length: MemoryLayout<RenderUniforms>.stride, index: 0)
        spectrum.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(drawable)
        let semaphore = inflight
        command.addCompletedHandler { _ in semaphore.signal() }
        command.commit()
    }

    private func updateAudio(delta: Float) {
        guard audioEnabled else {
            audioLevels = .zero; audioBeat = 0
            for i in spectrum.indices { spectrum[i] = 0 }
            return
        }
        guard running else { return }
        let stale = ProcessInfo.processInfo.systemUptime - audioFeatures.timestamp > 0.25
        for i in 0..<4 {
            let target = stale ? 0 : min(1.35, audioFeatures.levels[i] * audioSensitivity)
            let blend: Float
            if effect.id == "breathing-ring" {
                let strength = min(max(target / 1.35, 0), 1)
                let attack = 0.055 - strength * 0.040
                let timeConstant = target > audioLevels[i] ? attack : 0.62
                blend = 1 - exp(-delta / timeConstant)
            } else {
                blend = 1 - exp(-delta / 0.028)
            }
            audioLevels[i] += (target - audioLevels[i]) * blend
        }
        audioBeat = stale ? audioBeat * exp(-delta / 0.13) : min(1, audioFeatures.beat * audioSensitivity)
        for i in spectrum.indices {
            let target = stale ? 0 : min(1.25, audioFeatures.spectrum[i] * audioSensitivity)
            let blend = 1 - exp(-delta / 0.028)
            spectrum[i] += (target - spectrum[i]) * blend
        }
        audioDrive += delta * (audioLevels.x * 1.5 + audioLevels.y * 2 + audioBeat * 1.4)
    }

    #if os(macOS)
    // Deterministic, real GPU render for visual verification and exported previews.
    func snapshot(to url: URL, time: Float, width: Int = 1440, height: Int = 1080) throws {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        desc.storageMode = .shared; desc.usage = [.renderTarget]
        let texture = device.makeTexture(descriptor: desc)!
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let cmd = queue.makeCommandBuffer()!
        let encoder = cmd.makeRenderCommandEncoder(descriptor: pass)!
        var u = RenderUniforms(resolution: SIMD2(Float(width),Float(height)), time: time, intensity: intensity)
        u.audio = audioLevels
        u.motion = SIMD4(audioBeat, audioDrive, audioEnabled ? 1 : 0, 0)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<RenderUniforms>.stride,index: 0)
        spectrum.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding(); cmd.commit(); cmd.waitUntilCompleted()
        if let error = cmd.error { throw error }
        var bytes = [UInt8](repeating: 0,count: width*height*4)
        texture.getBytes(&bytes, bytesPerRow: width*4, from: MTLRegionMake2D(0,0,width,height), mipmapLevel: 0)
        for i in stride(from: 0,to: bytes.count,by: 4) { bytes.swapAt(i,i+2) }
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:width*4,bitsPerPixel:32)!
        bytes.withUnsafeBufferPointer { rep.bitmapData!.update(from:$0.baseAddress!,count:bytes.count) }
        try rep.representation(using:.png,properties:[:])!.write(to:url)
    }
    #endif
}
