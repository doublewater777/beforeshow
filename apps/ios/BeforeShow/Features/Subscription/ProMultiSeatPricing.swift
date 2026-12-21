import Foundation
import StoreKit
import UIKit

/// 单个席位阶梯价格（来自 StoreKit 2 `SeatBasedPricing.PriceTier`）。
struct ProSeatPriceTier: Equatable, Sendable {
    let minimumSeats: Int
    let maximumSeats: Int?
    let perSeatPrice: Decimal
    let perSeatDisplayPrice: String
    let currencyCode: String?

    init(
        minimumSeats: Int,
        maximumSeats: Int? = nil,
        perSeatPrice: Decimal,
        perSeatDisplayPrice: String,
        currencyCode: String? = nil
    ) {
        self.minimumSeats = minimumSeats
        self.maximumSeats = maximumSeats
        self.perSeatPrice = perSeatPrice
        self.perSeatDisplayPrice = perSeatDisplayPrice
        self.currencyCode = currencyCode
    }
}

/// 订阅的多人阶梯价配置。仅当商品开启 Multi-Seat 且存在多人优惠阶梯时展示。
struct ProMultiSeatPricing: Equatable, Sendable {
    static let defaultMaxSelectableSeats = 6

    let tiers: [ProSeatPriceTier]
    let maxSelectableSeats: Int

    init(tiers: [ProSeatPriceTier], maxSelectableSeats: Int? = nil) {
        let sorted = tiers.sorted { $0.minimumSeats < $1.minimumSeats }
        self.tiers = sorted
        if let maxSelectableSeats {
            self.maxSelectableSeats = max(2, maxSelectableSeats)
        } else if let finiteUpperBound = sorted.compactMap(\.maximumSeats).max(),
                  sorted.last?.maximumSeats != nil {
            self.maxSelectableSeats = max(2, min(finiteUpperBound, Self.defaultMaxSelectableSeats))
        } else {
            self.maxSelectableSeats = Self.defaultMaxSelectableSeats
        }
    }

    /// 存在至少一个 2 人及以上的阶梯才展示拼单选择器。
    var hasDiscountTiers: Bool {
        tiers.contains { $0.minimumSeats >= 2 }
    }

    /// 1 人单价基准，用于计算阶梯省钱比例。
    var basePerSeatPrice: Decimal? {
        tier(for: 1)?.perSeatPrice ?? tiers.first?.perSeatPrice
    }

    /// 命中给定人数的阶梯（满足 `minimumSeats <= seats` 且不超过 `maximumSeats` 的最高阶梯）。
    func tier(for seats: Int) -> ProSeatPriceTier? {
        let normalized = max(1, seats)
        let matching = tiers.filter { tier in
            tier.minimumSeats <= normalized
                && (tier.maximumSeats == nil || normalized <= tier.maximumSeats!)
        }
        return matching.last ?? tiers.last { $0.minimumSeats <= normalized } ?? tiers.first
    }

    /// 比当前人数更便宜的下一个人数门槛（例如选 2 人时提示「4 人起 ¥22」）。
    func nextDiscountTier(after seats: Int) -> ProSeatPriceTier? {
        guard let current = tier(for: seats) else { return nil }
        return tiers.first { tier in
            tier.minimumSeats > max(1, seats)
                && tier.minimumSeats <= maxSelectableSeats
                && tier.perSeatPrice < current.perSeatPrice
        }
    }

    func totalPrice(for seats: Int) -> Decimal? {
        let normalized = max(1, seats)
        guard let matched = tier(for: normalized) else { return nil }
        return matched.perSeatPrice * Decimal(normalized)
    }

    func formattedTotalPrice(for seats: Int, locale: Locale = .current) -> String? {
        let normalized = max(1, seats)
        guard let matched = tier(for: normalized) else { return nil }
        if normalized == 1 {
            return matched.perSeatDisplayPrice
        }
        guard let total = totalPrice(for: normalized),
              let currencyCode = matched.currencyCode,
              !currencyCode.isEmpty else {
            return nil
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.locale = locale
        if Self.isExactInteger(total) && !matched.perSeatDisplayPrice.contains(".") {
            formatter.maximumFractionDigits = 0
        }
        return formatter.string(from: total as NSDecimalNumber)
            ?? total.formatted(.currency(code: currencyCode))
    }

    /// 相对 1 人单价的折扣百分比（四舍五入整数）；无折扣时返回 nil。
    func savingsPercent(for seats: Int) -> Int? {
        let normalized = max(1, seats)
        guard normalized >= 2,
              let base = basePerSeatPrice, base > 0,
              let current = tier(for: normalized)?.perSeatPrice,
              current < base else {
            return nil
        }
        let ratio = NSDecimalNumber(decimal: (base - current) / base).doubleValue
        let percent = Int((ratio * 100).rounded())
        return percent > 0 ? percent : nil
    }

    private static func isExactInteger(_ value: Decimal) -> Bool {
        var original = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &original, 0, .plain)
        return original == rounded
    }
}

