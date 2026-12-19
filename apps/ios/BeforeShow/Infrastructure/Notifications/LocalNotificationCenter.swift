import Foundation
import Observation
import SwiftData
import UserNotifications

@MainActor
enum NotificationSchedulingStateStore {
    static func canonicalize(in modelContext: ModelContext) throws -> NotificationSchedulingState {
        let states = try modelContext.fetch(FetchDescriptor<NotificationSchedulingState>())
            .sorted(by: canonicalOrder)
        let canonical: NotificationSchedulingState
        if let existing = states.first {
            canonical = existing
        } else {
            canonical = NotificationSchedulingState()
            modelContext.insert(canonical)
        }

        if states.count > 1 {
            canonical.hasRequestedPermissionAfterFirstShow = states.contains {
                $0.hasRequestedPermissionAfterFirstShow
            }
            for duplicate in states.dropFirst() {
                modelContext.delete(duplicate)
            }
        }
        return canonical
    }

    private static func canonicalOrder(
        _ lhs: NotificationSchedulingState,
        _ rhs: NotificationSchedulingState
    ) -> Bool {
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

struct NotificationPortfolioRecordNormalization {
    let canonicalByIdentifier: [String: ShowNotificationScheduleRecord]
    let duplicates: [ShowNotificationScheduleRecord]
}

enum NotificationPortfolioRecordStore {
    static func normalize(
        records: [ShowNotificationScheduleRecord],
        modelRequests: [ScheduledShowNotification]
    ) -> NotificationPortfolioRecordNormalization {
        let desired = Dictionary(
            uniqueKeysWithValues: modelRequests.map { ($0.requestIdentifier, $0) }
        )
        let grouped = Dictionary(grouping: records, by: \.requestIdentifier)
        var canonical: [String: ShowNotificationScheduleRecord] = [:]
        var duplicates: [ShowNotificationScheduleRecord] = []

        for (identifier, candidates) in grouped {
            let expected = desired[identifier]
            let sorted = candidates.sorted { lhs, rhs in
                let lhsMatches = expected.map(lhs.matches) ?? false
                let rhsMatches = expected.map(rhs.matches) ?? false
                if lhsMatches != rhsMatches { return lhsMatches && !rhsMatches }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            if let keeper = sorted.first {
                canonical[identifier] = keeper
                duplicates.append(contentsOf: sorted.dropFirst())
            }
        }

        return NotificationPortfolioRecordNormalization(
            canonicalByIdentifier: canonical,
            duplicates: duplicates
        )
    }
}

@MainActor
@Observable
final class LocalNotificationCenter {
    static let shared = LocalNotificationCenter()

    private(set) var cachedAuthorizationState: NotificationAuthorizationState = .notDetermined
    private(set) var hasResolvedAuthorizationState = false

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private let planner = NotificationPortfolioPlanner()
    @ObservationIgnored private var modelContainer: ModelContainer?
    @ObservationIgnored private var isReconciling = false
    @ObservationIgnored private var isRequestingAuthorization = false
    @ObservationIgnored private var reconciliationWaiters: [CheckedContinuation<Void, Never>] = []

    private init() {}

    func configure(with container: ModelContainer) {
        self.modelContainer = container
        center.setNotificationCategories([ListeningNotificationCategory.category])
    }

    /// Listening producers notify only the configured application store after a saved change.
    func listeningDataDidChange(in container: ModelContainer) {
        guard modelContainer === container else { return }
        Task { await reconcilePortfolio() }
    }

    /// 重新编排待发通知组合
    @discardableResult
    func reconcilePortfolio(now: Date = Date()) async -> Bool {
        guard let container = modelContainer else { return false }
        return await reconcilePortfolio(in: ModelContext(container), now: now)
    }

    func authorizationState() async -> NotificationAuthorizationState {
        let state = NotificationAuthorizationState(await center.notificationSettings().authorizationStatus)
        cachedAuthorizationState = state
        hasResolvedAuthorizationState = true
        return state
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        let granted: Bool
        do {
            granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            granted = false
        }
        _ = await authorizationState()
        return granted
    }

    /// 统一的系统通知权限请求入口：串行防重入、记录已自动询问状态、上报结果并重排通知组合。
    @discardableResult
    func requestAuthorization(
        source: AnalyticsEvent.NotificationPermissionPromptSource,
        in context: ModelContext? = nil
    ) async -> Bool {
        guard !isRequestingAuthorization else { return false }
        isRequestingAuthorization = true
        defer { isRequestingAuthorization = false }

        if let context {
            do {
                let schedulingState = try NotificationSchedulingStateStore.canonicalize(in: context)
                if !schedulingState.hasRequestedPermissionAfterFirstShow {
                    schedulingState.recordPermissionRequest()
                    try context.save()
                }
            } catch {
                context.rollback()
            }
        }

        let granted = await requestAuthorization()
        ProductAnalytics.capture(.notificationPermissionPrompted(source: source, granted: granted))
        if let context {
            await reconcilePortfolio(in: ModelContext(context.container))
        } else {
            await reconcilePortfolio()
        }
        return granted
    }

    /// 显式提醒意图（如音乐节标记「想看」演出）触发：仅在权限尚未决定且有未来提醒价值时询问一次。
    @discardableResult
    func requestAuthorizationIfNeededForExplicitIntent(
        hasFutureReminder: Bool,
        source: AnalyticsEvent.NotificationPermissionPromptSource,
        in context: ModelContext
    ) async -> Bool {
        guard !isRequestingAuthorization else { return false }
        let state = await authorizationState()
        guard NotificationPermissionPolicy().shouldRequestOnExplicitReminderIntent(
            authorizationState: state,
            hasFutureReminder: hasFutureReminder
        ) else {
            return false
        }
        return await requestAuthorization(source: source, in: context)
    }

    /// 只给当前现场排全部节点，其他现场只排开场前 3 小时（ADR 0037）。
    /// 先把已送达的推荐通知计为露出，再按此刻的推荐事实重排。
    @discardableResult
    func reconcilePortfolio(
        in context: ModelContext,
        now: Date = Date()
    ) async -> Bool {
        // Capture fresh facts only after earlier system writes have finished.
        if isReconciling {
            await withCheckedContinuation { reconciliationWaiters.append($0) }
        } else {
            isReconciling = true
        }
        defer {
            if reconciliationWaiters.isEmpty { isReconciling = false }
            else { reconciliationWaiters.removeFirst().resume() }
        }
        let facts = await FeatureUsageEnvironment.refresh()
        let authorization = await authorizationState()
        do {
            let shows = try context.fetch(FetchDescriptor<Show>())
            let records = try context.fetch(FetchDescriptor<ShowNotificationScheduleRecord>())
            let selection = CurrentShowSelectionStore.canonical(
                in: try context.fetch(FetchDescriptor<CurrentShowSelection>())
            )
            let currentShowID = CurrentShowSession()
                .selectCurrentShow(from: shows, manualSelection: selection, now: now)?.id
            let analyticsContext = AnalyticsContext(
                shows: shows,
                currentShowID: currentShowID,
                isPro: ProEntitlementStorage.decode(
                    UserDefaults.standard.string(forKey: ProEntitlementStorage.appStorageKey) ?? ""
                ).isProActive,
                hasWidget: facts.hasInstalledWidget,
                hasNotificationPermission: authorization.allowsDelivery,
                now: now
            )
            ProductAnalytics.register(analyticsContext)
            ProductAnalytics.setPersonProperties(analyticsContext)

            if authorization.allowsDelivery {
                try Self.recordDeliveredRecommendations(records, now: now, in: context)
            }
            try FeatureRecommendationLedger.deleteOrphans(validShowIDs: Set(shows.map(\.id)), in: context)
            let recommendations = FeatureRecommendationLedger.snapshot(
                shows: shows,
                records: try context.fetch(FetchDescriptor<FeatureRecommendationRecord>()),
                facts: facts,
                now: now
            )

            var listeningRoster = try shows.first { $0.id == currentShowID }.map {
                try ListeningReminderRosterReader.read(show: $0, in: context)
            }
            if let show = shows.first(where: { $0.id == currentShowID }) {
                let calendar = show.timingCalendar()
                for notification in await center.deliveredNotifications()
                    where notification.date <= now
                        && notification.request.identifier.hasPrefix(show.id.uuidString + ".listeningReminder.") {
                    guard let discID = NotificationDeepLink(userInfo: notification.request.content.userInfo)?.discID else { continue }
                    listeningRoster?.deliveredDiscIDsByDay[calendar.startOfDay(for: notification.date)] = discID
                }
            }
            let plan = planner.plan(
                shows: shows,
                existingRecords: records,
                currentShowID: currentShowID,
                recommendations: recommendations,
                currentListeningRoster: listeningRoster,
                liveActivityOpenings: LiveActivityOpeningCoverage().coveredOpenings(now: now),
                now: now
            )
            let normalization = NotificationPortfolioRecordStore.normalize(
                records: records,
                modelRequests: plan.modelRequests
            )

            for duplicate in normalization.duplicates {
                context.delete(duplicate)
            }

            let pendingByIdentifier = Dictionary(
                uniqueKeysWithValues: await center.pendingNotificationRequests().map { ($0.identifier, $0) }
            )
            let pendingIdentifiers = Set(pendingByIdentifier.keys)
            let scheduledByIdentifier = Dictionary(
                uniqueKeysWithValues: plan.scheduledRequests.map { ($0.requestIdentifier, $0) }
            )
            let modelByIdentifier = Dictionary(
                uniqueKeysWithValues: plan.modelRequests.map { ($0.requestIdentifier, $0) }
            )
            let scheduledIdentifiers = Set(scheduledByIdentifier.keys)
            let modelIdentifiers = Set(modelByIdentifier.keys)

            let staleRecords = normalization.canonicalByIdentifier.filter {
                !modelIdentifiers.contains($0.key)
            }
            let staleIdentifiers = Array(Set(staleRecords.map(\.key)).union(pendingIdentifiers.filter {
                guard let prefix = $0.split(separator: ".").first else { return false }
                return UUID(uuidString: String(prefix)) != nil && !scheduledIdentifiers.contains($0)
            }))
            if !staleIdentifiers.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: staleIdentifiers)
            }
            for (_, record) in staleRecords {
                context.delete(record)
            }

            var identifiersNeedingSystemWrite = Set<String>()
            for identifier in scheduledIdentifiers {
                guard let request = scheduledByIdentifier[identifier] else { continue }
                if await LiveActivityReminderLedger.shared.isHandedOverOrConsumed(notificationIdentifier: identifier) {
                    if pendingIdentifiers.contains(identifier) {
                        center.removePendingNotificationRequests(withIdentifiers: [identifier])
                    }
                    continue
                }
                let existing = normalization.canonicalByIdentifier[identifier]
                if existing == nil
                    || existing?.matches(request) != true
                    || NotificationDeepLink(userInfo: pendingByIdentifier[identifier]?.content.userInfo ?? [:]) != request.deepLink
                    || pendingByIdentifier[identifier]?.content.categoryIdentifier != request.categoryIdentifier {
                    identifiersNeedingSystemWrite.insert(identifier)
                }
            }

            for identifier in modelIdentifiers {
                guard let request = modelByIdentifier[identifier] else { continue }
                if let existing = normalization.canonicalByIdentifier[identifier] {
                    if !existing.matches(request) {
                        existing.apply(request)
                    }
                } else {
                    context.insert(Self.makeRecord(from: request))
                }
            }

            // Keep deferred requests and due show-day markers in SwiftData, but only
            // the active 56-request portfolio belongs in the system pending queue.
            let deferredIdentifiers = modelIdentifiers.subtracting(scheduledIdentifiers)
            let deferredPending = deferredIdentifiers.intersection(pendingIdentifiers)
            if !deferredPending.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: Array(deferredPending))
            }

            var didScheduleEveryRequest = true
            for identifier in identifiersNeedingSystemWrite.sorted() {
                guard let request = scheduledByIdentifier[identifier] else { continue }
                do {
                    try await center.add(request.makeNotificationRequest())
                } catch {
                    didScheduleEveryRequest = false
                }
            }

            try context.save()
            await removeDeliveredRecommendationsAlreadyUsed(recommendations)
            if let show = shows.first(where: { $0.id == currentShowID }),
               let last = listeningRoster?.lastListenedAt, show.timingCalendar().isDate(last, inSameDayAs: now) {
                let stale = await center.deliveredNotifications().filter {
                    $0.request.identifier.hasPrefix(show.id.uuidString + ".listeningReminder.")
                }.map { $0.request.identifier }
                center.removeDeliveredNotifications(withIdentifiers: stale)
            }
            return didScheduleEveryRequest
        } catch {
            context.rollback()
            return false
        }
    }

    /// 推荐通知送达算一次露出：触发时刻已过的推荐节点按触发那天记一次。
    private static func recordDeliveredRecommendations(
        _ records: [ShowNotificationScheduleRecord],
        now: Date,
        in context: ModelContext
    ) throws {
        for record in records where record.fireDate <= now && record.isBackfill != true {
            guard let feature = record.feature else { continue }
            try FeatureRecommendationLedger.recordExposure(
                showID: record.showID,
                feature: feature,
                dayKey: FeatureRecommendationDay.key(for: record.fireDate),
                in: context
            )
        }
    }

    /// 用户已经用过或点过的功能，撤掉通知中心里还在推荐它的通知。
    private func removeDeliveredRecommendationsAlreadyUsed(_ recommendations: FeatureRecommendationSnapshot) async {
        let delivered = await center.deliveredNotifications()
        let stale = delivered.compactMap { notification -> String? in
            guard let link = NotificationDeepLink(userInfo: notification.request.content.userInfo),
                  let feature = link.feature else {
                return nil
            }
            let context = recommendations.context(for: link.showID)
            let isDone = context.used.contains(feature) || context.records[feature]?.isHandled == true
            return isDone ? notification.request.identifier : nil
        }
        if !stale.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: stale)
        }
    }

    private static func makeRecord(
        from request: ScheduledShowNotification
    ) -> ShowNotificationScheduleRecord {
        let record = ShowNotificationScheduleRecord(
            showID: request.showID,
            milestone: request.milestone,
            fireDate: request.fireDate,
            showStartTime: request.showStartTime
        )
        record.apply(request)
        return record
    }

    #if DEBUG
    func printPendingRequests() async {
        let pending = await center.pendingNotificationRequests()
        print("[BeforeShow] Pending notification requests: \(pending.count)")
        for request in pending {
            let triggerDate = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            print("  • \(request.identifier) | \(request.content.title) / \(request.content.body) | fire: \(String(describing: triggerDate))")
        }
    }
    #endif
}
