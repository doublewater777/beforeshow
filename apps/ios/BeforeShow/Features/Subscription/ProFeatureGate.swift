import Foundation

struct ProFeatureGate {
    static let freeShowCapacity = 15

    /// Resolves the effective free show capacity from PostHog experiment flag while
    /// grandfathering existing users who already hold more than 8 shows.
    static func effectiveFreeShowCapacity(
        variantKey: String? = RemoteConfig.variantKey(RemoteConfig.FlagKey.freeShowCapacityVariant),
        existingSelfAddedCount: Int = 0
    ) -> Int {
        let experimentalCap = FreeShowCapacityExperiment.resolve(variantKey: variantKey).variant.capacity
        if existingSelfAddedCount > 8 {
            return max(experimentalCap, freeShowCapacity)
        }
        return experimentalCap
    }

    func canAddShow(
        from shows: [Show],
        entitlement: ProEntitlementState
    ) -> Bool {
        guard !entitlement.isProActive else { return true }
        let currentCount = selfAddedShowCount(from: shows)
        let cap = Self.effectiveFreeShowCapacity(existingSelfAddedCount: currentCount)
        return currentCount < cap
    }

    func selfAddedShowCount(from shows: [Show]) -> Int {
        shows.filter(\.countsTowardFreeShowCapacity).count
    }
}
