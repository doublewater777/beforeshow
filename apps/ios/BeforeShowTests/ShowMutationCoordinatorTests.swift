import Foundation
import SwiftData
import XCTest
@testable import BeforeShow

final class ShowMutationCoordinatorTests: XCTestCase {
    @MainActor
    private func makeContainer(
        _ additionalModels: any PersistentModel.Type...
    ) throws -> ModelContainer {
        let coreModels: [any PersistentModel.Type] = [
            Show.self,
            CurrentShowSelection.self,
            NotificationSchedulingState.self,
            ShowOpeningFamiliarityBaseline.self,
            ShowOpeningArtistTier.self,
            ShowArtistListeningPreference.self
        ]
        return try ModelContainer(
            for: Schema(coreModels + additionalModels),
            configurations: ModelConfiguration(
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
        )
    }

    @MainActor
    func testDraftCommitSurvivesPostCommitSyncFailures() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let show = try Show(name: "原现场", date: start, startTime: start)
        context.insert(show)
        try context.save()

        var committedNameSeenByNotificationSync: String?
        var committedNameSeenByWidgetSync: String?
        let effects = CurrentShowPostCommitEffects(
            reconcileNotifications: { _ in
                let verificationContext = ModelContext(container)
                committedNameSeenByNotificationSync = try? verificationContext
                    .fetch(FetchDescriptor<Show>())
                    .first?
                    .name
                return false
            },
            syncWidget: { _, _ in
                let verificationContext = ModelContext(container)
                committedNameSeenByWidgetSync = try? verificationContext
                    .fetch(FetchDescriptor<Show>())
                    .first?
                    .name
                return true
            }
        )

        let didSync = try await ShowMutationCoordinator.applyDraft(
            ShowDraft(show: show).renaming(to: "已提交现场"),
            to: show,
            shows: [show],
            selections: [],
            notificationStates: [],
            in: context,
            effects: effects
        )

        let verificationContext = ModelContext(container)
        let storedShow = try XCTUnwrap(verificationContext.fetch(FetchDescriptor<Show>()).first)
        XCTAssertEqual(storedShow.name, "已提交现场")
        XCTAssertEqual(committedNameSeenByNotificationSync, "已提交现场")
        XCTAssertEqual(committedNameSeenByWidgetSync, "已提交现场")
        XCTAssertFalse(didSync)
    }

    @MainActor
    func testAddingEndTimeInsideAnExistingFootprintUpdatesPassportHoursAfterSaving() async throws {
        // Existing footprints include older records with no historical-import flag,
        // as well as shows whose original end was recorded automatically.
        for (historicalFlag, automaticallyEnded) in [(false as Bool?, false), (nil, false), (false, true), (true, true)] {
            let container = try makeContainer()
            let context = container.mainContext
            let start = ISO8601DateFormatter().date(from: "2026-08-15T11:00:00Z")!
            let show = try Show(name: "已有足迹补填结束时间", date: start, startTime: start,
                                timeZoneIdentifier: "Asia/Shanghai")
            if automaticallyEnded { show.markEnded(at: start.addingTimeInterval(4 * 3_600)) }
            show.wasAddedAsHistorical = historicalFlag
            context.insert(show)
            try context.save()
            let now = start.addingTimeInterval(10 * 86_400)
            XCTAssertNil(show.endTime)
            XCTAssertEqual(FootprintArchiveBuilder.make(shows: [show], now: now).shows.count, 1)

            var draft = ShowDraft(show: show)
            draft.endDate = start
            draft.endTime = start.addingTimeInterval(3 * 3_600)
            _ = try await ShowMutationCoordinator.applyDraft(
                draft, to: show, shows: [show], selections: [], notificationStates: [],
                in: context, effects: .skipped
            )

            let verification = ModelContext(container)
            let stored = try XCTUnwrap(verification.fetch(FetchDescriptor<Show>()).first)
            XCTAssertEqual(stored.endTime, draft.endTime)
            XCTAssertEqual(stored.wasAddedAsHistorical, historicalFlag)
            let archive = FootprintArchiveBuilder.make(shows: [stored], now: now)
            XCTAssertEqual(archive.totalDurationMinutes, 180)
            XCTAssertEqual(archive.totalDurationMinutes / 60, 3, "Passport HRS must update after adding the end time")
        }
    }

