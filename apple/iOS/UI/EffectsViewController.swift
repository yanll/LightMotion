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
        let stack = UIStackView(arrangedSubviews: [heading, effectPicker, pauseButton, sliderRow])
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
    deinit { NotificationCenter.default.removeObserver(self) }
}
