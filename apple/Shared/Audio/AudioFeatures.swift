import Foundation

/// Platform-neutral input to all visual effects. No PCM leaves the audio module.
struct AudioFeatures {
    /// RMS energy, bass (35–220 Hz), mid (220–2500 Hz), treble (2500–14000 Hz).
    var levels = SIMD4<Float>.zero
    var beat: Float = 0
    var spectrum = [Float](repeating: 0, count: 32)
    var rmsDB: Float = -120
    var timestamp: TimeInterval = 0
    /// Compressed, gated FFT levels before temporal smoothing, for fast light response.
    var rawLevels = SIMD4<Float>.zero
    /// Instant 256-band logarithmic spectrum for the fine center waveform; the panel keeps its 32 bands.
    var detailedSpectrum = [Float](repeating: 0, count: 256)
    static let silent = AudioFeatures()
}

/// Platform capture backends publish the same feature snapshot to the shared renderer.
protocol AudioSignalCapture: AnyObject {
    var onFeatures: ((AudioFeatures) -> Void)? { get set }
    var onState: ((Bool, String) -> Void)? { get set }
    func start()
    func stop()
    func shutdown()
}
