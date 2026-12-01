import AppKit

/// Native audio controls and compact live spectrum; no capture or DSP ownership.
final class AudioControlsView: NSView {
    var onToggle: (() -> Void)?
    var onSensitivity: ((Float) -> Void)?
    var onOuterRingToggle: ((Bool) -> Void)?
    private let button = NSButton(title: "", target: nil, action: nil)
    private let outerRingButton = NSButton(title: "", target: nil, action: nil)
    private var outerRingEnabled = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        button.target = self; button.action = #selector(toggle)
        button.bezelStyle = .regularSquare; button.controlSize = .regular
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: "waveform.circle", accessibilityDescription: "启用音频律动")
        button.toolTip = "启用音频律动"
        button.setAccessibilityLabel("启用音频律动")
        let sensitivity = NSSlider(value: 1.5, minValue: 0.5, maxValue: 2.5, target: self, action: #selector(sensitivityChanged(_:)))
        sensitivity.isVertical = true
        sensitivity.setAccessibilityLabel("音乐律动灵敏度")
        sensitivity.toolTip = "灵敏度"
        outerRingButton.target = self; outerRingButton.action = #selector(toggleOuterRing)
        outerRingButton.bezelStyle = .regularSquare; outerRingButton.controlSize = .regular
        outerRingButton.imagePosition = .imageOnly
        outerRingButton.toolTip = "显示外层脉冲环"
        outerRingButton.setAccessibilityLabel("显示外层脉冲环")
        updateOuterRingIcon()
        let row = NSStackView(views: [sensitivity, outerRingButton, button])
        row.orientation = .vertical; row.alignment = .centerX; row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: centerXAnchor), row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            button.widthAnchor.constraint(equalToConstant: 30), button.heightAnchor.constraint(equalToConstant: 30),
            outerRingButton.widthAnchor.constraint(equalToConstant: 30), outerRingButton.heightAnchor.constraint(equalToConstant: 30),
            sensitivity.widthAnchor.constraint(equalToConstant: 24), sensitivity.heightAnchor.constraint(equalToConstant: 100)
        ])
    }
    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
    @objc private func toggle() { onToggle?() }
    @objc private func sensitivityChanged(_ sender: NSSlider) { onSensitivity?(sender.floatValue) }
    @objc private func toggleOuterRing() {
        outerRingEnabled.toggle()
        updateOuterRingIcon()
        onOuterRingToggle?(outerRingEnabled)
    }

    private func updateOuterRingIcon() {
        let description = outerRingEnabled ? "隐藏外层脉冲环" : "显示外层脉冲环"
        outerRingButton.image = NSImage(systemSymbolName: outerRingEnabled ? "circle.dashed" : "circle", accessibilityDescription: description)
        outerRingButton.toolTip = description
        outerRingButton.setAccessibilityLabel(description)
    }

    func setState(enabled: Bool) {
        let description = enabled ? "关闭音频律动" : "启用音频律动"
        button.image = NSImage(systemSymbolName: enabled ? "waveform.circle.fill" : "waveform.circle", accessibilityDescription: description)
        button.toolTip = description
        button.setAccessibilityLabel(description)
    }
}

final class SpectrumMeterView: NSView {
    var values = [Float](repeating: 0, count: 32) { didSet { needsDisplay = true } }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityLabel("实时系统音频频谱")
    }
    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
    override func draw(_ dirtyRect: NSRect) {
        let width = bounds.width / 32
        for i in 0..<32 {
            let height = max(2, CGFloat(values[i]) * bounds.height)
            NSColor(calibratedHue: 0.48 + CGFloat(i) / 100, saturation: 0.64, brightness: 0.94, alpha: 0.35 + CGFloat(values[i]) * 0.65).setFill()
            NSBezierPath(roundedRect: NSRect(x: CGFloat(i) * width, y: (bounds.height - height) / 2, width: max(1, width - 1.2), height: height), xRadius: 0.8, yRadius: 0.8).fill()
        }
    }
}
