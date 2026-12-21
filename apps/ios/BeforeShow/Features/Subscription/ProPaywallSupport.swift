import PostHog
import SwiftUI

struct ProPaywallSheetView: View {
    @Environment(\.dismiss) private var dismiss

    private let store: any ProSubscriptionStore
    private let initiallyShowsWinback: Bool

    init(
        initiallyShowsWinback: Bool = false,
        store: any ProSubscriptionStore = ProPaywallView.defaultStore()
    ) {
        self.initiallyShowsWinback = initiallyShowsWinback
        self.store = store
    }

    var body: some View {
        ProPaywallView(
            store: store,
            showsCloseButton: true,
            initiallyShowsWinback: initiallyShowsWinback,
            onRequestDismiss: { dismiss() }
        )
    }
}

// MARK: - 文案

enum ProPaywallCopy {
    static var summary: String {
        BSLocalization.format("免费版包含 %lld 场现场容量与 2 次智能识别。", ProFeatureGate.effectiveFreeShowCapacity())
    }

    static let privacyURL = URL(string: "https://beforeshow.doublewaterapps.com/privacy")!
    static let termsURL = URL(string: "https://beforeshow.doublewaterapps.com/terms")!

    static func planName(_ plan: ProSubscriptionPlan) -> String {
        switch plan {
        case .yearly: return BSLocalization.text("年度")
        case .lifetime: return BSLocalization.text("终身")
        case .yearlyDiscount: return BSLocalization.text("特惠年度")
        case .lifetimeDiscount: return BSLocalization.text("特惠终身")
        }
    }

    static func periodLabel(_ plan: ProSubscriptionPlan) -> String {
        switch plan {
        case .yearly, .yearlyDiscount: return BSLocalization.text("/ 年")
        case .lifetime, .lifetimeDiscount: return BSLocalization.text("一次性")
        }
    }

    static func planNote(_ plan: ProSubscriptionPlan, product: ProSubscriptionProduct?) -> String {
        switch plan {
        case .yearly:
            guard let perMonth = product?.perMonthEquivalentText else { return "" }
            return BSLocalization.format("约 %@ / 月", perMonth)
        case .lifetime: return BSLocalization.text("一次买断，永久有效")
        case .yearlyDiscount, .lifetimeDiscount: return ""
        }
    }

    static func ctaTitle(_ plan: ProSubscriptionPlan, price: String, seats: Int = 1) -> String {
        switch plan {
        case .yearly:
            if seats > 1 {
                return BSLocalization.format("订阅 %lld 人年度 Pro · %@", seats, price)
            }
            return BSLocalization.format("订阅年度 Pro · %@", price)
        case .lifetime:
            return BSLocalization.format("买断终身 Pro · %@", price)
        case .yearlyDiscount, .lifetimeDiscount:
            return BSLocalization.format("以特惠价解锁 Pro · %@", price)
        }
    }

    static func ctaNote(_ plan: ProSubscriptionPlan, seats: Int = 1) -> String {
        if plan.isLifetime {
            return BSLocalization.text("一次性购买，永久有效。不升级 Pro，已有现场也仍可查看和编辑。")
        }
        if plan == .yearly && seats > 1 {
            return BSLocalization.text("付款后可直接邀请朋友共享，订阅将通过 App Store 自动续订，直到取消。")
        }
        return BSLocalization.text("订阅将通过 App Store 自动续订，直到取消。已有现场即使 Pro 到期，也仍可查看和编辑。")
    }

    /// 挽留方案的角标文案。controlled by the `winback-save-copy-variant` flag：
    /// control 沿用折扣百分比，access 强调内容不丢失。
    /// flag 未命中时保持 control（即线上现有文案）。
    static func winbackSaveLabel(_ plan: ProSubscriptionPlan) -> String {
        winbackSaveLabel(plan, variant: nil)
    }

    /// 传入本次展示固定的实验分组；`nil` 表示现场读 flag。
    static func winbackSaveLabel(
        _ plan: ProSubscriptionPlan,
        variant: RemoteConfig.WinbackSaveCopyVariant?
    ) -> String {
        var resolvedVariant = variant
        if resolvedVariant == nil {
            let snapshot = WinbackCopyExperiment.resolve(
                variantKey: RemoteConfig.variantKey(RemoteConfig.FlagKey.winbackSaveCopyVariant)
            )
            resolvedVariant = snapshot.variant
        }
        if resolvedVariant == RemoteConfig.WinbackSaveCopyVariant.access {
            switch plan {
            case .yearlyDiscount: return BSLocalization.text("现场与回忆保留")
            case .lifetimeDiscount: return BSLocalization.text("一次解锁，永久保留")
            default: break
            }
        }
        switch plan {
        case .yearlyDiscount: return BSLocalization.text("省 20%")
        case .lifetimeDiscount: return BSLocalization.text("省 20%")
        default: return ""
        }
    }
}