    @MainActor
    func testStatusCommitPreservesUserCurrentBeforeFailedNotificationReconcile() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let start = Date(timeIntervalSinceNow: 86_400)
        let show = try Show(name: "将取消的现场", date: start, startTime: start)
        let selection = CurrentShowSelection(selectedShowID: show.id)
        context.insert(show)
        context.insert(selection)
        try context.save()

        var widgetSelectionID: UUID?
        let effects = CurrentShowPostCommitEffects(
            reconcileNotifications: { _ in
                let verificationContext = ModelContext(container)
                let storedShow = try? verificationContext.fetch(FetchDescriptor<Show>()).first
                let storedSelections = (try? verificationContext
                    .fetch(FetchDescriptor<CurrentShowSelection>())) ?? []
                let storedNotificationStates = (try? verificationContext
                    .fetch(FetchDescriptor<NotificationSchedulingState>())) ?? []

                XCTAssertEqual(storedShow?.changeStatus, .canceled)
                XCTAssertEqual(storedSelections.first?.selectedShowID, show.id)
                XCTAssertTrue(storedNotificationStates.isEmpty)
                return false
            },
            syncWidget: { _, durableSelection in
                widgetSelectionID = durableSelection?.selectedShowID
                return true
            }
        )

        let result = await ShowMutationCoordinator.updateStatus(
            show: show,
            message: "已记录取消",
            shows: [show],
            selections: [selection],
            notificationStates: [],
            in: context,
            effects: effects,
            mutation: { show.markCanceled() }
        )

