import AppKit

final class EffectPicker: NSSegmentedControl {
    private let effects: [EffectDefinition]
    var selectedEffect: EffectDefinition { effects[max(0, selectedSegment)] }

    init(effects: [EffectDefinition], target: AnyObject, action: Selector) {
        self.effects = effects
        super.init(frame: .zero)
        segmentCount = effects.count
        for (index, effect) in effects.enumerated() {
            setLabel(effect.name, forSegment: index)
            setWidth(106, forSegment: index)
        }
        trackingMode = .selectOne
        segmentStyle = .rounded
        selectedSegment = 0
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityLabel("光影特效")
    }
    required init?(coder: NSCoder) { fatalError("Use init(effects:target:action:)") }
    func select(effect: EffectDefinition) {
        selectedSegment = effects.firstIndex(of: effect) ?? 0
    }
}
