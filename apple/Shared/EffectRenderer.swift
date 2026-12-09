import Foundation
import MetalKit

struct RenderUniforms {
    var resolution: SIMD2<Float>
    var time: Float
    var intensity: Float
    var audio = SIMD4<Float>.zero
    var motion = SIMD4<Float>.zero
    var background = SIMD4<Float>.zero
}

// Track each band's local loudness so sustained music leaves headroom for its accents.
struct RingLightDynamics {
    private var average: Float = 0
    private var peak: Float = 0.06

    static func gain(_ level: Float, sensitivity: Float) -> Float {
        let x = min(max(level, 0), 1)
        let gain = min(max(sensitivity, 0.5), 2.5)
        return x * gain / (1 + (gain - 1) * x)
    }

    mutating func target(level: Float, sensitivity: Float, delta: Float) -> Float {
        let level = min(max(level, 0), 1)
        let dt = max(delta, 0)
        average += (level - average) * (1 - exp(-dt / 0.35))
        let accent = max(0, level - average)
        peak = max(0.06, max(accent, peak * exp(-dt / 0.8)))
        let contrast = accent / (0.06 + peak)
        let body = Self.gain(level, sensitivity: sensitivity)
        let transient = Self.gain(contrast, sensitivity: sensitivity)
        return 1.35 * (0.35 * body + 0.65 * transient)
    }
}

// Shared by macOS and iOS. Falling light accelerates at a constant rate instead of leaving an exponential tail.
enum RingLightResponse {
    static func follow(_ current: Float, target: Float, delta: Float, releaseSpeed: inout Float) -> Float {
        guard delta > 0 else { return current }
        if target >= current {
            releaseSpeed = 3
            let strength = min(max(target / 1.35, 0), 1)
            let attack: Float = 0.016 - 0.008 * strength
            return current + (target - current) * (1 - exp(-delta / attack))
        }
        let acceleration: Float = 45
        let step = releaseSpeed * delta + 0.5 * acceleration * delta * delta
        releaseSpeed += acceleration * delta
        return max(target, current - step)
    }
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
    private let backgroundPixels: [MTLBuffer]
    var backgroundEnabled = true
    var intensity: Float = 1
    var audioFeatures = AudioFeatures.silent
    var audioEnabled = false
    var audioSensitivity: Float = 1.5
    private var audioLevels = SIMD4<Float>.zero
    private var audioReleaseSpeed = SIMD4<Float>(repeating: 3)
    private var ringDynamics = [RingLightDynamics](repeating: RingLightDynamics(), count: 4)
    private var audioBeat: Float = 0
    private var audioDrive: Float = 0
    private var spectrum = [Float](repeating: 0, count: 288)
    var running = true { didSet { lastTick = CACurrentMediaTime() } }

    init(view: MTKView, effect: EffectDefinition = EffectDefinition.all[0]) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw NSError(domain: "Luma", code: 1, userInfo: [NSLocalizedDescriptionKey: "设备不支持 Metal"])
        }
        var backgrounds = [MTLBuffer]()
        for name in ["bg", "cyber-1", "cyber-2", "cyber-3", "cyber-4", "cyber-5"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "rgba", subdirectory: "Background") else {
                throw NSError(domain: "Luma", code: 2, userInfo: [NSLocalizedDescriptionKey: "缺少背景资源：\(name)"])
            }
            let data = try Data(contentsOf: url)
            guard data.count >= 8, let buffer = data.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else {
                throw NSError(domain: "Luma", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法载入背景：\(name)"])
            }
            backgrounds.append(buffer)
        }
        self.backgroundPixels = backgrounds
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
                if effect.id == "cyber" { self.backgroundEnabled = true }
                self.audioReleaseSpeed = SIMD4(repeating: 3)
                for i in self.ringDynamics.indices { self.ringDynamics[i] = RingLightDynamics() }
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
        params.background.x = backgroundEnabled ? 1 : 0
        params.audio = audioLevels
        params.motion = SIMD4(audioBeat, audioDrive, audioEnabled ? 1 : 0, 0)
        encoder.setFragmentBuffer(currentBackground(), offset: 0, index: 2)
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
            audioReleaseSpeed = SIMD4(repeating: 3)
            for i in ringDynamics.indices { ringDynamics[i] = RingLightDynamics() }
            for i in spectrum.indices { spectrum[i] = 0 }
            return
        }
        guard running else { return }
        let stale = ProcessInfo.processInfo.systemUptime - audioFeatures.timestamp > 0.25
        let source = effect.ringAudio ? audioFeatures.rawLevels : audioFeatures.levels
        for i in 0..<4 {
            if effect.ringAudio {
                let target = ringDynamics[i].target(level: stale ? 0 : source[i], sensitivity: audioSensitivity, delta: delta)
                audioLevels[i] = RingLightResponse.follow(audioLevels[i], target: target, delta: delta, releaseSpeed: &audioReleaseSpeed[i])
            } else {
                let target = stale ? 0 : min(1.35, source[i] * audioSensitivity)
                audioReleaseSpeed[i] = 3
                audioLevels[i] += (target - audioLevels[i]) * (1 - exp(-delta / 0.028))
            }
        }
        let beat = effect.ringAudio
            ? RingLightDynamics.gain(audioFeatures.beat, sensitivity: audioSensitivity)
            : min(1, audioFeatures.beat * audioSensitivity)
        audioBeat = stale ? audioBeat * exp(-delta / 0.13) : beat
        for i in 0..<32 {
            if effect.ringAudio {
                spectrum[i] = stale ? 0 : audioFeatures.spectrum[i]
            } else {
                let target = stale ? 0 : min(1.25, audioFeatures.spectrum[i] * audioSensitivity)
                spectrum[i] += (target - spectrum[i]) * (1 - exp(-delta / 0.028))
            }
        }
        for i in 0..<256 {
            let target = stale ? 0 : RingLightDynamics.gain(audioFeatures.detailedSpectrum[i], sensitivity: audioSensitivity)
            let index = 32+i
            let tau: Float = target > spectrum[index] ? 0.008 : 0.045
            spectrum[index] += (target-spectrum[index])*(1-exp(-delta/tau))
        }
        audioDrive += delta * (audioLevels.x * 1.5 + audioLevels.y * 2 + audioBeat * 1.4)
    }

    private func currentBackground() -> MTLBuffer {
        guard effect.id == "cyber" else { return backgroundPixels[0] }
        let strength = audioEnabled ? min(max(audioLevels.x / 1.35, 0), 1) : 0
        return backgroundPixels[1 + min(4, Int(strength * 5))]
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
        u.background.x = backgroundEnabled ? 1 : 0
        u.audio = audioLevels
        u.motion = SIMD4(audioBeat, audioDrive, audioEnabled ? 1 : 0, 0)
        encoder.setFragmentBuffer(currentBackground(), offset: 0, index: 2)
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
