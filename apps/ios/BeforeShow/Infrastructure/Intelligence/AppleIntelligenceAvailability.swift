import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 端侧 Apple 智能（FoundationModels）可用性抽象，方便业务层统一门控与单元测试注入。
protocol OnDeviceIntelligenceAvailabilityProviding: Sendable {
    var isAvailable: Bool { get }
}

struct LiveAppleIntelligenceAvailability: OnDeviceIntelligenceAvailabilityProviding {
    var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }
}

enum OnDeviceIntelligenceError: Error, Equatable, Sendable {
    case unavailable
    case timedOut
    case emptyResponse
}

/// 为端侧生成调用提供统一超时与取消保护，防止弱网或冷启动阻塞交互。
enum OnDeviceIntelligenceRunner {
    static func runWithTimeout<T: Sendable>(
        seconds: TimeInterval = 7.0,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(0.1, seconds) * 1_000_000_000))
                throw OnDeviceIntelligenceError.timedOut
            }
            guard let first = try await group.next() else {
                throw OnDeviceIntelligenceError.emptyResponse
            }
            group.cancelAll()
            return first
        }
    }
}