        let verificationContext = ModelContext(container)
        XCTAssertEqual(
            try XCTUnwrap(verificationContext.fetch(FetchDescriptor<Show>()).first).changeStatus,
            .canceled
        )
        XCTAssertEqual(
            try XCTUnwrap(
                verificationContext.fetch(FetchDescriptor<CurrentShowSelection>()).first
            ).selectedShowID,
            show.id
        )
        XCTAssertTrue(
            try verificationContext.fetch(FetchDescriptor<NotificationSchedulingState>()).isEmpty
        )
        XCTAssertEqual(widgetSelectionID, show.id)
        XCTAssertEqual(result.tone, .neutral)
        XCTAssertEqual(result.message, "已记录取消，同步暂未更新")
    }

    @MainActor
    func testCurrentSelectionCommitsBeforeIndependentPostCommitSync() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let nearestDate = Date(timeIntervalSinceNow: 86_400)
        let chosenDate = Date(timeIntervalSinceNow: 7 * 86_400)
        let nearest = try Show(name: "最近现场", date: nearestDate, startTime: nearestDate)
        let chosen = try Show(name: "手动现场", date: chosenDate, startTime: chosenDate)
        context.insert(nearest)
        context.insert(chosen)
        try context.save()

        var widgetSelectionID: UUID?
        let effects = CurrentShowPostCommitEffects(
            reconcileNotifications: { _ in
                let verificationContext = ModelContext(container)
                let storedSelections = (try? verificationContext
                    .fetch(FetchDescriptor<CurrentShowSelection>())) ?? []
                let storedNotificationStates = (try? verificationContext
                    .fetch(FetchDescriptor<NotificationSchedulingState>())) ?? []

                XCTAssertEqual(storedSelections.first?.selectedShowID, chosen.id)
                XCTAssertTrue(storedNotificationStates.isEmpty)
                return true
            },
            syncWidget: { _, durableSelection in
                widgetSelectionID = durableSelection?.selectedShowID
                return true
            }
        )

        let didSync = try await ShowMutationCoordinator.selectCurrentShow(
            showID: chosen.id,
            shows: [nearest, chosen],
            selections: [],
            notificationStates: [],
            in: context,
            effects: effects
        )

        XCTAssertTrue(didSync)
        XCTAssertEqual(widgetSelectionID, chosen.id)
        XCTAssertTrue(try context.fetch(FetchDescriptor<NotificationSchedulingState>()).isEmpty)
    }

    @MainActor
    func testDeleteCurrentShowCommitsDeterministicFallbackBeforePostCommitSync() async throws {
        let container = try makeContainer(
            MemoryFragment.self,
            MemoryMediaItem.self,
            ShowAsset.self,
            DynamicCover.self
        )
        let context = container.mainContext
        let deletedDate = Date(timeIntervalSinceNow: 86_400)
        let nextDate = Date(timeIntervalSinceNow: 2 * 86_400)
        let deleted = try Show(name: "待删除现场", date: deletedDate, startTime: deletedDate)
        let next = try Show(name: "下一场现场", date: nextDate, startTime: nextDate)
        let selection = CurrentShowSelection(selectedShowID: deleted.id)
        context.insert(deleted)
        context.insert(next)
        context.insert(selection)
        try context.save()

        var widgetShowIDs: [UUID] = []
        var widgetSelectionID: UUID?
        let effects = CurrentShowPostCommitEffects(
            reconcileNotifications: { _ in
                let verificationContext = ModelContext(container)
                let storedShows = (try? verificationContext.fetch(FetchDescriptor<Show>())) ?? []
                let storedSelections = (try? verificationContext
                    .fetch(FetchDescriptor<CurrentShowSelection>())) ?? []

                XCTAssertEqual(storedShows.map(\.id), [next.id])
                XCTAssertEqual(storedSelections.first?.selectedShowID, next.id)
                return true
            },
            syncWidget: { shows, durableSelection in
                widgetShowIDs = shows.map(\.id)
                widgetSelectionID = durableSelection?.selectedShowID
                return true
            }
        )

        let result = try await ShowDeletionCoordinator.delete(
            deleted,
            from: [deleted, next],
            selections: [selection],
            notificationStates: [],
            in: context,
            effects: effects
        )

        XCTAssertEqual(result, .complete(didSync: true))
        XCTAssertEqual(widgetShowIDs, [next.id])
        XCTAssertEqual(widgetSelectionID, next.id)
    }

    func testDuplicateMatcherNormalizesFormattingAndRejectsNearDuplicates() throws {
        let start = Date(timeIntervalSince1970: 2_000_100_000)
        let first = try Show(
            name: "TEST Live",
            date: start,
            startTime: start,
            city: "上海",
            venueName: "MAO Livehouse",
            artists: [ArtistSlot(name: "Example Band")]
        )
        let formattingVariant = try Show(
            name: "test-live",
            date: start,
            startTime: start,
            city: "上海",
            venueName: "MAO Livehouse",
            artists: [ArtistSlot(name: "example band")]
        )
        let otherVenue = try Show(
            name: "TEST Live",
            date: start,
            startTime: start,
            city: "上海",
            venueName: "另一场馆",
            artists: [ArtistSlot(name: "Example Band")]
        )
        let nextNight = try Show(
            name: "TEST Live",
            date: start.addingTimeInterval(86_400),
            startTime: start.addingTimeInterval(86_400),
            city: "上海",
            venueName: "MAO Livehouse",
            artists: [ArtistSlot(name: "Example Band")]
        )

        XCTAssertTrue(ShowDuplicateMatcher.isDuplicate(first, formattingVariant))
        XCTAssertFalse(ShowDuplicateMatcher.isDuplicate(first, otherVenue))
        XCTAssertFalse(ShowDuplicateMatcher.isDuplicate(first, nextNight))
    }

    @MainActor
    func testAddShowPersistenceMergesSecondLogicalDuplicate() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let now = Date()
        let start = now.addingTimeInterval(7 * 86_400)
        let first = try Show(
            name: "重复现场",
            date: start,
            startTime: start,
            city: "上海",
            venueName: "测试场馆",
            artists: [ArtistSlot(name: "测试艺人", avatarURL: "https://example.com/a.jpg", appleMusicArtistID: "am-100")]
        )
        let duplicate = try Show(
            name: " 重复现场 ",
            date: start,
            startTime: start,
            city: "上海",
            venueName: "测试场馆",
            venueAddress: "浦东新区世博大道1200号",
            artists: [ArtistSlot(name: "测试艺人"), ArtistSlot(name: "特邀嘉宾")],
            coverImageURL: "https://beforeshow.doublewaterapps.com/approvals/covers/sh-2026-6635.jpg",
            sourceURL: "https://beforeshow.doublewaterapps.com/s/test"
        )

        _ = try await AddShowPersistenceCoordinator.persist(
            first,
            lifecycle: .future,
            selections: [],
            notificationStates: [],
            in: context,
            now: now,
            effects: .skipped
        )
        let selections = try context.fetch(FetchDescriptor<CurrentShowSelection>())
        let notificationStates = try context.fetch(FetchDescriptor<NotificationSchedulingState>())

        let mergedResult = try await AddShowPersistenceCoordinator.persist(
            duplicate,
            lifecycle: .future,
            selections: selections,
            notificationStates: notificationStates,
            in: context,
            now: now,
            effects: .skipped
        )

        XCTAssertEqual(mergedResult.outcome, .merged)
        XCTAssertEqual(mergedResult.savedShowID, first.id)
        let allShows = try context.fetch(FetchDescriptor<Show>())
        XCTAssertEqual(allShows.count, 1)
        let persisted = try XCTUnwrap(allShows.first)
        XCTAssertEqual(persisted.id, first.id)
        XCTAssertEqual(persisted.name, "重复现场")
        XCTAssertEqual(persisted.venueAddress, "浦东新区世博大道1200号")
        XCTAssertEqual(persisted.coverImageURL, "https://beforeshow.doublewaterapps.com/approvals/covers/sh-2026-6635.jpg")
        XCTAssertEqual(persisted.sourceURL, "https://beforeshow.doublewaterapps.com/s/test")
        XCTAssertEqual(persisted.artistNames, ["测试艺人", "特邀嘉宾"])
        XCTAssertEqual(persisted.artists.first?.appleMusicArtistID, "am-100")
    }

    @MainActor
    func testAddingAnotherShowDoesNotStealDurableCurrentShow() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let now = Date()
        let currentDate = now.addingTimeInterval(3 * 86_400)
        let addedDate = now.addingTimeInterval(86_400)
        let current = try Show(name: "用户当前", date: currentDate, startTime: currentDate)
        let selection = CurrentShowSelection(selectedShowID: current.id)
        context.insert(current)
        context.insert(selection)
        try context.save()

        let added = try Show(name: "新加入", date: addedDate, startTime: addedDate)
        let result = try await AddShowPersistenceCoordinator.persist(
            added,
            lifecycle: .future,
            selections: [selection],
            notificationStates: [],
            in: context,
            now: now,
            effects: .skipped
        )

        XCTAssertEqual(result.outcome, .future)
        XCTAssertEqual(selection.selectedShowID, current.id)
        XCTAssertNotNil(result.notificationState)
    }

    @MainActor
    func testFirstUpcomingShowBecomesCurrentAndCanScheduleNotifications() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let now = Date()
        let start = now.addingTimeInterval(3 * 86_400)
        let show = try Show(name: "第一场", date: start, startTime: start)

        let result = try await AddShowPersistenceCoordinator.persist(
            show,
            lifecycle: .future,
            selections: [],
            notificationStates: [],
            in: context,
            now: now,
            effects: .skipped
        )

        let selection = try XCTUnwrap(
            context.fetch(FetchDescriptor<CurrentShowSelection>()).first
        )
        XCTAssertEqual(selection.selectedShowID, show.id)
        XCTAssertEqual(selection.isManual, false)
        XCTAssertEqual(selection.selectionPolicyVersion, 2)
        XCTAssertNotNil(result.notificationState)
        XCTAssertEqual(result.outcome, .current)
    }

    @MainActor
    func testAddingAfterPinnedShowHasEndedTakesOverCurrentShow() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let now = Date()
        let pastDate = now.addingTimeInterval(-30 * 86_400)
        let old = try Show(name: "钉住的旧现场", date: pastDate, startTime: pastDate)
        let selection = CurrentShowSelection(selectedShowID: old.id)
        context.insert(old)
        context.insert(selection)
        try context.save()

        let nextDate = now.addingTimeInterval(5 * 86_400)
        let next = try Show(name: "下一场", date: nextDate, startTime: nextDate)
        let result = try await AddShowPersistenceCoordinator.persist(
            next, lifecycle: .future, in: context, now: now, effects: .skipped
        )

        XCTAssertEqual(result.outcome, .current)
        XCTAssertEqual(selection.selectedShowID, next.id)
        XCTAssertEqual(selection.isManual, false)
    }

    @MainActor
    func testAddingDuringPostShowStayTakesOverCurrentShow() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let now = Date()
        let yesterday = now.addingTimeInterval(-86_400)
        let finished = try Show(name: "昨晚", date: yesterday, startTime: yesterday)
        finished.markEnded(at: yesterday.addingTimeInterval(3 * 3600))
        let selection = CurrentShowSelection(selectedShowID: finished.id)
        context.insert(finished)
        context.insert(selection)
        try context.save()

        let nextDate = now.addingTimeInterval(10 * 86_400)
        let next = try Show(name: "下一场", date: nextDate, startTime: nextDate)
        let result = try await AddShowPersistenceCoordinator.persist(
            next, lifecycle: .future, in: context, now: now, effects: .skipped
        )

        XCTAssertEqual(result.outcome, .current)
        XCTAssertEqual(selection.selectedShowID, next.id)
    }

    @MainActor
    func testConfirmedLiveShowBecomesCurrentEvenWithManualSelection() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let now = Date()
        let laterDate = now.addingTimeInterval(7 * 86_400)
        let upcoming = try Show(name: "手动选的", date: laterDate, startTime: laterDate)
        let selection = CurrentShowSelection(selectedShowID: upcoming.id)
        context.insert(upcoming)
        context.insert(selection)
        try context.save()

        let startedAt = now.addingTimeInterval(-3600)
        let live = try Show(name: "正在现场", date: startedAt, startTime: startedAt)
        let result = try await AddShowPersistenceCoordinator.persist(
            live, lifecycle: .live, in: context, now: now, effects: .skipped
        )

        XCTAssertEqual(result.outcome, .current)
        XCTAssertEqual(selection.selectedShowID, live.id)
        XCTAssertEqual(selection.isManual, true)
    }

    @MainActor
    func testAutoEarlierShowReplacesAutomaticSelection() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let now = Date()
        let currentDate = now.addingTimeInterval(3 * 86_400)
        let addedDate = now.addingTimeInterval(86_400)
        let current = try Show(name: "旧现场", date: currentDate, startTime: currentDate)
        let selection = CurrentShowSelection(selectedShowID: current.id, isManual: false)
        context.insert(current)
        context.insert(selection)
        try context.save()

        let added = try Show(name: "更近的现场", date: addedDate, startTime: addedDate)
        let result = try await AddShowPersistenceCoordinator.persist(
            added,
            lifecycle: .future,
            selections: [selection],
            notificationStates: [],
            in: context,
            now: now,
            effects: .skipped
        )

        let updatedSelection = try XCTUnwrap(
            context.fetch(FetchDescriptor<CurrentShowSelection>()).first
        )
        XCTAssertEqual(updatedSelection.selectedShowID, added.id)
        XCTAssertEqual(result.outcome, .current)
    }

    @MainActor
    func testAddShowPreservesManualSelection() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let now = Date()
        let currentDate = now.addingTimeInterval(3 * 86_400)
        let addedDate = now.addingTimeInterval(86_400)
        let current = try Show(name: "旧现场", date: currentDate, startTime: currentDate)
        let selection = CurrentShowSelection(selectedShowID: current.id)
        context.insert(current)
        context.insert(selection)
        try context.save()

        let added = try Show(name: "新加入现场", date: addedDate, startTime: addedDate)
        let result = try await AddShowPersistenceCoordinator.persist(
            added,
            lifecycle: .future,
            selections: [selection],
            notificationStates: [],
            in: context,
            now: now,
            effects: .skipped
        )

        let updatedSelection = try XCTUnwrap(
            context.fetch(FetchDescriptor<CurrentShowSelection>()).first
        )
        XCTAssertEqual(updatedSelection.selectedShowID, current.id)
        XCTAssertEqual(result.outcome, .future)
    }

    @MainActor
    func testAddPersistSyncsNotificationsAndWidgetOnlyAfterSaveIsVisible() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let now = Date()
        let start = now.addingTimeInterval(3 * 86_400)
        let show = try Show(name: "第一场", date: start, startTime: start)
        var events: [String] = []
        let effects = CurrentShowPostCommitEffects(
            reconcileNotifications: { syncContext in
                let stored = (try? syncContext.fetch(FetchDescriptor<Show>())) ?? []
                XCTAssertEqual(stored.map(\.name), ["第一场"])
                events.append("notifications")
                return true
            },
            syncWidget: { shows, selection in
                XCTAssertEqual(shows.map(\.name), ["第一场"])
                XCTAssertEqual(selection?.selectedShowID, show.id)
                events.append("widget")
                return true
            }
        )

        let result = try await AddShowPersistenceCoordinator.persist(
            show,
            lifecycle: .future,
            selections: [],
            notificationStates: [],
            in: context,
            now: now,
            effects: effects,
            beforePostCommit: { _ in
                let stored = (try? context.fetch(FetchDescriptor<Show>())) ?? []
                XCTAssertEqual(stored.map(\.name), ["第一场"])
                events.append("saved")
            }
        )

        XCTAssertEqual(events, ["saved", "notifications", "widget"])
        XCTAssertEqual(result.committedState.selection?.selectedShowID, show.id)
        XCTAssertEqual(result.outcome, .current)
    }

    @MainActor
    func testDeletionNotifiesObserversAfterDurableDeleteBeforePostCommitSync() async throws {
        let container = try makeContainer(
            MemoryFragment.self,
            MemoryMediaItem.self,
            ShowAsset.self,
            DynamicCover.self
        )
        let context = container.mainContext
        let start = Date(timeIntervalSinceNow: 86_400)
        let show = try Show(name: "删除交接测试", date: start, startTime: start)
        context.insert(show)
        try context.save()

        var didNotifyRecordDeleted = false
        var callbackSawDurableDelete = false
        let effects = CurrentShowPostCommitEffects(
            reconcileNotifications: { _ in
                XCTAssertTrue(didNotifyRecordDeleted)
                return true
            },
            syncWidget: { _, _ in
                XCTAssertTrue(didNotifyRecordDeleted)
                return true
            }
        )

        _ = try await ShowDeletionCoordinator.delete(
            show,
            from: [show],
            selections: [],
            notificationStates: [],
            in: context,
            onRecordDeleted: {
                didNotifyRecordDeleted = true
                let verificationContext = ModelContext(container)
                callbackSawDurableDelete =
                    ((try? verificationContext.fetch(FetchDescriptor<Show>())) ?? []).isEmpty
            },
            effects: effects
        )

        XCTAssertTrue(didNotifyRecordDeleted)
        XCTAssertTrue(callbackSawDurableDelete)
    }

    @MainActor
    func testDeletionKeepsContentDuplicateWithDistinctIDs() async throws {
        let container = try makeContainer(
            MemoryFragment.self,
            MemoryMediaItem.self,
            ShowAsset.self,
            DynamicCover.self
        )
        let context = container.mainContext
        let start = Date(timeIntervalSinceNow: 7 * 86_400)
        let first = try Show(name: "历史重复现场", date: start, startTime: start)
        let second = try Show(name: "历史重复现场", date: start, startTime: start)
        context.insert(first)
        context.insert(second)
        try context.save()

        let effects = CurrentShowPostCommitEffects(
            reconcileNotifications: { _ in true },
            syncWidget: { _, _ in true }
        )
        _ = try await ShowDeletionCoordinator.delete(
            first,
            from: [first, second],
            selections: [],
            notificationStates: [],
            in: context,
            effects: effects
        )

        let remaining = try context.fetch(FetchDescriptor<Show>())
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining.first?.persistentModelID, second.persistentModelID)
    }

    @MainActor
    func testDeletionKeepsLegacyRowThatSharesBusinessUUID() async throws {
        let container = try makeContainer(
            MemoryFragment.self,
            MemoryMediaItem.self,
            ShowAsset.self,
            DynamicCover.self
        )
        let context = container.mainContext
        let sharedID = UUID()
        let firstStart = Date(timeIntervalSinceNow: 7 * 86_400)
        let secondStart = Date(timeIntervalSinceNow: 8 * 86_400)
        let first = try Show(
            id: sharedID,
            name: "坏数据 A",
            date: firstStart,
            startTime: firstStart
        )
        let second = try Show(
            id: sharedID,
            name: "坏数据 B",
            date: secondStart,
            startTime: secondStart
        )
        let selection = CurrentShowSelection(selectedShowID: sharedID)
        context.insert(first)
        context.insert(second)
        context.insert(selection)
        try context.save()

        let effects = CurrentShowPostCommitEffects(
            reconcileNotifications: { _ in true },
            syncWidget: { _, _ in true }
        )
        _ = try await ShowDeletionCoordinator.delete(
            first,
            from: [first, second],
            selections: [selection],
            notificationStates: [],
            in: context,
            effects: effects
        )

        let remaining = try context.fetch(FetchDescriptor<Show>())
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining.first?.persistentModelID, second.persistentModelID)
        XCTAssertEqual(selection.selectedShowID, sharedID)
    }
}

private extension ShowDraft {
    func renaming(to name: String) -> ShowDraft {
        var draft = self
        draft.name = name
        return draft
    }
}
