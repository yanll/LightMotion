import CoreMedia
import ScreenCaptureKit
import Foundation
import os

private let log = Logger(subsystem: "studio.luma.breath.ios", category: "audio")

/// The system picker grants screen/audio access. Only audio buffers are consumed;
/// no microphone, video output, recording file or broadcast extension is created.
@available(iOS 27.0, *)
final class IOSSystemAudioCapture: NSObject, AudioSignalCapture, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {
    var onFeatures: ((AudioFeatures) -> Void)?
    var onState: ((Bool, String) -> Void)?
    private let audioQueue = DispatchQueue(label: "studio.luma.ios.audio", qos: .userInitiated)
    private var stream: SCStream?
    private var requested = false
    private var observing = false
    // Sample buffers and DSP are confined to audioQueue.
    private let ring = PCMBuffer()
    private var analyzer = SpectrumAnalyzer()
    private var sampleRate: Double = 0
    private var samples = [Float](repeating: 0, count: SpectrumAnalyzer.size)
    private let deliveryLock = NSLock()
    private var pendingFeatures: AudioFeatures?
    private var deliveryScheduled = false

    func start() {
        guard !requested else { return }
        let picker = SCContentSharingPicker.shared
        guard picker.isAvailable else {
            onState?(false, "当前设备或系统限制不允许屏幕音频采集")
            return
        }
        requested = true
        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false
        configuration.showsCameraControl = false
        picker.defaultConfiguration = configuration
        picker.add(self)
        observing = true
        picker.isActive = true
        onState?(true, "请在系统面板允许屏幕共享，以分析播放音频")
        picker.present()
    }

    func stop() { finish("系统音频已关闭") }
    func shutdown() { finish("系统音频已关闭") }

    private func finish(_ message: String) {
        requested = false
        if observing {
            let picker = SCContentSharingPicker.shared
            picker.remove(self)
            picker.isActive = false
            observing = false
        }
        let previous = stream
        stream = nil
        previous?.stopCapture { _ in }
        onFeatures?(.silent)
        onState?(false, message)
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.requested else { return }
            self.finish("已取消授权 · 打开开关可重试")
        }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.requested else { return }
            self.finish("授权失败：\(error.localizedDescription)")
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.requested, self.stream == nil else { return }
            let configuration = SCStreamConfiguration()
            configuration.capturesAudio = true
            configuration.sampleRate = 48_000
            configuration.channelCount = 2
            configuration.excludesCurrentProcessAudio = true
            let capture = SCStream(filter: filter, configuration: configuration, delegate: self)
            do {
                try capture.addStreamOutput(self, type: .audio, sampleHandlerQueue: self.audioQueue)
                self.stream = capture
                capture.startCapture { [weak self, weak capture] error in
                    DispatchQueue.main.async {
                        guard let self, self.requested, let capture, self.stream === capture else { return }
                        if let error { self.finish("采集失败：\(error.localizedDescription)") }
                        else { self.onState?(true, "已连接 · 播放音乐后返回这里查看律动") }
                    }
                }
            } catch {
                self.finish("无法连接系统音频：\(error.localizedDescription)")
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let code = (error as NSError).code
        log.error("SCStream stopped: \(code, privacy: .public) \(error.localizedDescription, privacy: .public)")
        DispatchQueue.main.async { [weak self, weak stream] in
            guard let self, self.requested, let stream, self.stream === stream else { return }
            self.finish("采集已结束：\(error.localizedDescription)")
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid,
              let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee else { return }
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32, format.mSampleRate > 0 else {
            DispatchQueue.main.async { [weak self, weak stream] in
                guard let self, let stream, self.stream === stream else { return }
                self.finish("系统未提供受支持的 Float32 音频格式")
            }
            return
        }
        // ScreenCaptureKit supplies at most the configured two channels, interleaved or planar.
        let buffers = AudioBufferList.allocate(maximumBuffers: 2)
        defer { buffers.unsafeMutablePointer.deallocate() }
        var retainedBlock: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer, bufferListSizeNeededOut: nil,
            bufferListOut: buffers.unsafeMutablePointer,
            bufferListSize: MemoryLayout<AudioBufferList>.size + MemoryLayout<AudioBuffer>.stride,
            blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &retainedBlock)
        guard status == noErr else { return }
        // Keep CMBlockBuffer alive until the PCM has been copied into the bounded ring.
        withExtendedLifetime(retainedBlock) { ring.append(buffers.unsafePointer) }
        if sampleRate != format.mSampleRate {
            sampleRate = format.mSampleRate
            analyzer = SpectrumAnalyzer()
        }
        guard ring.copyLatest(into: &samples) else { return }
        publish(analyzer.analyze(samples, sampleRate: sampleRate, timestamp: ProcessInfo.processInfo.systemUptime))
    }

    private func publish(_ features: AudioFeatures) {
        deliveryLock.lock()
        pendingFeatures = features
        let schedule = !deliveryScheduled
        deliveryScheduled = true
        deliveryLock.unlock()
        guard schedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.deliveryLock.lock()
            let latest = self.pendingFeatures
            self.pendingFeatures = nil
            self.deliveryScheduled = false
            self.deliveryLock.unlock()
            guard self.requested, let latest else { return }
            self.onFeatures?(latest)
        }
    }
}
