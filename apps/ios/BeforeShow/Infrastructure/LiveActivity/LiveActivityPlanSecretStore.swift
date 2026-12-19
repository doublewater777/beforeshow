import Foundation
import Security

/// 设备端持有的随机管理凭据，用于验证该安装对云端实时活动计划的所有权（ADR 0044）。
enum LiveActivityPlanSecretStore {
    private static let keychainAccount = "live-activity-plan-secret"
    private static let userDefaultsFallbackKey = "com.doublewaterapps.beforeshow.liveActivityPlanSecret"

    static func current(userDefaults: UserDefaults = .standard) -> String {
        if let existing = BSKeychainStringStore.read(account: keychainAccount) {
            return existing
        }
        if let fallback = userDefaults.string(forKey: userDefaultsFallbackKey), !fallback.isEmpty {
            return fallback
        }

        let fresh = UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let status = BSKeychainStringStore.add(fresh, account: keychainAccount)
        if status == errSecSuccess || status == errSecDuplicateItem {
            return fresh
        }
        userDefaults.set(fresh, forKey: userDefaultsFallbackKey)
        return fresh
    }
}
