import AppKit
import MetalKit

final class EffectsWindowController: NSWindowController, NSWindowDelegate {
    private var renderer: EffectRenderer!
    private var metalView: SwipeableMTKView!
    private var selectedEffectIndex = 0
    private var active = true
    private let audio = AudioReactiveController()
    private var audioControls: AudioControlsView!
    private var spectrumMeter: SpectrumMeterView!

    init(initialEffect: EffectDefinition = EffectDefinition.all[0]) throws {
        let window = NSWindow(contentRect: NSRect(x:0,y:0,width:1100,height:820),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        super.init(window: window)
        window.delegate = self
        window.title = "光影动效"
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.appearance = NSAppearance(named:.darkAqua)
        window.minSize = NSSize(width:640,height:780)
        window.backgroundColor = NSColor(calibratedRed:0.02,green:0.03,blue:0.06,alpha:1)
        let content = NSView(); window.contentView = content
        metalView = SwipeableMTKView(frame: content.bounds)
        metalView.autoresizingMask = [.width,.height]; content.addSubview(metalView)
        var initial = initialEffect
        if let index = CommandLine.arguments.firstIndex(of:"--effect"), CommandLine.arguments.count > index+1,
           let requested = EffectDefinition.all.first(where: { $0.id == CommandLine.arguments[index+1] }) {
            initial = requested
        }
        renderer = try EffectRenderer(view: metalView, effect: initial)
        renderer.intensity = 1.8
        selectedEffectIndex = EffectDefinition.all.firstIndex(of: initial) ?? 0
        metalView.onHorizontalSwipe = { [weak self] deltaX in
            guard abs(deltaX) > 0.15 else { return }
            self?.stepEffect(deltaX < 0 ? 1 : -1)
        }
        audioControls = AudioControlsView(frame: .zero)
        content.addSubview(audioControls)
        spectrumMeter = SpectrumMeterView(frame: .zero)
        spectrumMeter.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(spectrumMeter)
        audioControls.onToggle = { [weak self] in self?.audio.toggle() }
        audioControls.onSensitivity = { [weak self] in self?.renderer.audioSensitivity = $0 }
        audioControls.onOuterRingToggle = { [weak self] enabled in
            self?.renderer.outerRingEnabled = enabled
            self?.metalView.draw()
        }
        audio.onState = { [weak self] enabled, _ in
            guard let self = self else { return }
            self.renderer.audioEnabled = enabled
            self.audioControls.setState(enabled: enabled)
            if !enabled { self.spectrumMeter.values = Array(repeating: 0, count: 32) }
        }
        audio.onFeatures = { [weak self] features in
            self?.renderer.audioFeatures = features
            self?.spectrumMeter.values = features.spectrum
        }
        NSLayoutConstraint.activate([
            audioControls.leadingAnchor.constraint(equalTo:content.leadingAnchor,constant:24),audioControls.bottomAnchor.constraint(equalTo:content.bottomAnchor,constant:-24),
            audioControls.widthAnchor.constraint(equalToConstant:34),audioControls.heightAnchor.constraint(equalToConstant:176),
            spectrumMeter.centerXAnchor.constraint(equalTo:content.centerXAnchor),spectrumMeter.bottomAnchor.constraint(equalTo:content.bottomAnchor,constant:-27),
            spectrumMeter.widthAnchor.constraint(equalToConstant:120),spectrumMeter.heightAnchor.constraint(equalToConstant:24)
        ])
        updateState()
        window.center()
    }
    required init?(coder: NSCoder) { fatalError("Use init()") }

    func present() { showWindow(nil); window?.makeKeyAndOrderFront(nil); window?.makeFirstResponder(metalView); NSApp.activate(ignoringOtherApps: true) }
    func setActive(_ active: Bool) { self.active = active; updateState() }
    func shutdown() { audio.shutdown() }
    func windowDidMiniaturize(_ notification: Notification) { setActive(false) }
    func windowDidDeminiaturize(_ notification: Notification) { setActive(true) }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        setActive(window?.occlusionState.contains(.visible) == true)
    }
    func snapshot(to url: URL) throws { try renderer.snapshot(to: url, time: 2.4) }

    private func stepEffect(_ offset: Int) {
        let effects = EffectDefinition.all
        selectedEffectIndex = (selectedEffectIndex + offset + effects.count) % effects.count
        let effect = effects[selectedEffectIndex]
        renderer.select(effect) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success: self.metalView.draw()
            case .failure(let error):
                self.selectedEffectIndex = effects.firstIndex(of: self.renderer.effect) ?? 0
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

private final class SwipeableMTKView: MTKView {
    var onHorizontalSwipe: ((CGFloat) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func swipe(with event: NSEvent) {
        onHorizontalSwipe?(event.deltaX)
    }
}
