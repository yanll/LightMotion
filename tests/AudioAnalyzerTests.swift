import Foundation
import CoreAudio

@main
struct AudioAnalyzerTests {
    static func require(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() { fatalError(message) }
    }
    static func tone(frequency: Double, rate: Double) -> AudioFeatures {
        let analyzer = SpectrumAnalyzer()
        var result = AudioFeatures.silent
        for frame in 0..<Int(rate * 2.0 / 512) {
            let samples = (0..<SpectrumAnalyzer.size).map { i in Float(sin(2 * .pi * frequency * Double(frame * 512 + i) / rate)) * 0.18 }
            result = analyzer.analyze(samples, sampleRate: rate, timestamp: 1 + Double(frame * 512) / rate)
        }
        return result
    }
    static func main() {
        for rate in [44100.0, 48000.0, 96000.0] {
            for (frequency, band) in [(90.0, 1), (1000.0, 2), (8000.0, 3)] {
                let result = tone(frequency: frequency, rate: rate)
                for other in 1...3 where other != band {
                    require(result.levels[band] > result.levels[other] + 0.25, "Frequency separation failed: \(frequency) at \(rate): \(result.levels)")
                }
                let strongest = result.spectrum.enumerated().max(by: { $0.element < $1.element })!.offset
                let low = 35 * pow(400, Double(strongest) / 32)
                let high = 35 * pow(400, Double(strongest + 1) / 32)
                require(frequency > low * 0.65 && frequency < high * 1.35, "Incorrect logarithmic spectrum peak")
                let finePeak = result.detailedSpectrum.enumerated().max(by: { $0.element < $1.element })!.offset
                let fineFrequency = 35 * pow(400,(Double(finePeak)+0.5)/256)
                require(abs(fineFrequency-frequency) < max(rate/2048*1.5,frequency*0.06),"Fine spectrum must follow actual FFT frequency")
                require(result.detailedSpectrum[finePeak] > 0.2,"Fine spectrum should react sensitively to audible tones: \(frequency) Hz at \(rate) Hz, peak \(result.detailedSpectrum[finePeak])")
                require(result.beat < 0.01, "A sustained pure tone must not continuously retrigger beats: frequency \(frequency), rate \(rate), beat \(result.beat)")
            }
        }
        let analyzer = SpectrumAnalyzer()
        var peaks = 0
        var previousBeat: Float = 0
        var result = AudioFeatures.silent
        for frame in 0..<340 {
            let start = Double(frame * 512) / 48000
            let samples = (0..<SpectrumAnalyzer.size).map { i -> Float in
                let t = start + Double(i) / 48000
                let phase = t.truncatingRemainder(dividingBy: 0.5)
                return Float(sin(2 * .pi * 80 * t) * exp(-phase * 30)) * 0.65
            }
            result = analyzer.analyze(samples, sampleRate: 48000, timestamp: 1 + start)
            if result.beat > 0.9 && previousBeat < 0.9 { peaks += 1 }
            previousBeat = result.beat
        }
        require(peaks >= 6 && peaks <= 9, "120 BPM kick onsets should be detected without double triggers: \(peaks)")
        let silence = [Float](repeating: 0, count: SpectrumAnalyzer.size)
        for i in 0..<150 { result = analyzer.analyze(silence, sampleRate: 48000, timestamp: 5 + Double(i) / 60) }
        require(result.levels.max() < 0.001 && result.spectrum.max()! < 0.001 && result.beat < 0.001, "Silence must settle without noise-driven pulses")
        require(result.detailedSpectrum.count == 256 && result.detailedSpectrum.allSatisfy { $0 == 0 }, "Fine center spectrum must be independent, 256 bands, and immediately silent")
        require(result.rawLevels == .zero, "Instant FFT levels must become zero without inheriting the display decay")
        var invalid = [Float](repeating: 100, count: SpectrumAnalyzer.size)
        invalid[0] = .nan; invalid[1] = .infinity
        result = analyzer.analyze(invalid, sampleRate: 48000, timestamp: 8)
        require(result.levels.x.isFinite && result.spectrum.allSatisfy { $0.isFinite } && result.detailedSpectrum.allSatisfy { $0.isFinite }, "Invalid/clipped PCM must remain finite")
        testStereoBuffer()
        testRingLightResponse()
        testRingLightBalance()
        require(MemoryLayout<RenderUniforms>.stride == 64, "Metal uniform ABI must be exactly 64 bytes")
        print("PASS: frequency bands at 44.1/48/96 kHz; 32-band spectrum; kick onset detection; sustained tone; silence release; invalid PCM; anti-phase stereo; 64-byte Metal ABI")
    }
    static func testRingLightResponse() {
        for fps in [30, 60, 120] {
            let dt = 1 / Float(fps)
            var value: Float = 0
            var speed: Float = 3
            for _ in 0..<fps / 10 {
                value = RingLightResponse.follow(value, target: 1.35, delta: dt, releaseSpeed: &speed)
            }
            require(value > 1.34, "Ring light must reach strong input within 100 ms at \(fps) fps")
            var previousDrop: Float = 0
            var frames = 0
            while value > 0 && frames < fps {
                let old = value
                value = RingLightResponse.follow(value, target: 0, delta: dt, releaseSpeed: &speed)
                let drop = old - value
                require(value >= 0 && value < old, "Release must be monotonic and never undershoot")
                if value > 0 { require(drop > previousDrop, "Release speed must increase on each falling frame") }
                previousDrop = drop
                frames += 1
            }
            require(value == 0 && Float(frames) * dt <= 0.2 + 0.0001, "Ring light must extinguish within 200 ms at \(fps) fps")
            let rebound = RingLightResponse.follow(value, target: 1.35, delta: dt, releaseSpeed: &speed)
            require(rebound > 0.8 && speed == 3, "A new beat must reset release velocity and immediately reopen light")
        }
        var speed: Float = 3
        let floor = RingLightResponse.follow(0.4, target: 0.38, delta: 0.1, releaseSpeed: &speed)
        require(floor == 0.38, "Release must stop at a sustained nonzero signal")
        print("PASS: ring light fast attack, accelerating release, exact silence and renewed beats at 30/60/120 fps")
    }
    static func testRingLightBalance() {
        for fps in [30, 60, 120] {
            let dt = 1 / Float(fps)
            var dynamics = RingLightDynamics()
            var value: Float = 0
            var speed: Float = 3
            for _ in 0..<fps * 4 {
                let target = dynamics.target(level: 0.8, sensitivity: 2.5, delta: dt)
                value = RingLightResponse.follow(value, target: target, delta: dt, releaseSpeed: &speed)
            }
            require(value > 0.35 && value < 0.5, "Sustained loud input must retain a visible glow without pinning at maximum")
            var low: Float = 1.35
            var high: Float = 0
            for frame in 0..<fps * 3 {
                // Both inputs exceeded the old 1.35 ceiling at maximum sensitivity.
                let level: Float = (frame / max(1, fps / 4)) % 2 == 0 ? 0.82 : 0.62
                let target = dynamics.target(level: level, sensitivity: 2.5, delta: dt)
                value = RingLightResponse.follow(value, target: target, delta: dt, releaseSpeed: &speed)
                require(value.isFinite && value >= 0 && value <= 1.35, "Balanced light must remain bounded")
                low = min(low, value); high = max(high, value)
            }
            require(high - low > 0.45, "Loud music must retain clear expansion and contraction at maximum sensitivity, fps \(fps): \(low)...\(high)")
            for _ in 0..<fps / 4 {
                let target = dynamics.target(level: 0, sensitivity: 2.5, delta: dt)
                value = RingLightResponse.follow(value, target: target, delta: dt, releaseSpeed: &speed)
            }
            require(value == 0, "Adaptive balance must not invent light in silence")
        }
        for level: Float in [0.2, 0.4, 0.6, 0.8] {
            let low = RingLightDynamics.gain(level, sensitivity: 0.5)
            let high = RingLightDynamics.gain(level, sensitivity: 2.5)
            require(high > low && high < 1, "Sensitivity must respond without clipping intermediate levels")
        }
        print("PASS: maximum sensitivity preserves loud-music dynamics, settles sustained sound, and returns to silence at 30/60/120 fps")
    }
    static func testStereoBuffer() {
        let ring = PCMBuffer()
        var interleaved = [Float](repeating: 0, count: 8192)
        for i in 0..<4096 { interleaved[i * 2] = Float(sin(Double(i) * 0.08)) * 0.3; interleaved[i * 2 + 1] = -interleaved[i * 2] }
        interleaved.withUnsafeMutableBytes { bytes in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
            withUnsafePointer(to: &list) { ring.append($0) }
        }
        var result = [Float](repeating: 0, count: SpectrumAnalyzer.size)
        require(ring.copyLatest(into: &result), "PCM window must be readable")
        require(result.map { abs($0) }.max()! > 0.25, "Anti-phase stereo must not cancel during analysis")
        require(!ring.copyLatest(into: &result), "Unchanged PCM must not be reprocessed")
    }
}
