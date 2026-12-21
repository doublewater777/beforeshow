import Foundation
import RevenueCat

/// 把 RevenueCat 的 `CustomerInfo` 变化同步到 `ProEntitlementStorage.appStorageKey`，
/// 保持 paywall / settings / quota gate 的现有 read path 不动。
///
/// 启动时 `BeforeShowApp.init()` 会调一次 `refreshFromServer()` 把 RC 服务端的
/// entitlement 拉回本地；之后 RC 在 purchase / restore / server-to-server
/// notification 等事件触发时也会回调 `purchases(_:receivedCustomerInfo:)`。
final class ProEntitlementSyncDelegate: NSObject, PurchasesDelegate, @unchecked Sendable {
    static let shared = ProEntitlementSyncDelegate()

    private let key = ProEntitlementStorage.appStorageKey

    func purchases(_ purchases: Purchases, receivedCustomerInfo info: CustomerInfo) {
        let rcState = RevenueCatProSubscriptionStore.entitlement(from: info) ?? .free
        if rcState.isProActive {
            write(rcState)
        } else {
            Task { @MainActor in
                await reconcileAndWrite(rcState: rcState)
            }
        }
    }

    /// 启动时主动拉一次，避免 paywall / gate 看到过期的本地状态。
    @MainActor
    func refreshFromServer() async {
        var rcState: ProEntitlementState?
        do {
            let info = try await Purchases.shared.customerInfo()
            rcState = RevenueCatProSubscriptionStore.entitlement(from: info) ?? .free
        } catch {
            // 拉取失败保留 AppStorage 当前值，但仍检查 StoreKit 2 受邀席位。
        }
        if let rcState, rcState.isProActive {
            write(rcState)
            return
        }
        if let skState = await StoreKitMultiSeatBridge.activeEntitlement(
            for: ProSubscriptionCatalog.allProductIDs
        ) {
            write(skState)
            return
        }
        if let rcState {
            write(rcState)
        }
    }

    @MainActor
    private func reconcileAndWrite(rcState: ProEntitlementState) async {
        if let skState = await StoreKitMultiSeatBridge.activeEntitlement(
            for: ProSubscriptionCatalog.allProductIDs
        ) {
            write(skState)
        } else {
            write(rcState)
        }
    }

    private func write(_ state: ProEntitlementState) {
        let raw = ProEntitlementStorage.encode(state)
        // PurchasesDelegate 在主线程回调；UserDefaults 写主线程没问题。
        UserDefaults.standard.set(raw, forKey: key)
    }
}
