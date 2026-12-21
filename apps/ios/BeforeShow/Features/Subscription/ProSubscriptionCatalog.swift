import Foundation

enum ProSubscriptionPlan: String, CaseIterable, Equatable {
    case yearly
    case lifetime
    case yearlyDiscount
    case lifetimeDiscount

    /// 终身买断没有续订周期，购买/恢复后也不需要到期日语义。
    var isLifetime: Bool {
        self == .lifetime || self == .lifetimeDiscount
    }

    /// 挽留方案仅在用户从免费 / 过期重新购买时使用，已订阅 Pro 时购买会与已有订阅重叠。
    var isWinback: Bool {
        self == .yearlyDiscount || self == .lifetimeDiscount
    }
}

struct ProSubscriptionProduct: Equatable {
    let id: String
    let plan: ProSubscriptionPlan
    let displayName: String
    let priceText: String
    /// Store 是否真实返回了该产品。catalog 参考价仅供占位，不可作为生产购买价格。
    let isAvailable: Bool
    /// 年度方案按月折算的文案（如「约 $0.42 / 月」），仅当 store 提供真实价格时有值。
    let perMonthEquivalentText: String?
    /// 真实交易金额，仅 store 返回时有值。catalog 参考价不填，避免把占位价当营收上报。
    let priceAmount: Decimal?
    /// 金额的 ISO 4217 货币代码（如 `USD` / `CNY`），仅 store 返回时有值。
    let priceCurrency: String?
    /// iOS 27.3+ 多人拼单阶梯价，仅年度方案开启 Multi-Seat 时有值。
    let multiSeatPricing: ProMultiSeatPricing?

    init(
        id: String,
        plan: ProSubscriptionPlan,
        displayName: String,
        priceText: String,
        isAvailable: Bool = false,
        perMonthEquivalentText: String? = nil,
        priceAmount: Decimal? = nil,
        priceCurrency: String? = nil,
        multiSeatPricing: ProMultiSeatPricing? = nil
    ) {
        self.id = id
        self.plan = plan
        self.displayName = displayName
        self.priceText = priceText
        self.isAvailable = isAvailable
        self.perMonthEquivalentText = perMonthEquivalentText
        self.priceAmount = priceAmount
        self.priceCurrency = priceCurrency
        self.multiSeatPricing = multiSeatPricing
    }

    func markingAvailable(_ available: Bool = true) -> ProSubscriptionProduct {
        ProSubscriptionProduct(
            id: id,
            plan: plan,
            displayName: displayName,
            priceText: priceText,
            isAvailable: available,
            perMonthEquivalentText: perMonthEquivalentText,
            priceAmount: priceAmount,
            priceCurrency: priceCurrency,
            multiSeatPricing: multiSeatPricing
        )
    }

    func withMultiSeatPricing(_ pricing: ProMultiSeatPricing?) -> ProSubscriptionProduct {
        ProSubscriptionProduct(
            id: id,
            plan: plan,
            displayName: displayName,
            priceText: priceText,
            isAvailable: isAvailable,
            perMonthEquivalentText: perMonthEquivalentText,
            priceAmount: priceAmount,
            priceCurrency: priceCurrency,
            multiSeatPricing: pricing
        )
    }

    /// 该产品的实收金额：仅在 store 真实返回价格与货币时非空。
    var revenueIfCharged: ProPurchaseRevenue? {
        revenueIfCharged(seats: 1)
    }

    func revenueIfCharged(seats: Int) -> ProPurchaseRevenue? {
        guard isAvailable else { return nil }
        if seats > 1,
           let pricing = multiSeatPricing,
           let total = pricing.totalPrice(for: seats),
           total > 0,
           let currency = pricing.tier(for: seats)?.currencyCode ?? priceCurrency,
           !currency.isEmpty {
            return ProPurchaseRevenue(amount: total, currency: currency)
        }
        guard let amount = priceAmount, amount > 0, let currency = priceCurrency,
              !currency.isEmpty else {
            return nil
        }
        return ProPurchaseRevenue(amount: amount * Decimal(max(1, seats)), currency: currency)
    }
}

enum ProSubscriptionCatalog {
    static let yearlyProductID = "com.doublewaterapps.beforeshow.pro.yearly"
    static let lifetimeProductID = "com.doublewaterapps.beforeshow.pro.lifetime"
    static let yearlyDiscountProductID = "com.doublewaterapps.beforeshow.pro.yearly.discount"
    static let lifetimeDiscountProductID = "com.doublewaterapps.beforeshow.pro.lifetime.discount"

    /// 标准在售方案：年度 / 终身。
    static let standardPlans: [ProSubscriptionPlan] = [.yearly, .lifetime]

    static let allProductIDs: Set<String> = [
        yearlyProductID,
        lifetimeProductID,
        yearlyDiscountProductID,
        lifetimeDiscountProductID
    ]

    /// 目录参考价：仅用于 UI 占位（产品 ID / 方案映射），`isAvailable == false`，
    /// 生产环境不会展示这些 USD 价格，也不会据此允许购买。
    static let defaultProducts: [ProSubscriptionProduct] = [
        ProSubscriptionProduct(
            id: yearlyProductID,
            plan: .yearly,
            displayName: BSLocalization.text("BeforeShow Pro 年度"),
            priceText: BSLocalization.text("$4.99/年")
        ),
        ProSubscriptionProduct(
            id: lifetimeProductID,
            plan: .lifetime,
            displayName: BSLocalization.text("BeforeShow Pro 终身"),
            priceText: BSLocalization.text("$8.99")
        ),
        ProSubscriptionProduct(
            id: yearlyDiscountProductID,
            plan: .yearlyDiscount,
            displayName: BSLocalization.text("BeforeShow Pro 特惠年度"),
            priceText: BSLocalization.text("$3.99/年")
        ),
        ProSubscriptionProduct(
            id: lifetimeDiscountProductID,
            plan: .lifetimeDiscount,
            displayName: BSLocalization.text("BeforeShow Pro 特惠终身"),
            priceText: BSLocalization.text("$6.99")
        )
    ]
}

extension ProSubscriptionPlan {
    init?(productID: String) {
        switch productID {
        case ProSubscriptionCatalog.yearlyProductID:
            self = .yearly
        case ProSubscriptionCatalog.lifetimeProductID:
            self = .lifetime
        case ProSubscriptionCatalog.yearlyDiscountProductID:
            self = .yearlyDiscount
        case ProSubscriptionCatalog.lifetimeDiscountProductID:
            self = .lifetimeDiscount
        default:
            return nil
        }
    }
}
