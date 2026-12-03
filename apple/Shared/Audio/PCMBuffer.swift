import CoreAudio
import Foundation

/// Bounded latest-window buffer. The audio callback never waits for analysis.
final class PCMBuffer {
    private let capacity = 16384
    private let samples: UnsafeMutablePointer<Float>
    private let lock = NSLock()
    private var written: UInt64 = 0
    private var lastRead: UInt64 = 0
    init() {
        samples = .allocate(capacity: capacity)
        samples.initialize(repeating: 0, count: capacity)
    }
    deinit { samples.deallocate() }

    /// Core Audio taps produce Float32 PCM; the capture layer verifies the format.
    func append(_ data: UnsafePointer<AudioBufferList>) {
        guard lock.try() else { return }
        defer { lock.unlock() }
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: data))
        // Select the strongest channel instead of summing opposite-phase stereo.
        var chosen: UnsafePointer<Float>?
        var stride = 1
        var count = 0
        var best: Float = -1
        for buffer in buffers {
            guard let address = buffer.mData else { continue }
            let channels = max(1, Int(buffer.mNumberChannels))
            let frames = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels
            guard frames > 0 else { continue }
            let values = UnsafePointer(address.assumingMemoryBound(to: Float.self))
            for channel in 0..<channels {
                var energy: Float = 0
                // A bounded subsample is sufficient to select a visual analysis channel.
                for frame in Swift.stride(from: 0, to: frames, by: 8) {
                    let value = values[frame * channels + channel]
                    if value.isFinite { energy += value * value }
                }
                if energy > best { best = energy; chosen = values.advanced(by: channel); stride = channels; count = frames }
            }
        }
        guard let source = chosen else { return }
        for i in 0..<count {
            let value = source[i * stride]
            samples[Int(written % UInt64(capacity))] = value.isFinite ? value : 0
            written &+= 1
        }
    }

    func copyLatest(into target: inout [Float]) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard written >= UInt64(target.count), written - lastRead >= 512 else { return false }
        let start = written - UInt64(target.count)
        for i in target.indices { target[i] = samples[Int((start + UInt64(i)) % UInt64(capacity))] }
        lastRead = written
        return true
    }
}
