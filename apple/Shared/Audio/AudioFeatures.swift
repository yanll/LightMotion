import Foundation

/// Platform-neutral input to all visual effects. No PCM leaves the audio module.
struct AudioFeatures {
    /// RMS energy, bass (35–220 Hz), mid (220–2500 Hz), treble (2500–14000 Hz).
    var levels = SIMD4<Float>.zero
    var beat: Float = 0
    var spectrum = [Float](repeating: 0, count: 32)
    var rmsDB: Float = -120
    var timestamp: TimeInterval = 0
    static let silent = AudioFeatures()
}
