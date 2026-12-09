import UIKit
import MetalKit
import AVFoundation

final class EffectsViewController: UIViewController {
    private var metalView: MTKView!
    private var renderer: EffectRenderer!
    private let settingsButton = UIButton(type: .system)
    private let settingsPanel = UIView()
    private let effectPicker = UISegmentedControl(items: EffectDefinition.all.map(\.name))
    private let intensitySlider = UISlider()
    private let audioButton = UIButton(type: .system)
    private let backgroundSwitch = UISwitch()
    private let sensitivitySlider = UISlider()
    private let intensityValue = UILabel()
    private let sensitivityValue = UILabel()
    private var settingsHideTimer: Timer?
    private var pointerInSettings = false
    private var audioCapture: (any AudioSignalCapture)?
    private var audioSession = UUID()
    private var active = true

    override var prefersStatusBarHidden: Bool { true }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow].map { input in
            let command = UIKeyCommand(input: input, modifierFlags: [], action: #selector(stepEffect(_:)))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); becomeFirstResponder() }
    @objc private func stepEffect(_ command: UIKeyCommand) {
        let count = EffectDefinition.all.count
        let step = command.input == UIKeyCommand.inputDownArrow ? 1 : count - 1
        effectPicker.selectedSegmentIndex = (max(effectPicker.selectedSegmentIndex, 0) + step) % count
        effectChanged()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        metalView = MTKView(frame: view.bounds)
        metalView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        metalView.backgroundColor = .black
        view.addSubview(metalView)
        do { renderer = try EffectRenderer(view: metalView) } catch {
            let label = UILabel(frame: view.bounds)
            label.text = "Metal 初始化失败：\(error.localizedDescription)"
            label.textColor = .white; label.numberOfLines = 0; view.addSubview(label)
            return
        }
        metalView.preferredFramesPerSecond = UIScreen.main.maximumFramesPerSecond
        configureSettings()
        updateState()
        // The default soloAmbient session interrupts other apps' music when it activates; this app only listens.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        NotificationCenter.default.addObserver(self, selector: #selector(background), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(foreground), name: UIApplication.willEnterForegroundNotification, object: nil)
        // The screen-sharing picker can return without a foreground notification; becoming active always follows it.
        NotificationCenter.default.addObserver(self, selector: #selector(foreground), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    private func configureSettings() {
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.tintColor = .white
        settingsButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        settingsButton.accessibilityLabel = "设置"
        settingsButton.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
        view.addSubview(settingsButton)

        settingsPanel.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.backgroundColor = UIColor(white: 0.04, alpha: 0.5)
        settingsPanel.layer.cornerRadius = 16
        settingsPanel.layer.borderWidth = 1
        settingsPanel.layer.borderColor = UIColor(white: 1, alpha: 0.18).cgColor
        settingsPanel.isHidden = true
        view.addSubview(settingsPanel)

        settingsPanel.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(settingsHovered(_:))))
        settingsButton.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(settingsHovered(_:))))
        effectPicker.selectedSegmentIndex = 0
        effectPicker.addTarget(self, action: #selector(effectChanged), for: .valueChanged)
        effectPicker.accessibilityLabel = "光影特效"

        intensitySlider.minimumValue = 0.3
        intensitySlider.maximumValue = 1.8
        intensitySlider.value = renderer.intensity
        intensitySlider.accessibilityLabel = "光强"
        intensitySlider.addTarget(self, action: #selector(strengthChanged), for: .valueChanged)
        let strengthLabel = UILabel()
        strengthLabel.text = "光强"; strengthLabel.textColor = UIColor(white: 0.88, alpha: 1)
        strengthLabel.font = .systemFont(ofSize: 12)

        configureValue(intensityValue, value: intensitySlider.value)
        let sliderRow = UIStackView(arrangedSubviews: [strengthLabel, intensitySlider, intensityValue])
        sliderRow.axis = .horizontal; sliderRow.alignment = .center; sliderRow.spacing = 12

        audioButton.translatesAutoresizingMaskIntoConstraints = false
        audioButton.addTarget(self, action: #selector(audioChanged), for: .touchUpInside)
        updateAudioButton(false)
        let audioRow = UIStackView(arrangedSubviews: [audioButton])
        audioRow.axis = .vertical; audioRow.alignment = .center
        backgroundSwitch.isOn = renderer.backgroundEnabled
        backgroundSwitch.accessibilityLabel = "显示背景"
        backgroundSwitch.addTarget(self, action: #selector(backgroundChanged), for: .valueChanged)
        let backgroundLabel = UILabel()
        backgroundLabel.text = "显示背景"; backgroundLabel.textColor = .white
        let backgroundRow = UIStackView(arrangedSubviews: [backgroundLabel, backgroundSwitch])
        backgroundRow.axis = .horizontal; backgroundRow.alignment = .center; backgroundRow.spacing = 12
        if #unavailable(iOS 27.0) {
            audioButton.isEnabled = false
            audioButton.accessibilityHint = "系统音频律动需要 iOS 27 或更新版本"
        }
        sensitivitySlider.minimumValue = 0.5
        sensitivitySlider.maximumValue = 2.5
        sensitivitySlider.value = renderer.audioSensitivity
        sensitivitySlider.isEnabled = false
        sensitivitySlider.accessibilityLabel = "灵敏度"
        sensitivitySlider.addTarget(self, action: #selector(sensitivityChanged), for: .valueChanged)
        let sensitivityLabel = UILabel()
        sensitivityLabel.text = "灵敏度"; sensitivityLabel.textColor = .white
        sensitivityLabel.font = .systemFont(ofSize: 12)
        configureValue(sensitivityValue, value: sensitivitySlider.value)
        let sensitivityRow = UIStackView(arrangedSubviews: [sensitivityLabel, sensitivitySlider, sensitivityValue])
        sensitivityRow.axis = .horizontal; sensitivityRow.alignment = .center; sensitivityRow.spacing = 12
        let stack = UIStackView(arrangedSubviews: [effectPicker, sliderRow, sensitivityRow, audioRow, backgroundRow])
        stack.axis = .vertical; stack.alignment = .fill; stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.addSubview(stack)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            settingsButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            settingsButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -14),
            settingsButton.widthAnchor.constraint(equalToConstant: 44),
            settingsButton.heightAnchor.constraint(equalToConstant: 44),
            audioButton.widthAnchor.constraint(equalToConstant: 64),
            audioButton.heightAnchor.constraint(equalToConstant: 64),
            settingsPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            settingsPanel.bottomAnchor.constraint(equalTo: settingsButton.topAnchor, constant: -10),
            settingsPanel.widthAnchor.constraint(equalToConstant: min(320, UIScreen.main.bounds.width - 32)),
            stack.leadingAnchor.constraint(equalTo: settingsPanel.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: settingsPanel.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: settingsPanel.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: settingsPanel.bottomAnchor, constant: -16)
        ])
    }

    private func configureValue(_ label: UILabel, value: Float) {
        label.text = String(format: "%.2f", value)
        label.textColor = .white
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        label.textAlignment = .right
        label.widthAnchor.constraint(equalToConstant: 42).isActive = true
    }

    @objc private func settingsHovered(_ hover: UIHoverGestureRecognizer) {
        pointerInSettings = hover.state == .began || hover.state == .changed
        settingsHideTimer?.invalidate(); settingsHideTimer = nil
        if !pointerInSettings && !settingsPanel.isHidden { scheduleSettingsHide() }
    }
    private func scheduleSettingsHide() {
        settingsHideTimer?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: false) { [weak self] _ in
            guard let self, !self.pointerInSettings else { return }
            if self.intensitySlider.isTracking || self.sensitivitySlider.isTracking || self.presentedViewController != nil {
                self.scheduleSettingsHide()
            } else { self.settingsPanel.isHidden = true }
        }
        settingsHideTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func backgroundChanged() { renderer.backgroundEnabled = backgroundSwitch.isOn }
    @objc private func toggleSettings() {
        settingsHideTimer?.invalidate(); settingsHideTimer = nil
        settingsPanel.isHidden.toggle()
    }
    @objc private func strengthChanged() {
        renderer.intensity = intensitySlider.value
        intensityValue.text = String(format: "%.2f", intensitySlider.value)
    }
    @objc private func sensitivityChanged() {
        renderer.audioSensitivity = sensitivitySlider.value
        sensitivityValue.text = String(format: "%.2f", sensitivitySlider.value)
    }
    private func updateAudioButton(_ enabled: Bool) {
        audioButton.isSelected = enabled
        var config = UIButton.Configuration.tinted()
        config.image = UIImage(systemName: enabled ? "stop.fill" : "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .medium))
        config.cornerStyle = .capsule
        config.baseForegroundColor = enabled ? UIColor(red: 0.6, green: 0.93, blue: 0.94, alpha: 1) : .white
        config.baseBackgroundColor = enabled ? UIColor(white: 0.4, alpha: 1) : .clear
        audioButton.configuration = config
        audioButton.accessibilityLabel = enabled ? "停止音乐律动" : "播放音乐律动"
        audioButton.accessibilityValue = enabled ? "已开启" : "已关闭"
        audioButton.accessibilityHint = enabled ? "轻点关闭系统音频采集" : "轻点授权并启用系统音频采集"
    }

    @objc private func audioChanged() {
        let enable = !audioButton.isSelected
        updateAudioButton(enable)
        audioSession = UUID()
        audioCapture?.stop()
        audioCapture = nil
        renderer.audioEnabled = false
        renderer.audioFeatures = .silent
        guard enable else {
            sensitivitySlider.isEnabled = false
            return
        }
        guard #available(iOS 27.0, *) else {
            updateAudioButton(false)
            return
        }
        let token = audioSession
        let capture = IOSSystemAudioCapture()
        audioCapture = capture
        capture.onState = { [weak self] enabled, message in
            guard let self, self.audioSession == token else { return }
            self.renderer.audioEnabled = enabled
            self.updateAudioButton(enabled)
            self.sensitivitySlider.isEnabled = enabled
            self.audioButton.accessibilityHint = message
            if !enabled { self.renderer.audioFeatures = .silent }
        }
        capture.onFeatures = { [weak self] features in
            guard let self, self.audioSession == token, self.audioButton.isSelected else { return }
            self.renderer.audioFeatures = features
        }
        capture.start()
    }
    @objc private func effectChanged() {
        guard EffectDefinition.all.indices.contains(effectPicker.selectedSegmentIndex) else { return }
        let effect = EffectDefinition.all[effectPicker.selectedSegmentIndex]
        renderer.select(effect) { [weak self] result in
            guard let self = self else { return }
            if case .success = result {
                self.backgroundSwitch.isOn = self.renderer.backgroundEnabled
            } else if case .failure(let error) = result {
                self.effectPicker.selectedSegmentIndex = EffectDefinition.all.firstIndex(of: self.renderer.effect) ?? 0
                let alert = UIAlertController(title: "无法载入特效", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    private func updateState() {
        renderer.running = active
        metalView.isPaused = !active
    }

    @objc private func background() {
        settingsHideTimer?.invalidate(); settingsHideTimer = nil
        settingsPanel.isHidden = true
        active = false; updateState()
    }
    @objc private func foreground() { active = true; updateState() }
    deinit {
        settingsHideTimer?.invalidate()
        audioCapture?.shutdown()
        NotificationCenter.default.removeObserver(self)
    }
}
