import AppKit
import MetalKit

final class EffectsWindowController: NSWindowController, NSWindowDelegate {
    private var renderer: EffectRenderer!
    private var metalView: MTKView!
    private var active = true
    private let audio = AudioReactiveController()
    private let settingsButton = NSButton(title: "", target: nil, action: nil)
    private let settingsPanel = NSView()
    private let backgroundCheckbox = NSButton(checkboxWithTitle: "显示背景", target: nil, action: nil)
    private let effectPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let intensitySlider = NSSlider(value: 1.8, minValue: 0.3, maxValue: 1.8, target: nil, action: nil)
    private let audioButton = NSButton(title: "", target: nil, action: nil)
    private let audioStatus = NSTextField(wrappingLabelWithString: "点击波形图标启用音乐律动")
    private let sensitivitySlider = NSSlider(value: 1.5, minValue: 0.5, maxValue: 2.5, target: nil, action: nil)
    private let spectrumMeter = SpectrumMeterView(frame: .zero)

    init(initialEffect: EffectDefinition = EffectDefinition.all[0]) throws {
        let window = NSWindow(contentRect: NSRect(x:0,y:0,width:1100,height:820),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        super.init(window: window)
        window.delegate = self
        window.title = "光影动效"
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.appearance = NSAppearance(named:.darkAqua)
        window.minSize = NSSize(width:640,height:480)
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
            self.audioStatus.stringValue = message
            self.sensitivitySlider.isEnabled = enabled
            if !enabled { self.spectrumMeter.values = Array(repeating: 0, count: 32) }
        }
        audio.onFeatures = { [weak self] features in
            self?.renderer.audioFeatures = features
            self?.spectrumMeter.values = features.spectrum
        }
        updateState()
        window.center()
    }
    required init?(coder: NSCoder) { fatalError("Use init()") }

    private func configureSettings(in content: NSView) {
        settingsButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "设置")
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

