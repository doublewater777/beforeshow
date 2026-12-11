struct SettingsMembershipSummary: Equatable {
    let title: String
    let subtitle: String

    init(entitlement: ProEntitlementState) {
        let cap = ProFeatureGate.effectiveFreeShowCapacity()
        switch entitlement {
        case .free:
            self.init(title: BSLocalization.text("免费版"), subtitle: BSLocalization.format("免费 %lld 场容量", cap))
        case .active:
            self.init(title: BSLocalization.text("Pro 已启用"), subtitle: BSLocalization.text("可以无限添加现场"))
        case .expired:
            self.init(title: BSLocalization.text("Pro 已过期"), subtitle: BSLocalization.format("已有现场保留 · 免费 %lld 场容量", cap))
        }
    }

    init(title: String, subtitle: String) {
        self.title = title
        self.subtitle = subtitle
    }
}