/// StoreKit 2 Multi-Seat 能力封装：负责读取阶梯价、检查受邀/自购席位权益，以及弹出系统成员邀请页。
enum StoreKitMultiSeatBridge {
    /// 读取指定商品的 iOS 27.3+ 多人阶梯价；旧系统或未配置阶梯价时返回 nil。
    static func loadMultiSeatPricing(for productID: String) async -> ProMultiSeatPricing? {
        guard #available(iOS 27.3, *) else { return nil }
        guard let products = try? await StoreKit.Product.products(for: [productID]),
              let skProduct = products.first,
              skProduct.supportsMultiSeatPurchase,
              let subscription = skProduct.subscription else {
            return nil
        }
        let currencyCode = skProduct.priceFormatStyle.currencyCode
        for terms in subscription.pricingTerms {
            if case .seatBased(let seatBased) = terms.pricingModel {
                let mapped = seatBased.priceTiers.map { tier in
                    ProSeatPriceTier(
                        minimumSeats: tier.minimumSeats,
                        maximumSeats: tier.maximumSeats,
                        perSeatPrice: tier.billingInfo.price,
                        perSeatDisplayPrice: tier.billingInfo.displayPrice,
                        currencyCode: currencyCode
                    )
                }
                let pricing = ProMultiSeatPricing(tiers: mapped)
                return pricing.hasDiscountTiers ? pricing : nil
            }
        }
        return nil
    }

    /// 从 StoreKit 2 `Transaction.currentEntitlements` 检查 Pro 权益。
    /// 供受邀成员（`ownershipType == .assigned`）或刚完成 StoreKit 2 多人购尚未同步至 RC 时兜底。
    static func activeEntitlement(
        for productIDs: Set<String>,
        referenceDate: Date = Date()
    ) async -> ProEntitlementState? {
        var best: ProEntitlementState?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard productIDs.contains(transaction.productID),
                  transaction.revocationDate == nil else {
                continue
            }
            if let expiration = transaction.expirationDate, expiration <= referenceDate {
                continue
            }
            let candidate = ProEntitlementState.active(
                productID: transaction.productID,
                expirationDate: transaction.expirationDate
            )
            if shouldPrefer(candidate, over: best) {
                best = candidate
            }
        }
        return best
    }

    /// 返回当前用户作为**购买者**持有的、由 Apple 管理邀请的多人订阅 `originalTransactionID`。
    /// 单人订阅与受邀成员（`.assigned`）均返回 nil。
    static func activeAppleManagedMultiSeatOriginalTransactionID(
        for productID: String,
        referenceDate: Date = Date()
    ) async -> UInt64? {
        guard #available(iOS 27.3, *) else { return nil }
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard transaction.productID == productID,
                  transaction.revocationDate == nil,
                  transaction.ownershipType == .purchased,
                  transaction.purchasedQuantity > 1,
                  transaction.multiSeatInfo?.invitationManagement == .apple else {
                continue
            }
            if let expiration = transaction.expirationDate, expiration <= referenceDate {
                continue
            }
            return transaction.originalID
        }
        return nil
    }

    @MainActor
    static func presentInvitationSheet(originalTransactionID: UInt64) async throws {
        guard #available(iOS 27.3, *) else { return }
        guard let presenter = SystemPNGSharePresenter.topViewController() else { return }
        try await StoreKit.AppStore.presentMultiSeatInvitationSheet(
            from: presenter,
            originalTransactionID: originalTransactionID
        )
    }

    /// 从多人交易阶梯明细计算本次实收总价（纯函数，便于单测）。
    static func multiSeatRevenue(
        tierAmounts: [(price: Decimal, quantity: Int)],
        fallbackTransactionPrice: Decimal?,
        currencyCode: String?,
        isFreeTrial: Bool
    ) -> ProPurchaseRevenue? {
        guard !isFreeTrial,
              let currencyCode, !currencyCode.isEmpty else {
            return nil
        }
        let total: Decimal
        if !tierAmounts.isEmpty {
            total = tierAmounts.reduce(Decimal.zero) { partial, item in
                partial + item.price * Decimal(max(0, item.quantity))
            }
        } else if let fallbackTransactionPrice {
            total = fallbackTransactionPrice
        } else {
            return nil
        }
        guard total > 0 else { return nil }
        return ProPurchaseRevenue(amount: total, currency: currencyCode)
    }

    private static func shouldPrefer(
        _ candidate: ProEntitlementState,
        over current: ProEntitlementState?
    ) -> Bool {
        guard let current else { return true }
        switch (candidate, current) {
        case (.active(_, nil), .active(_, .some)):
            return true
        case (.active(_, let newDate?), .active(_, let oldDate?)):
            return newDate > oldDate
        default:
            return false
        }
    }
}
