import UIKit
import MetalKit

final class EffectsViewController: UIViewController {
    var metalView: MTKView!
    var renderer: EffectRenderer!
    let pause=UIButton(type:.system)
    let status=UILabel()
    var userPaused=false
    var active=true
    let subtitleLabel=UILabel()
    let effectPicker=UISegmentedControl(items:EffectDefinition.all.map { $0.name })
    override var preferredStatusBarStyle:UIStatusBarStyle { .lightContent }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor=UIColor(red:0.02,green:0.03,blue:0.06,alpha:1)
        metalView=MTKView(frame:view.bounds); metalView.autoresizingMask=[.flexibleWidth,.flexibleHeight]; view.addSubview(metalView)
        do { renderer=try EffectRenderer(view:metalView) } catch {
            let label=UILabel(frame:view.bounds); label.text="Metal 初始化失败：\(error.localizedDescription)"; label.textColor = .white; label.numberOfLines=0; view.addSubview(label); return
        }
        metalView.preferredFramesPerSecond=UIScreen.main.maximumFramesPerSecond
        func label(_ text:String,_ size:CGFloat,_ white:CGFloat,_ weight:UIFont.Weight = .regular)->UILabel {
            let l=UILabel(); l.text=text; l.font = .systemFont(ofSize:size,weight:weight); l.textColor=UIColor(white:white,alpha:1); l.textAlignment = .center; l.translatesAutoresizingMaskIntoConstraints=false; view.addSubview(l); return l
        }
        let brand=label("L U M A   /   光 影 动 效",10,0.61,.medium)
        let title=label("让光，慢下来。",34,0.95,.light)
        subtitleLabel.font = .systemFont(ofSize:12)
        subtitleLabel.textColor = UIColor(white:0.68,alpha:1)
        subtitleLabel.textAlignment = .center
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(subtitleLabel)
        effectPicker.selectedSegmentIndex = 0
        effectPicker.translatesAutoresizingMaskIntoConstraints = false
        effectPicker.accessibilityLabel = "光影特效"
        effectPicker.addTarget(self,action:#selector(effectChanged),for:.valueChanged)
        view.addSubview(effectPicker)
        status.font = .systemFont(ofSize:12); status.textColor=UIColor(red:0.47,green:0.82,blue:0.82,alpha:1); status.textAlignment = .center
        status.translatesAutoresizingMaskIntoConstraints=false; view.addSubview(status)
        let hint=label("轻触画面，暂停这一刻",11,0.43)
        let tech=label("M E T A L   ·   R E A L T I M E   L I G H T",8,0.35)
        var config=UIButton.Configuration.tinted(); config.title="暂停呼吸"; config.baseForegroundColor=UIColor(white:0.9,alpha:1); config.baseBackgroundColor=UIColor(white:0.35,alpha:1); config.cornerStyle = .capsule
        config.contentInsets=NSDirectionalEdgeInsets(top:12,leading:22,bottom:12,trailing:22)
        pause.configuration=config; pause.addTarget(self,action:#selector(toggle),for:.touchUpInside); pause.translatesAutoresizingMaskIntoConstraints=false; view.addSubview(pause)
        let slider=UISlider(); slider.minimumValue=0.3; slider.maximumValue=1.8; slider.value=1
        slider.tintColor=UIColor(red:0.48,green:0.70,blue:0.85,alpha:1); slider.accessibilityLabel="光强"; slider.translatesAutoresizingMaskIntoConstraints=false
        slider.addTarget(self,action:#selector(strength(_:)),for:.valueChanged); view.addSubview(slider)
        let strengthLabel=label("光强",11,0.55)
        let orb=UIButton(type:.custom); orb.accessibilityLabel="光影画面，点按暂停或继续"; orb.addTarget(self,action:#selector(toggle),for:.touchUpInside); orb.translatesAutoresizingMaskIntoConstraints=false; view.addSubview(orb)
        let safe=view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            effectPicker.topAnchor.constraint(equalTo:safe.topAnchor,constant:8),effectPicker.centerXAnchor.constraint(equalTo:view.centerXAnchor),
            effectPicker.widthAnchor.constraint(lessThanOrEqualTo:view.widthAnchor,constant:-32),
            brand.topAnchor.constraint(equalTo:effectPicker.bottomAnchor,constant:19),brand.centerXAnchor.constraint(equalTo:view.centerXAnchor),
            title.topAnchor.constraint(equalTo:brand.bottomAnchor,constant:22),title.centerXAnchor.constraint(equalTo:view.centerXAnchor),
            subtitleLabel.topAnchor.constraint(equalTo:title.bottomAnchor,constant:11),subtitleLabel.centerXAnchor.constraint(equalTo:view.centerXAnchor),
            pause.leadingAnchor.constraint(equalTo:view.centerXAnchor,constant:-145),pause.bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:-43),pause.widthAnchor.constraint(equalToConstant:126),
            strengthLabel.leadingAnchor.constraint(equalTo:pause.trailingAnchor,constant:23),strengthLabel.centerYAnchor.constraint(equalTo:pause.centerYAnchor),
            slider.leadingAnchor.constraint(equalTo:strengthLabel.trailingAnchor,constant:10),slider.widthAnchor.constraint(equalToConstant:105),slider.centerYAnchor.constraint(equalTo:pause.centerYAnchor),
            status.centerXAnchor.constraint(equalTo:view.centerXAnchor),status.bottomAnchor.constraint(equalTo:pause.topAnchor,constant:-47),
            hint.centerXAnchor.constraint(equalTo:view.centerXAnchor),hint.topAnchor.constraint(equalTo:status.bottomAnchor,constant:10),
            tech.centerXAnchor.constraint(equalTo:view.centerXAnchor),tech.bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:-10),
            orb.centerXAnchor.constraint(equalTo:view.centerXAnchor),orb.centerYAnchor.constraint(equalTo:view.centerYAnchor),orb.widthAnchor.constraint(equalTo:view.widthAnchor,multiplier:0.58),orb.heightAnchor.constraint(equalTo:orb.widthAnchor)
        ])
        userPaused=UIAccessibility.isReduceMotionEnabled; updateState()
        NotificationCenter.default.addObserver(self,selector:#selector(background),name:UIApplication.didEnterBackgroundNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(foreground),name:UIApplication.willEnterForegroundNotification,object:nil)
    }
    @objc func effectChanged() {
        let effect=EffectDefinition.all[effectPicker.selectedSegmentIndex]
        status.text="正在载入 · \(effect.name)"
        renderer.select(effect) { [weak self] result in
            guard let self=self else { return }
            switch result {
            case .success: self.updateState(); self.metalView.draw()
            case .failure(let error):
                self.effectPicker.selectedSegmentIndex=EffectDefinition.all.firstIndex(of:self.renderer.effect) ?? 0
                self.updateState()
                let alert=UIAlertController(title:"无法载入特效",message:error.localizedDescription,preferredStyle:.alert)
                alert.addAction(UIAlertAction(title:"好",style:.default));self.present(alert,animated:true)
            }
        }
    }
    @objc func toggle() { userPaused.toggle(); updateState() }
    func updateState() { renderer.running = !userPaused && active; metalView.isPaused=userPaused || !active; if userPaused && active { metalView.draw() }; pause.configuration?.title=userPaused ? "继续播放" : "暂停播放"; subtitleLabel.text=renderer.effect.description; status.text=userPaused ? "○  光停在这一刻" : "●  \(renderer.effect.name) · 播放中" }
    @objc func strength(_ slider:UISlider) { renderer.intensity=slider.value; if userPaused { metalView.draw() } }
    @objc func background() { active=false; updateState() }
    @objc func foreground() { active=true; updateState() }
    deinit { NotificationCenter.default.removeObserver(self) }
}
