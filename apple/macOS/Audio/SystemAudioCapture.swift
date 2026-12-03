import CoreAudio
import Foundation

/// Private, non-mutating global system-output tap. Never writes PCM to disk.
/// All HAL resource ownership and analysis are confined to `queue`.
@available(macOS 14.2, *)
final class SystemAudioCapture: AudioSignalCapture {
    private let queue = DispatchQueue(label: "studio.luma.audio.capture", qos: .userInitiated)
    private var tap: AudioObjectID = kAudioObjectUnknown
    private var aggregate: AudioObjectID = kAudioObjectUnknown
    private var ioProc: AudioDeviceIOProcID?
    private var timer: DispatchSourceTimer?
    private var outputListener: AudioObjectPropertyListenerBlock?
    private var formatListener: AudioObjectPropertyListenerBlock?
    private var requested = false
    private var generation = 0
    private let deliveryLock = NSLock()
    private var pendingFeatures: AudioFeatures?
    private var deliveryScheduled = false
    var onFeatures: ((AudioFeatures) -> Void)?
    var onState: ((Bool, String) -> Void)?

    func start() {
        queue.async { [weak self] in
            guard let self = self, !self.requested else { return }
            self.requested = true
            self.connect()
        }
    }
    func stop() {
        // Keep the owner alive until its HAL resources have been released.
        queue.async {
            self.requested = false; self.generation += 1
            self.teardown()
            self.publishState(false, "系统音频已停止")
        }
    }
    func shutdown() {
        queue.sync { requested = false; generation += 1; teardown() }
    }

    private func check(_ status: OSStatus, _ operation: String) throws {
        guard status == noErr else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [NSLocalizedDescriptionKey: "\(operation)失败（\(status)）。请在系统设置 → 隐私与安全性 → 屏幕与系统音频录制中允许“光影动效”访问系统音频，再重试。"])
        }
    }
    private func publishState(_ running: Bool, _ message: String) {
        DispatchQueue.main.async { [weak self] in self?.onState?(running, message) }
    }
    private func publishFeatures(_ features: AudioFeatures) {
        deliveryLock.lock()
        pendingFeatures = features
        let schedule = !deliveryScheduled
        deliveryScheduled = true
        deliveryLock.unlock()
        guard schedule else { return }
        // Keep at most one main-queue delivery, even while a window/menu is busy.
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.deliveryLock.lock()
            let latest = self.pendingFeatures
            self.pendingFeatures = nil; self.deliveryScheduled = false
            self.deliveryLock.unlock()
            if let latest = latest { self.onFeatures?(latest) }
        }
    }
    private func connect() {
        teardown(); generation += 1
        publishState(true, "正在连接系统音频…")
        do {
            // Exclude this app's own output if it ever gains sound effects.
            var pid = getpid()
            var ownProcess = AudioObjectID(kAudioObjectUnknown)
            var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var size = UInt32(MemoryLayout<AudioObjectID>.size)
            _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &ownProcess)
            let description = CATapDescription(stereoGlobalTapButExcludeProcesses: ownProcess == kAudioObjectUnknown ? [] : [ownProcess])
            description.name = "光影动效 · 系统音频律动"
            description.uuid = UUID()
            description.isPrivate = true
            description.muteBehavior = .unmuted
            try check(AudioHardwareCreateProcessTap(description, &tap), "创建系统音频 Tap")
            var format = AudioStreamBasicDescription()
            address.mSelector = kAudioTapPropertyFormat
            size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            try check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format), "读取音频格式")
            guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                  format.mBitsPerChannel == 32, format.mSampleRate > 0 else {
                throw NSError(domain: "Luma.Audio", code: 1, userInfo: [NSLocalizedDescriptionKey: "当前输出设备未提供受支持的 Float32 音频格式，请切换输出设备后重试。"])
            }
            let specification: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Luma Audio Analysis",
                kAudioAggregateDeviceUIDKey: "studio.luma.audio.\(UUID().uuidString)",
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]
            ]
            try check(AudioHardwareCreateAggregateDevice(specification as CFDictionary, &aggregate), "创建音频分析设备")
            let ring = PCMBuffer()
            try check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregate, nil) { _, input, _, _, _ in ring.append(input) }, "注册音频回调")
            try check(AudioDeviceStart(aggregate, ioProc), "启动系统音频")
            let analyzer = SpectrumAnalyzer()
            var samples = [Float](repeating: 0, count: SpectrumAnalyzer.size)
            let rate = format.mSampleRate
            let currentGeneration = generation
            let source = DispatchSource.makeTimerSource(queue: queue)
            var lastAudio = ProcessInfo.processInfo.systemUptime
            source.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(2))
            source.setEventHandler { [weak self] in
                guard let self = self, self.requested, self.generation == currentGeneration else { return }
                let now = ProcessInfo.processInfo.systemUptime
                let fresh = ring.copyLatest(into: &samples)
                if fresh { lastAudio = now }
                if !fresh && now - lastAudio < 0.15 { return }
                if !fresh { for i in samples.indices { samples[i] = 0 } }
                let features = analyzer.analyze(samples, sampleRate: rate, timestamp: now)
                self.publishFeatures(features)
            }
            timer = source; source.resume()
            installListeners()
            publishState(true, "已连接系统音频 · 播放音乐即可律动")
        } catch {
            teardown(); requested = false
            publishState(false, error.localizedDescription)
        }
    }
    private func installListeners() {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self = self, self.requested else { return }
            // Device/format changes arrive on our serial queue; old buffers are discarded.
            self.connect()
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block) == noErr { outputListener = block }
        address.mSelector = kAudioTapPropertyFormat
        if AudioObjectAddPropertyListenerBlock(tap, &address, queue, block) == noErr { formatListener = block }
    }
    private func teardown() {
        timer?.cancel(); timer = nil
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        if let listener = outputListener { AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener); outputListener = nil }
        address.mSelector = kAudioTapPropertyFormat
        if let listener = formatListener, tap != kAudioObjectUnknown { AudioObjectRemovePropertyListenerBlock(tap, &address, queue, listener); formatListener = nil }
        if let proc = ioProc, aggregate != kAudioObjectUnknown {
            AudioDeviceStop(aggregate, proc)
            AudioDeviceDestroyIOProcID(aggregate, proc)
        }
        ioProc = nil
        if aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregate); aggregate = kAudioObjectUnknown }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = kAudioObjectUnknown }
    }
}