        let heading = NSTextField(labelWithString: "设置")
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        effectPicker.addItems(withTitles: EffectDefinition.all.map(\.name))
        effectPicker.selectItem(at: EffectDefinition.all.firstIndex(of: renderer.effect) ?? 0)
        effectPicker.target = self; effectPicker.action = #selector(effectChanged(_:))
        intensitySlider.target = self; intensitySlider.action = #selector(intensityChanged(_:))
        audioButton.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "音乐律动")
        audioButton.imagePosition = .imageOnly
        audioButton.bezelStyle = .regularSquare
        audioButton.target = self; audioButton.action = #selector(toggleAudio)
        audioButton.translatesAutoresizingMaskIntoConstraints = false
        backgroundCheckbox.state = renderer.backgroundEnabled ? .on : .off
        backgroundCheckbox.target = self; backgroundCheckbox.action = #selector(backgroundChanged)
        updateAudioButton(false)
        audioStatus.font = .systemFont(ofSize: 11)
        audioStatus.textColor = .secondaryLabelColor
        sensitivitySlider.isEnabled = false
        sensitivitySlider.target = self; sensitivitySlider.action = #selector(sensitivityChanged(_:))

        let intensityRow = labeledRow("光强", intensitySlider)
        let sensitivityRow = labeledRow("音乐灵敏度", sensitivitySlider)
        let stack = NSStackView(views: [heading, effectPicker, backgroundCheckbox, intensityRow, labeledRow("音乐律动", audioButton), audioStatus, sensitivityRow, spectrumMeter])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.addSubview(stack)
        NSLayoutConstraint.activate([
            settingsButton.leadingAnchor.constraint(equalTo:content.leadingAnchor,constant:18),
            settingsButton.bottomAnchor.constraint(equalTo:content.bottomAnchor,constant:-18),
            settingsButton.widthAnchor.constraint(equalToConstant:36),settingsButton.heightAnchor.constraint(equalToConstant:36),
            audioButton.widthAnchor.constraint(equalToConstant:36),audioButton.heightAnchor.constraint(equalToConstant:36),
            audioStatus.widthAnchor.constraint(equalToConstant:270),
            settingsPanel.leadingAnchor.constraint(equalTo:content.leadingAnchor,constant:16),
            settingsPanel.bottomAnchor.constraint(equalTo:settingsButton.topAnchor,constant:-10),
            settingsPanel.widthAnchor.constraint(equalToConstant:300),
            stack.leadingAnchor.constraint(equalTo:settingsPanel.leadingAnchor,constant:14),
            stack.trailingAnchor.constraint(equalTo:settingsPanel.trailingAnchor,constant:-14),
            stack.topAnchor.constraint(equalTo:settingsPanel.topAnchor,constant:12),
            stack.bottomAnchor.constraint(equalTo:settingsPanel.bottomAnchor,constant:-12),
            effectPicker.widthAnchor.constraint(equalToConstant:270),
            intensitySlider.widthAnchor.constraint(equalToConstant:190),
            sensitivitySlider.widthAnchor.constraint(equalToConstant:190),
            spectrumMeter.widthAnchor.constraint(equalToConstant:270),spectrumMeter.heightAnchor.constraint(equalToConstant:22)
        ])
    }

    private func labeledRow(_ title: String, _ control: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11)
        label.widthAnchor.constraint(equalToConstant: 76).isActive = true
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 4
        return row
    }

    func present() { showWindow(nil); window?.makeKeyAndOrderFront(nil); window?.makeFirstResponder(metalView); NSApp.activate(ignoringOtherApps: true) }
    func setActive(_ active: Bool) { self.active = active; updateState() }
    func shutdown() { audio.shutdown() }
    func windowDidMiniaturize(_ notification: Notification) { setActive(false) }
    func windowDidDeminiaturize(_ notification: Notification) { setActive(true) }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        setActive(window?.occlusionState.contains(.visible) == true)
    }
    func snapshot(to url: URL) throws { try renderer.snapshot(to: url, time: 2.4) }

    @objc private func backgroundChanged() { renderer.backgroundEnabled = backgroundCheckbox.state == .on }
    @objc private func toggleSettings() { settingsPanel.isHidden.toggle() }
    private func updateAudioButton(_ enabled: Bool) {
        audioButton.state = enabled ? .on : .off
        audioButton.contentTintColor = enabled ? NSColor(red: 0.6, green: 0.93, blue: 0.94, alpha: 1) : .white
        audioButton.toolTip = enabled ? "关闭音乐律动" : "启用音乐律动"
        audioButton.setAccessibilityLabel("音乐律动")
        audioButton.setAccessibilityValue(enabled ? "已开启" : "已关闭")
    }
    @objc private func toggleAudio() { audio.toggle() }
    @objc private func intensityChanged(_ sender: NSSlider) {
        renderer.intensity = sender.floatValue
    }
    @objc private func sensitivityChanged(_ sender: NSSlider) { renderer.audioSensitivity = sender.floatValue }
    @objc private func effectChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard EffectDefinition.all.indices.contains(index) else { return }
        let effect = EffectDefinition.all[index]
        renderer.select(effect) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success: self.metalView.draw()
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

/// Compact live spectrum indicator shown inside the settings panel.
private final class SpectrumMeterView: NSView {
    var values = [Float](repeating: 0, count: 32) { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityLabel("实时系统音频频谱")
    }

    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    override func draw(_ dirtyRect: NSRect) {
        let width = bounds.width / 32
        for index in 0..<32 {
            let value = CGFloat(values[index])
            let height = max(2, value * bounds.height)
            NSColor(calibratedHue: 0.48 + CGFloat(index) / 100, saturation: 0.64, brightness: 0.94, alpha: 0.35 + value * 0.65).setFill()
            NSBezierPath(roundedRect: NSRect(x: CGFloat(index) * width, y: (bounds.height - height) / 2, width: max(1, width - 1.2), height: height), xRadius: 0.8, yRadius: 0.8).fill()
        }
    }
}
