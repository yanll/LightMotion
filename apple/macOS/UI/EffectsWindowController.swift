import AppKit
import MetalKit

final class EffectsWindowController: NSWindowController, NSWindowDelegate {
    private var renderer: EffectRenderer!
    private var metalView: MTKView!
    private var active = true
    private let audio = AudioReactiveController()
    private let settingsButton = NSButton(title: "", target: nil, action: nil)
    private let settingsPanel = HoverSettingsView()
    private var settingsHideTimer: Timer?
    private var menuTracking = false
    private var keyMonitor: Any?
    private let intensityValue = NSTextField(labelWithString: "1.80")
    private let sensitivityValue = NSTextField(labelWithString: "1.50")
    private let backgroundCheckbox = NSButton(checkboxWithTitle: "显示背景", target: nil, action: nil)
    private let effectPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let intensitySlider = NSSlider(value: 1.8, minValue: 0.3, maxValue: 1.8, target: nil, action: nil)
    private let audioButton = NSButton(title: "", target: nil, action: nil)
    private let sensitivitySlider = NSSlider(value: 1.5, minValue: 0.5, maxValue: 2.5, target: nil, action: nil)

    init(initialEffect: EffectDefinition = EffectDefinition.all[0]) throws {
        let window = NSWindow(contentRect: NSRect(x:0,y:0,width:1100,height:820),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        super.init(window: window)
        window.delegate = self
        window.title = "光影动效"
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.appearance = NSAppearance(named:.darkAqua)
        window.minSize = NSSize(width:640,height:480)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.backgroundColor = .black

        let content = NSView(); content.wantsLayer = true; content.layer?.backgroundColor = NSColor.black.cgColor
        window.contentView = content
        metalView = MTKView(frame: content.bounds)
        metalView.autoresizingMask = [.width,.height]
        content.addSubview(metalView)
        var initial = initialEffect
        if let index = CommandLine.arguments.firstIndex(of:"--effect"), CommandLine.arguments.count > index+1,
           let requested = EffectDefinition.all.first(where: { $0.id == CommandLine.arguments[index+1] }) {
            initial = requested
        }
        renderer = try EffectRenderer(view: metalView, effect: initial)
        renderer.intensity = 1.8

        configureSettings(in: content)
        audio.onState = { [weak self] enabled, message in
            guard let self = self else { return }
            self.renderer.audioEnabled = enabled
            self.updateAudioButton(enabled)
            self.audioButton.toolTip = message
            self.sensitivitySlider.isEnabled = enabled
        }
        audio.onFeatures = { [weak self] features in
            self?.renderer.audioFeatures = features
        }
        updateState()
        window.center()
    }
    required init?(coder: NSCoder) { fatalError("Use init()") }

    private func configureSettings(in content: NSView) {
        settingsButton.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "设置")
        settingsButton.bezelStyle = .regularSquare
        settingsButton.imagePosition = .imageOnly
        settingsButton.target = self; settingsButton.action = #selector(toggleSettings)
        settingsButton.setAccessibilityLabel("设置")
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(settingsButton)

        settingsPanel.wantsLayer = true
        settingsPanel.layer?.backgroundColor = NSColor(white: 0.06, alpha: 0.5).cgColor
        settingsPanel.layer?.cornerRadius = 14
        settingsPanel.layer?.borderWidth = 1
        settingsPanel.layer?.borderColor = NSColor(white: 1, alpha: 0.18).cgColor
        settingsPanel.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.isHidden = true
        content.addSubview(settingsPanel)

        settingsPanel.onHover = { [weak self] inside in
            if inside { self?.cancelSettingsHide() } else { self?.scheduleSettingsHide() }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(menuOpened), name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuClosed), name: NSMenu.didEndTrackingNotification, object: nil)
        effectPicker.addItems(withTitles: EffectDefinition.all.map(\.name))
        effectPicker.selectItem(at: EffectDefinition.all.firstIndex(of: renderer.effect) ?? 0)
        effectPicker.target = self; effectPicker.action = #selector(effectChanged(_:))
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // 126 = up arrow, 125 = down arrow; an open menu keeps its own arrow navigation.
            guard let self, event.window === self.window, !self.menuTracking,
                  event.keyCode == 126 || event.keyCode == 125 else { return event }
            self.stepEffect(event.keyCode == 125 ? 1 : -1)
            return nil
        }
        intensitySlider.target = self; intensitySlider.action = #selector(intensityChanged(_:))
        audioButton.imagePosition = .imageOnly
        audioButton.imageScaling = .scaleProportionallyDown
        audioButton.bezelStyle = .regularSquare
        audioButton.target = self; audioButton.action = #selector(toggleAudio)
        audioButton.translatesAutoresizingMaskIntoConstraints = false
        backgroundCheckbox.state = renderer.backgroundEnabled ? .on : .off
        backgroundCheckbox.target = self; backgroundCheckbox.action = #selector(backgroundChanged)
        updateAudioButton(false)
        sensitivitySlider.isEnabled = false
        sensitivitySlider.target = self; sensitivitySlider.action = #selector(sensitivityChanged(_:))

        let intensityRow = labeledRow("光强", intensitySlider, intensityValue)
        let sensitivityRow = labeledRow("灵敏度", sensitivitySlider, sensitivityValue)
        let audioRow = NSView()
        audioRow.translatesAutoresizingMaskIntoConstraints = false
        audioRow.addSubview(audioButton)
        let stack = NSStackView(views: [effectPicker, intensityRow, sensitivityRow, audioRow, backgroundCheckbox])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.addSubview(stack)
        NSLayoutConstraint.activate([
            settingsButton.leadingAnchor.constraint(equalTo:content.leadingAnchor,constant:18),
            settingsButton.bottomAnchor.constraint(equalTo:content.bottomAnchor,constant:-18),
            settingsButton.widthAnchor.constraint(equalToConstant:36),settingsButton.heightAnchor.constraint(equalToConstant:36),
            audioButton.widthAnchor.constraint(equalToConstant:56),audioButton.heightAnchor.constraint(equalToConstant:56),
            audioRow.widthAnchor.constraint(equalToConstant:270),audioRow.heightAnchor.constraint(equalToConstant:56),
            audioButton.centerXAnchor.constraint(equalTo:audioRow.centerXAnchor),audioButton.centerYAnchor.constraint(equalTo:audioRow.centerYAnchor),
            settingsPanel.leadingAnchor.constraint(equalTo:content.leadingAnchor,constant:16),
            settingsPanel.bottomAnchor.constraint(equalTo:settingsButton.topAnchor,constant:-10),
            settingsPanel.widthAnchor.constraint(equalToConstant:300),
            stack.leadingAnchor.constraint(equalTo:settingsPanel.leadingAnchor,constant:14),
            stack.trailingAnchor.constraint(equalTo:settingsPanel.trailingAnchor,constant:-14),
            stack.topAnchor.constraint(equalTo:settingsPanel.topAnchor,constant:12),
            stack.bottomAnchor.constraint(equalTo:settingsPanel.bottomAnchor,constant:-12),
            effectPicker.widthAnchor.constraint(equalToConstant:270),
            intensitySlider.widthAnchor.constraint(equalToConstant:166),
            sensitivitySlider.widthAnchor.constraint(equalToConstant:166)
        ])
    }

    private func labeledRow(_ title: String, _ control: NSView, _ value: NSTextField) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11)
        label.widthAnchor.constraint(equalToConstant: 48).isActive = true
        value.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        value.alignment = .right
        value.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let row = NSStackView(views: [label, control, value])
        row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 6
        return row
    }

    func present() { showWindow(nil); window?.makeKeyAndOrderFront(nil); window?.makeFirstResponder(metalView); NSApp.activate(ignoringOtherApps: true) }
    func setActive(_ active: Bool) { self.active = active; updateState() }
    func shutdown() {
        cancelSettingsHide(); audio.shutdown()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
    }
    func windowDidMiniaturize(_ notification: Notification) { setActive(false) }
    func windowDidDeminiaturize(_ notification: Notification) { setActive(true) }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        setActive(window?.occlusionState.contains(.visible) == true)
    }
    func snapshot(to url: URL) throws { try renderer.snapshot(to: url, time: 2.4) }

    @objc private func backgroundChanged() { renderer.backgroundEnabled = backgroundCheckbox.state == .on }
    @objc private func toggleSettings() {
        cancelSettingsHide()
        settingsPanel.isHidden.toggle()
        if !settingsPanel.isHidden { scheduleSettingsHide() }
    }
    private func cancelSettingsHide() { settingsHideTimer?.invalidate(); settingsHideTimer = nil }
    private func pointerInsideSettings() -> Bool {
        guard let window else { return false }
        return settingsPanel.bounds.contains(settingsPanel.convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }
    private func scheduleSettingsHide() {
        cancelSettingsHide()
        guard !settingsPanel.isHidden, !menuTracking else { return }
        let timer = Timer(timeInterval: 2, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.settingsHideTimer = nil
            if self.menuTracking { return }
            if self.pointerInsideSettings() || NSEvent.pressedMouseButtons != 0 {
                self.scheduleSettingsHide()
            } else {
                self.settingsPanel.isHidden = true
            }
        }
        settingsHideTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    @objc private func menuOpened() { menuTracking = true; cancelSettingsHide() }
    @objc private func menuClosed() { menuTracking = false; scheduleSettingsHide() }
    private func updateAudioButton(_ enabled: Bool) {
        audioButton.state = enabled ? .on : .off
        audioButton.image = NSImage(systemSymbolName: enabled ? "stop.fill" : "play.fill", accessibilityDescription: enabled ? "停止" : "播放")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 30, weight: .medium))
        audioButton.contentTintColor = enabled ? NSColor(red: 0.6, green: 0.93, blue: 0.94, alpha: 1) : .white
        audioButton.toolTip = enabled ? "关闭音乐律动" : "启用音乐律动"
        audioButton.setAccessibilityLabel(enabled ? "停止音乐律动" : "播放音乐律动")
        audioButton.setAccessibilityValue(enabled ? "已开启" : "已关闭")
    }
    @objc private func toggleAudio() { audio.toggle() }
    @objc private func intensityChanged(_ sender: NSSlider) {
        renderer.intensity = sender.floatValue
        intensityValue.stringValue = String(format: "%.2f", sender.doubleValue)
    }
    @objc private func sensitivityChanged(_ sender: NSSlider) {
        renderer.audioSensitivity = sender.floatValue
        sensitivityValue.stringValue = String(format: "%.2f", sender.doubleValue)
    }
    private func stepEffect(_ step: Int) {
        let count = EffectDefinition.all.count
        effectPicker.selectItem(at: (max(effectPicker.indexOfSelectedItem, 0) + step + count) % count)
        effectChanged(effectPicker)
    }
    @objc private func effectChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard EffectDefinition.all.indices.contains(index) else { return }
        let effect = EffectDefinition.all[index]
        renderer.select(effect) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success:
                self.backgroundCheckbox.state = self.renderer.backgroundEnabled ? .on : .off
                self.metalView.draw()
            case .failure(let error):
                self.effectPicker.selectItem(at: EffectDefinition.all.firstIndex(of: self.renderer.effect) ?? 0)
                if let window = self.window { NSAlert(error: error).beginSheetModal(for: window) }
            }
        }
    }
    private func updateState() {
        guard renderer != nil else { return }
        renderer.running = active
        metalView.isPaused = !active
    }
}

private final class HoverSettingsView: NSView {
    var onHover: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); hoverArea = area
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}
