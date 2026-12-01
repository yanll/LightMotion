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
        var invalid = [Float](repeating: 100, count: SpectrumAnalyzer.size)
        invalid[0] = .nan; invalid[1] = .infinity
        result = analyzer.analyze(invalid, sampleRate: 48000, timestamp: 8)
        require(result.levels.x.isFinite && result.spectrum.allSatisfy { $0.isFinite }, "Invalid/clipped PCM must remain finite")
        testStereoBuffer()
        require(MemoryLayout<RenderUniforms>.stride == 48, "Metal uniform ABI must be exactly 48 bytes")
        print("PASS: frequency bands at 44.1/48/96 kHz; 32-band spectrum; kick onset detection; sustained tone; silence release; invalid PCM; anti-phase stereo; 48-byte Metal ABI")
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
