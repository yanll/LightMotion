import Accelerate
import Foundation

/// Serial-queue DSP: a Hann-windowed FFT, logarithmic spectrum and onset detector.
/// Setup/work buffers are reused; PCM capture never performs FFT or allocates.
final class SpectrumAnalyzer {
    static let size = 2048
    private static let panelEdges = (0...32).map { 35 * pow(400, Double($0) / 32) }
    private static let fineEdges = (0...256).map { 35 * pow(400, Double($0) / 256) }
    private let setup: FFTSetup
    private var window = [Float](repeating: 0, count: size)
    private var real = [Float](repeating: 0, count: size)
    private var imaginary = [Float](repeating: 0, count: size)
    private var power = [Float](repeating: 0, count: size / 2)
    private var previous = [Float](repeating: 0, count: 32)
    private var smoothed = [Float](repeating: 0, count: 32)
    private var levels = SIMD4<Float>.zero
    private var lastTime: TimeInterval = 0
    private var lastOnset: TimeInterval = -1
    private var fluxAverage: Float = 0.02
    private var bassAverage: Float = 0
    private var previousBass: Float = 0
    private var beat: Float = 0
    private var normalization: Float = 0

    init() {
        setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
        vDSP_hann_window(&window, vDSP_Length(Self.size), Int32(vDSP_HANN_NORM))
        normalization = 2 / window.reduce(0, +)
    }
    deinit { vDSP_destroy_fftsetup(setup) }

    func analyze(_ samples: [Float], sampleRate: Double, timestamp: TimeInterval) -> AudioFeatures {
        precondition(samples.count == Self.size && sampleRate > 0)
        let dt = Float(lastTime > 0 ? min(max(timestamp - lastTime, 0.001), 0.2) : 1 / 60)
        lastTime = timestamp
        var rms: Float = 0
        for i in samples.indices {
            let value = samples[i].isFinite ? max(-8, min(samples[i], 8)) : 0
            real[i] = value * window[i]
            imaginary[i] = 0
            rms += value * value
        }
        rms = sqrt(rms / Float(Self.size))
        let db = 20 * log10(max(rms, 0.000001))
        real.withUnsafeMutableBufferPointer { re in
            imaginary.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                vDSP_fft_zip(setup, &split, 1, 11, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(power.count))
            }
        }
        let gate = max(0, min(1, (db + 68) / 12))
        func magnitude(_ lower: Double, _ upper: Double) -> Float {
            let lo = max(1, min(power.count - 1, Int(lower / sampleRate * Double(Self.size))))
            let hi = max(lo, min(power.count - 1, Int(upper / sampleRate * Double(Self.size))))
            var sum: Float = 0
            for i in lo...hi { sum += power[i] }
            return sqrt(max(0, sum)) * normalization
        }
        func compress(_ amplitude: Float) -> Float {
            max(0, min(1, (20 * log10(max(amplitude, 0.000001)) + 62) / 52)) * gate
        }
        func follow(_ old: Float, _ new: Float, attack: Float = 0.025, release: Float = 0.19) -> Float {
            old + (new - old) * (1 - exp(-dt / (new > old ? attack : release)))
        }
        let raw = SIMD4<Float>(compress(rms), compress(magnitude(35, 220)), compress(magnitude(220, 2500)), compress(magnitude(2500, min(14000, sampleRate * 0.48))))
        for i in 0..<4 { levels[i] = follow(levels[i], raw[i]) }
        var flux: Float = 0
        let nyquistLimit = sampleRate * 0.48
        for i in 0..<32 {
            let value = compress(magnitude(Self.panelEdges[i], min(Self.panelEdges[i + 1], nyquistLimit)))
            flux += max(0, value - previous[i]) * value * value
            previous[i] = value
            smoothed[i] = follow(smoothed[i], value, attack: 0.016, release: 0.16)
        }
        // Instant fine spectrum for the center waveform; the 32 panel bands keep their own smoothing.
        var detailed = [Float](repeating: 0, count: 256)
        for i in 0..<256 {
            detailed[i] = compress(magnitude(Self.fineEdges[i], min(Self.fineEdges[i + 1], nyquistLimit)))
        }
        flux /= 32
        let onset = db > -58 && timestamp - lastOnset > 0.19 &&
            ((flux > max(0.035, fluxAverage * 1.85)) || (raw.y > bassAverage + 0.17 && raw.y > previousBass + 0.055 && raw.y > 0.32))
        if onset { beat = 1; lastOnset = timestamp }
        else { beat *= exp(-dt / 0.17) }
        fluxAverage += (flux - fluxAverage) * (1 - exp(-dt / 0.7))
        bassAverage += (raw.y - bassAverage) * (1 - exp(-dt / 0.35))
        previousBass = raw.y
        return AudioFeatures(levels: levels, beat: beat, spectrum: smoothed, rmsDB: db, timestamp: timestamp, rawLevels: raw, detailedSpectrum: detailed)
    }
}
