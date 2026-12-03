import UIKit
import MetalKit

final class EffectsViewController: UIViewController {
    private var metalView: MTKView!
    private var renderer: EffectRenderer!
    private let settingsButton = UIButton(type: .system)
    private let settingsPanel = UIView()
    private let effectPicker = UISegmentedControl(items: EffectDefinition.all.map(\.name))
    private let pauseButton = UIButton(type: .system)
    private let intensitySlider = UISlider()
    private let audioSwitch = UISwitch()
    private let audioStatus = UILabel()
    private let sensitivitySlider = UISlider()
    private var audioCapture: (any AudioSignalCapture)?
    private var audioSession = UUID()
    private var lastMeterUpdate: TimeInterval = 0
    private var userPaused = false
    private var active = true

    override var prefersStatusBarHidden: Bool { true }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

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
        userPaused = UIAccessibility.isReduceMotionEnabled
        updateState()
        NotificationCenter.default.addObserver(self, selector: #selector(background), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(foreground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    private func configureSettings() {
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.tintColor = .white
        settingsButton.setImage(UIImage(systemName: "gearshape.fill"), for: .normal)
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

        let heading = UILabel()
        heading.text = "设置"; heading.textColor = .white
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        effectPicker.selectedSegmentIndex = 0
        effectPicker.addTarget(self, action: #selector(effectChanged), for: .valueChanged)
        effectPicker.accessibilityLabel = "光影特效"

        var pauseConfig = UIButton.Configuration.tinted()
        pauseConfig.title = "暂停播放"
        pauseConfig.baseForegroundColor = .white
        pauseConfig.baseBackgroundColor = UIColor(white: 0.35, alpha: 1)
        pauseButton.configuration = pauseConfig
        pauseButton.addTarget(self, action: #selector(togglePause), for: .touchUpInside)

        intensitySlider.minimumValue = 0.3
        intensitySlider.maximumValue = 1.8
        intensitySlider.value = renderer.intensity
        intensitySlider.accessibilityLabel = "光强"
        intensitySlider.addTarget(self, action: #selector(strengthChanged), for: .valueChanged)
        let strengthLabel = UILabel()
        strengthLabel.text = "光强"; strengthLabel.textColor = UIColor(white: 0.88, alpha: 1)
        strengthLabel.font = .systemFont(ofSize: 12)

        let sliderRow = UIStackView(arrangedSubviews: [strengthLabel, intensitySlider])
        sliderRow.axis = .horizontal; sliderRow.alignment = .center; sliderRow.spacing = 12

        let audioLabel = UILabel()
        audioLabel.text = "随系统音频动态变化"
        audioLabel.textColor = .white
        audioLabel.font = .systemFont(ofSize: 14)
        audioLabel.adjustsFontSizeToFitWidth = true
        audioSwitch.accessibilityLabel = audioLabel.text
        audioSwitch.addTarget(self, action: #selector(audioChanged), for: .valueChanged)
        let audioRow = UIStackView(arrangedSubviews: [audioLabel, audioSwitch])
        audioRow.axis = .horizontal; audioRow.alignment = .center; audioRow.spacing = 8
        audioStatus.font = .systemFont(ofSize: 11)
        audioStatus.textColor = UIColor(white: 0.8, alpha: 1)
        audioStatus.numberOfLines = 0
        audioStatus.text = "允许屏幕共享后，可分析系统播放音频"
        if #unavailable(iOS 27.0) {
            audioSwitch.isEnabled = false
            audioStatus.text = "系统音频律动需要 iOS 27 或更新版本"
        }
        sensitivitySlider.minimumValue = 0.5
        sensitivitySlider.maximumValue = 2.5
        sensitivitySlider.value = renderer.audioSensitivity
        sensitivitySlider.isEnabled = false
        sensitivitySlider.accessibilityLabel = "音乐灵敏度"
        sensitivitySlider.addTarget(self, action: #selector(sensitivityChanged), for: .valueChanged)
        let sensitivityLabel = UILabel()
        sensitivityLabel.text = "音乐灵敏度"; sensitivityLabel.textColor = .white
        sensitivityLabel.font = .systemFont(ofSize: 12)
        let sensitivityRow = UIStackView(arrangedSubviews: [sensitivityLabel, sensitivitySlider])
        sensitivityRow.axis = .horizontal; sensitivityRow.alignment = .center; sensitivityRow.spacing = 12
        let stack = UIStackView(arrangedSubviews: [heading, effectPicker, pauseButton, sliderRow, audioRow, audioStatus, sensitivityRow])
        stack.axis = .vertical; stack.alignment = .fill; stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        settingsPanel.addSubview(stack)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            settingsButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            settingsButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -14),
            settingsButton.widthAnchor.constraint(equalToConstant: 44),
            settingsButton.heightAnchor.constraint(equalToConstant: 44),
            settingsPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            settingsPanel.bottomAnchor.constraint(equalTo: settingsButton.topAnchor, constant: -10),
            settingsPanel.widthAnchor.constraint(equalToConstant: min(320, UIScreen.main.bounds.width - 32)),
            stack.leadingAnchor.constraint(equalTo: settingsPanel.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: settingsPanel.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: settingsPanel.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: settingsPanel.bottomAnchor, constant: -16)
        ])
    }

    @objc private func toggleSettings() { settingsPanel.isHidden.toggle() }
    @objc private func togglePause() { userPaused.toggle(); updateState() }
    @objc private func strengthChanged() {
        renderer.intensity = intensitySlider.value
        if userPaused && active { metalView.draw() }
    }
    @objc private func sensitivityChanged() {
        renderer.audioSensitivity = sensitivitySlider.value
        if userPaused && active { metalView.draw() }
    }
    @objc private func audioChanged() {
        audioSession = UUID()
        audioCapture?.stop()
        audioCapture = nil
        renderer.audioEnabled = false
        renderer.audioFeatures = .silent
        guard audioSwitch.isOn else {
            sensitivitySlider.isEnabled = false
            audioStatus.text = "系统音频已关闭"
            if userPaused && active { metalView.draw() }
            return
        }
        guard #available(iOS 27.0, *) else {
            audioSwitch.setOn(false, animated: true)
            return
        }
        let token = audioSession
        let capture = IOSSystemAudioCapture()
        audioCapture = capture
        capture.onState = { [weak self] enabled, message in
            guard let self, self.audioSession == token else { return }
            self.renderer.audioEnabled = enabled
            self.audioSwitch.setOn(enabled, animated: true)
            self.sensitivitySlider.isEnabled = enabled
            self.audioStatus.text = message
            if !enabled { self.renderer.audioFeatures = .silent }
            if self.userPaused && self.active { self.metalView.draw() }
        }
        capture.onFeatures = { [weak self] features in
            guard let self, self.audioSession == token, self.audioSwitch.isOn else { return }
            self.renderer.audioFeatures = features
            // A compact signal meter makes permission success and silence distinguishable.
            if features.timestamp - self.lastMeterUpdate >= 0.15 {
                self.lastMeterUpdate = features.timestamp
                self.audioStatus.text = String(format: "低频 %d%% · 中频 %d%% · 高频 %d%%", Int(features.levels.y * 100), Int(features.levels.z * 100), Int(features.levels.w * 100))
            }
        }
        capture.start()
    }
    @objc private func effectChanged() {
        guard EffectDefinition.all.indices.contains(effectPicker.selectedSegmentIndex) else { return }
        let effect = EffectDefinition.all[effectPicker.selectedSegmentIndex]
        renderer.select(effect) { [weak self] result in
            guard let self = self else { return }
            if case .failure(let error) = result {
                self.effectPicker.selectedSegmentIndex = EffectDefinition.all.firstIndex(of: self.renderer.effect) ?? 0
                let alert = UIAlertController(title: "无法载入特效", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default))
                self.present(alert, animated: true)
            } else if self.userPaused {
                self.metalView.draw()
            }
        }
    }

    private func updateState() {
        renderer.running = !userPaused && active
        metalView.isPaused = userPaused || !active
        var config = pauseButton.configuration
        config?.title = userPaused ? "继续播放" : "暂停播放"
        pauseButton.configuration = config
        if userPaused && active { metalView.draw() }
    }

    @objc private func background() { active = false; updateState() }
    @objc private func foreground() { active = true; updateState() }
    deinit {
        audioCapture?.shutdown()
        NotificationCenter.default.removeObserver(self)
    }
}
