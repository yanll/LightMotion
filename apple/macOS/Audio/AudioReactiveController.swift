import Foundation

/// Main-thread session state; capture callbacks from superseded sessions are ignored.
final class AudioReactiveController {
    private var capture: AnyObject?
    private var session = UUID()
    private(set) var enabled = false
    var onState: ((Bool, String) -> Void)?
    var onFeatures: ((AudioFeatures) -> Void)?

    func toggle() { enabled ? stop() : start() }
    private func start() {
        guard #available(macOS 14.2, *) else {
            onState?(false, "系统音频律动需要 macOS 14.2 或更新版本")
            return
        }
        enabled = true
        let token = UUID(); session = token
        let source = SystemAudioCapture()
        capture = source
        source.onState = { [weak self] active, message in
            guard let self = self, self.session == token else { return }
            self.enabled = active
            self.onState?(active, message)
            if !active { self.onFeatures?(.silent) }
        }
        source.onFeatures = { [weak self] features in
            guard let self = self, self.session == token, self.enabled else { return }
            self.onFeatures?(features)
        }
        onState?(true, "首次使用请允许系统音频访问…")
        source.start()
    }
    func stop() {
        session = UUID(); enabled = false
        if #available(macOS 14.2, *), let source = capture as? SystemAudioCapture { source.stop() }
        capture = nil
        onFeatures?(.silent)
        onState?(false, "系统音频已停止 · 点击启用音乐律动")
    }
    func shutdown() {
        session = UUID(); enabled = false
        if #available(macOS 14.2, *), let source = capture as? SystemAudioCapture { source.shutdown() }
        capture = nil
    }
    deinit {
        if #available(macOS 14.2, *), let source = capture as? SystemAudioCapture { source.shutdown() }
    }
}
