import SwiftData
import XCTest
@testable import BeforeShow

final class LocalNotificationSchedulingTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        now = makeDate(year: 2026, month: 6, day: 15, hour: 10)
    }

    func testNotificationPermissionPolicyGuardsHomeReturnHintAndExplicitIntent() {
        let policy = NotificationPermissionPolicy()

        for kind in [CurrentShowTimeKind.before, .today, .dayEnded] {
            XCTAssertTrue(policy.shouldRequestOnCurrentShow(
                authorizationState: .notDetermined,
                hasRequestedPermissionAfterFirstShow: false,
                currentShowKind: kind,
                isCurrentShowVisible: true
            ))
        }

        for kind in [CurrentShowTimeKind.postShow, .ended, .canceled, .postponed] {
            XCTAssertFalse(policy.shouldRequestOnCurrentShow(
                authorizationState: .notDetermined,
                hasRequestedPermissionAfterFirstShow: false,
                currentShowKind: kind,
                isCurrentShowVisible: true
            ))
        }

        XCTAssertFalse(policy.shouldRequestOnCurrentShow(
            authorizationState: .notDetermined,
            hasRequestedPermissionAfterFirstShow: false,
            currentShowKind: .before,
            isCurrentShowVisible: false
        ))
        for state in [NotificationAuthorizationState.denied, .authorized, .provisional] {
            XCTAssertFalse(policy.shouldRequestOnCurrentShow(
                authorizationState: state,
                hasRequestedPermissionAfterFirstShow: false,
                currentShowKind: .before,
                isCurrentShowVisible: true
            ))
        }
        XCTAssertFalse(policy.shouldRequestOnCurrentShow(
            authorizationState: .notDetermined,
            hasRequestedPermissionAfterFirstShow: true,
            currentShowKind: .before,
            isCurrentShowVisible: true
        ))

        // Home inline hint: only pre-show, undetermined, and undismissed; never nags when denied.
        XCTAssertTrue(policy.shouldShowHomeHint(
            phase: .pre,
            authorizationState: .notDetermined,
            isDismissed: false
        ))
        for state in [NotificationAuthorizationState.denied, .authorized, .provisional] {
            XCTAssertFalse(policy.shouldShowHomeHint(
                phase: .pre,
                authorizationState: state,
                isDismissed: false
            ))
        }
        XCTAssertFalse(policy.shouldShowHomeHint(
            phase: .pre,
            authorizationState: .notDetermined,
            isDismissed: true
        ))
        for phase in [HomeShowPhase.live, .ended, .inactive] {
            XCTAssertFalse(policy.shouldShowHomeHint(
                phase: phase,
                authorizationState: .notDetermined,
                isDismissed: false
            ))
        }

        // Explicit reminder intent (e.g. marking a future timetable performance as interested).
        XCTAssertTrue(policy.shouldRequestOnExplicitReminderIntent(
            authorizationState: .notDetermined,
            hasFutureReminder: true
        ))
        XCTAssertFalse(policy.shouldRequestOnExplicitReminderIntent(
            authorizationState: .notDetermined,
            hasFutureReminder: false
        ))
        for state in [NotificationAuthorizationState.denied, .authorized, .provisional] {
            XCTAssertFalse(policy.shouldRequestOnExplicitReminderIntent(
                authorizationState: state,
                hasFutureReminder: true
            ))
        }
    }

    func testMissedMilestonesAreNotBackfilledWhenShowIsAddedLate() throws {
        let show = try Show(
            name: "夏夜演唱会",
            date: makeDate(year: 2026, month: 6, day: 20),
            startTime: makeDate(year: 2026, month: 6, day: 20, hour: 20),
            createdAt: now
        )

        let requests = NotificationPortfolioPlanner(calendar: calendar).plan(
            shows: [show], existingRecords: [], currentShowID: show.id, now: now
        ).scheduledRequests

        // now = June 15 10:00; show = June 20 20:00. T-14 and T-7 are past.
        XCTAssertEqual(
            requests.map(\.milestone),
            [.oneDayBefore, .showDay, .postShowRitual, .afterShow]
        )
        XCTAssertEqual(requests.map(\.fireDate), [
            makeDate(year: 2026, month: 6, day: 19, hour: 20),
            makeDate(year: 2026, month: 6, day: 20, hour: 17),
            makeDate(year: 2026, month: 6, day: 21, hour: 0, minute: 15),
            makeDate(year: 2026, month: 6, day: 21, hour: 11)
        ])
    }

    func testShowDayReminderUsesStartTimeMinusThreeHours() throws {
        let show = try Show(
            name: "有开场时间的现场",
            date: makeDate(year: 2026, month: 6, day: 20),
            startTime: makeDate(year: 2026, month: 6, day: 20, hour: 20)
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: makeDate(year: 2026, month: 6, day: 1)
        )

        XCTAssertEqual(
            requests.first(where: { $0.milestone == .showDay })?.fireDate,
            makeDate(year: 2026, month: 6, day: 20, hour: 17)
        )
    }

    func testPostponedShowDayReminderUsesNewDateWithOriginalStartClock() throws {
        let show = try Show(
            name: "延期保留开场时间的现场",
            date: makeDate(year: 2026, month: 6, day: 10),
            startTime: makeDate(year: 2026, month: 6, day: 10, hour: 19),
            createdAt: makeDate(year: 2026, month: 6, day: 1)
        )
        show.markPostponed(newDate: makeDate(year: 2026, month: 6, day: 25, hour: 0))

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: makeDate(year: 2026, month: 6, day: 1)
        )

        XCTAssertEqual(
            requests.map(\.milestone),
            [.sevenDaysBefore, .oneDayBefore, .showDay, .postShowRitual, .afterShow]
        )
        XCTAssertEqual(requests.map(\.fireDate), [
            makeDate(year: 2026, month: 6, day: 18, hour: 20),
            makeDate(year: 2026, month: 6, day: 24, hour: 20),
            makeDate(year: 2026, month: 6, day: 25, hour: 16),
            makeDate(year: 2026, month: 6, day: 25, hour: 23, minute: 15),
            makeDate(year: 2026, month: 6, day: 26, hour: 11)
        ])
    }

    func testCanceledAndUndatedPostponedShowsDoNotScheduleNotifications() throws {
        let canceled = try Show(
            name: "取消现场",
            date: makeDate(year: 2026, month: 6, day: 25),
            startTime: Date()
        )
        canceled.markCanceled()

        let postponedWithoutNewDate = try Show(
            name: "未定延期现场",
            date: makeDate(year: 2026, month: 6, day: 25),
            startTime: Date()
        )
        postponedWithoutNewDate.markPostponed(newDate: nil)

        let scheduler = LocalNotificationScheduler(calendar: calendar)

        XCTAssertEqual(scheduler.futureRequests(for: canceled, now: now), [])
        XCTAssertEqual(scheduler.futureRequests(for: postponedWithoutNewDate, now: now), [])
    }

    @MainActor
    func testNotificationSchedulingStateCanBeStoredLocally() throws {
        let showID = UUID()
        let state = NotificationSchedulingState()
        state.recordPermissionRequest()
        XCTAssertTrue(state.hasRequestedPermissionAfterFirstShow)
        let record = ShowNotificationScheduleRecord(
            showID: showID,
            milestone: .showDay,
            fireDate: makeDate(year: 2026, month: 6, day: 20, hour: 12)
        )

        let container = try ModelContainer(
            for: NotificationSchedulingState.self, ShowNotificationScheduleRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        container.mainContext.insert(state)
        container.mainContext.insert(record)
        try container.mainContext.save()

        let states = try container.mainContext.fetch(FetchDescriptor<NotificationSchedulingState>())
        let records = try container.mainContext.fetch(FetchDescriptor<ShowNotificationScheduleRecord>())

        XCTAssertEqual(states.first?.hasRequestedPermissionAfterFirstShow, true)
        XCTAssertEqual(records.first?.milestone, .showDay)
    }

    func testNotificationCarriesShowIDAndDestinationInUserInfo() throws {
        let show = try Show(
            name: "深链现场",
            date: makeDate(year: 2026, month: 7, day: 20),
            startTime: makeDate(year: 2026, month: 7, day: 20, hour: 20)
        )

        // 准备期最多一个推荐节点；时间节点打开此刻用得上的功能。
        show.createdAt = makeDate(year: 2026, month: 7, day: 1)
        let refreshed = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: makeDate(year: 2026, month: 7, day: 1)
        )
        let destinations: [ShowNotificationMilestone: (NotificationDeepLink.Destination, RecommendedFeature?)] = [
            .sevenDaysBefore: (.companion, .companion),
            .oneDayBefore: (.listen, nil),
            .showDay: (.route, nil),
            .postShowRitual: (.dispersal, nil),
            .afterShow: (.dispersal, nil)
        ]
        for (milestone, expected) in destinations {
            let request = try XCTUnwrap(refreshed.first { $0.milestone == milestone })
            XCTAssertEqual(request.userInfo["showID"] as? String, show.id.uuidString)
            XCTAssertEqual(request.userInfo["destination"] as? String, expected.0.rawValue)
            XCTAssertEqual(
                NotificationDeepLink(userInfo: request.userInfo),
                NotificationDeepLink(showID: show.id, destination: expected.0, feature: expected.1),
                milestone.rawValue
            )
        }
    }

    func testNotificationRequestKeepsAbsoluteFireDateAcrossDeviceTimeZones() throws {
        let fireDate = makeDate(year: 2027, month: 9, day: 16, hour: 23)
        let request = ScheduledShowNotification(
            showID: UUID(),
            milestone: .showDay,
            fireDate: fireDate,
            title: "提醒",
            body: "现场快开场了"
        ).makeNotificationRequest()

        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertEqual(trigger.dateComponents.timeZone, TimeZone(secondsFromGMT: 0))
        XCTAssertEqual(trigger.nextTriggerDate(), fireDate)
    }

    func testOnlyExplicitMemoryDestinationsRequireFeaturePresentation() {
        XCTAssertFalse(NotificationDeepLink.Destination.home.requiresFeaturePresentation)
        XCTAssertFalse(NotificationDeepLink.Destination.listen.requiresFeaturePresentation)
        XCTAssertTrue(NotificationDeepLink.Destination.memoryCreate.requiresFeaturePresentation)
        XCTAssertTrue(NotificationDeepLink.Destination.memoryFragments.requiresFeaturePresentation)
    }

    func testDeepLinkParseRejectsInvalidUserInfo() {
        XCTAssertNil(NotificationDeepLink(userInfo: [:]))
        XCTAssertNil(NotificationDeepLink(userInfo: ["showID": "not-a-uuid", "destination": "home"]))
        XCTAssertNil(NotificationDeepLink(userInfo: ["showID": UUID().uuidString, "destination": "unknown"]))
        XCTAssertNil(NotificationDeepLink(userInfo: ["destination": "home"]))
    }

    // MARK: - 节奏与兜底

    /// 当天临时添加、距开场不足 3 小时的现场，过去会一条通知都收不到。
    func testShowAddedInsideThreeHourWindowStillGetsOneReminder() throws {
        let start = makeDate(year: 2026, month: 6, day: 15, hour: 12)
        let show = try Show(
            name: "临时补票的现场",
            date: makeDate(year: 2026, month: 6, day: 15),
            startTime: start
        )

        // now = 10:00, 开场 12:00：T-3h(09:00) 已过。
        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: now
        )

        let showDay = try XCTUnwrap(requests.first { $0.milestone == .showDay })
        XCTAssertEqual(showDay.fireDate, makeDate(year: 2026, month: 6, day: 15, hour: 10, minute: 10))
        XCTAssertLessThan(showDay.fireDate, start)
        XCTAssertTrue(showDay.body.contains(BSLocalization.text("。别错过开场。")))
    }

    /// 已经开场之后添加就不再补开场提醒，只留散场后的几条。
    func testShowAddedAfterStartDoesNotBackfillShowDayReminder() throws {
        let show = try Show(
            name: "已经开场的现场",
            date: makeDate(year: 2026, month: 6, day: 15),
            startTime: makeDate(year: 2026, month: 6, day: 15, hour: 9)
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: now
        )

        XCTAssertFalse(requests.contains { $0.milestone == .showDay })
        XCTAssertEqual(requests.map(\.milestone), [.postShowRitual, .afterShow])
    }

    /// 散场次日那条推散场仪式；没确认散场时点进去先确认散场时间。
    func testAfterShowNotificationRoutesToDispersal() throws {
        let show = try Show(
            name: "散场后的现场",
            date: makeDate(year: 2026, month: 6, day: 20),
            startTime: makeDate(year: 2026, month: 6, day: 20, hour: 20)
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: now
        )

        let afterShow = try XCTUnwrap(requests.first { $0.milestone == .afterShow })
        XCTAssertEqual(afterShow.fireDate, makeDate(year: 2026, month: 6, day: 21, hour: 11))
        XCTAssertEqual(
            NotificationDeepLink(userInfo: afterShow.userInfo),
            NotificationDeepLink(showID: show.id, destination: .dispersal)
        )
        XCTAssertEqual(
            afterShow.body,
            BSLocalization.text("这场几点散场？记下时间，也可以留一句感受。")
        )
    }

    func testOpeningTimeDoesNotScheduleASeparateNotification() throws {
        let show = try Show(
            name: "夜航",
            date: makeDate(year: 2026, month: 6, day: 20),
            startTime: makeDate(year: 2026, month: 6, day: 20, hour: 20)
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: now
        )

        XCTAssertFalse(requests.contains { $0.milestone == .openingMemory })
    }

    /// 开场前 3 小时与当前现场想看艺人的提醒带声音；刚散场不亮屏。
    func testOpeningAndInterestedRemindersAreTimeSensitive() {
        for milestone in ShowNotificationMilestone.allCases {
            let request = ScheduledShowNotification(
                showID: UUID(),
                milestone: milestone,
                fireDate: now,
                title: "标题",
                body: "正文"
            ).makeNotificationRequest()

            if milestone == .showDay || milestone == .interestedPerformance {
                XCTAssertEqual(request.content.interruptionLevel, .timeSensitive)
                XCTAssertNotNil(request.content.sound)
            } else if milestone == .postShowRitual {
                XCTAssertEqual(request.content.interruptionLevel, .passive)
                XCTAssertNil(request.content.sound)
            } else {
                XCTAssertEqual(request.content.interruptionLevel, .active)
                XCTAssertNil(request.content.sound)
            }
        }
    }

    /// 同一现场的通知归到一组，等待期里不散落成一串独立横幅。
    func testNotificationsOfSameShowShareThreadIdentifier() throws {
        let show = try Show(
            name: "归组现场",
            date: makeDate(year: 2026, month: 8, day: 1),
            startTime: makeDate(year: 2026, month: 8, day: 1, hour: 19)
        )

        let requests = LocalNotificationScheduler(calendar: calendar)
            .futureRequests(for: show, now: now)
            .map { $0.makeNotificationRequest() }

        XCTAssertGreaterThan(requests.count, 1)
        XCTAssertEqual(Set(requests.map(\.content.threadIdentifier)), [show.id.uuidString])
    }

    func testNotificationBodyDoesNotRepeatItsTitle() throws {
        let show = try Show(
            name: "夜航",
            date: makeDate(year: 2026, month: 8, day: 1),
            startTime: makeDate(year: 2026, month: 8, day: 1, hour: 19),
            venueName: "MAO Livehouse"
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: now
        )

        for request in requests {
            XCTAssertFalse(
                request.body.localizedCaseInsensitiveContains(request.title),
                "\(request.milestone.rawValue): \(request.title) / \(request.body)"
            )
        }
    }

    /// 文案要用上场馆这类具体事实，而不是只插一个现场名。
    func testCopyMentionsVenueWhenAvailable() throws {
        let show = try Show(
            name: "有场馆的音乐节",
            date: makeDate(year: 2026, month: 8, day: 1),
            startTime: makeDate(year: 2026, month: 8, day: 1, hour: 19),
            city: "上海",
            venueName: "梅赛德斯奔驰文化中心"
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: now
        )

        let showDay = try XCTUnwrap(requests.first { $0.milestone == .showDay })
        XCTAssertTrue(showDay.body.contains("梅赛德斯奔驰文化中心"))

        let morning = try XCTUnwrap(requests.first { $0.milestone == .showDayMorning })
        XCTAssertTrue(morning.body.contains("19:00"))
    }

    /// 缺场馆 / 城市时退回通用句，不能留下空占位。
    func testCopyFallsBackWhenVenueAndCityAreMissing() throws {
        let show = try Show(
            name: "只有名字的现场",
            date: makeDate(year: 2026, month: 8, day: 1),
            startTime: makeDate(year: 2026, month: 8, day: 1, hour: 19)
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: now
        )

        for request in requests {
            XCTAssertFalse(request.body.isEmpty)
            XCTAssertFalse(request.body.contains("(null)"))
            XCTAssertFalse(request.body.contains("%@"))
            XCTAssertFalse(request.body.contains("  "))
        }
    }

    /// 准备期最多一条；添加得早时固定在 T-7，不再继续发 T-3。
    func testPreparationRecommendationFiresOnlyOnceAtSevenDaysWhenAddedEarly() throws {
        let show = try Show(
            name: "夜航",
            date: makeDate(year: 2026, month: 8, day: 1),
            startTime: makeDate(year: 2026, month: 8, day: 1, hour: 19),
            createdAt: makeDate(year: 2026, month: 7, day: 1)
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: makeDate(year: 2026, month: 7, day: 1)
        )
        let preparation = requests.filter {
            $0.milestone == .sevenDaysBefore || $0.milestone == .threeDaysBefore
        }

        XCTAssertEqual(preparation.count, 1)
        let seven = try XCTUnwrap(preparation.first)
        XCTAssertEqual(seven.milestone, .sevenDaysBefore)
        XCTAssertEqual(seven.title, "夜航")
        XCTAssertTrue(
            seven.body.hasPrefix(BSLocalization.format("还有 %lld 天。", Int64(7)))
        )
        XCTAssertEqual(seven.feature, .companion)
    }

    func testMultiDayOneDayBeforeInvitesListeningWithoutRepeatingStartTime() throws {
        let show = try Show(
            name: "两日音乐节",
            date: makeDate(year: 2026, month: 8, day: 1, hour: 0),
            startTime: makeDate(year: 2026, month: 8, day: 1, hour: 12),
            endDate: makeDate(year: 2026, month: 8, day: 2, hour: 0),
            endTime: makeDate(year: 2026, month: 8, day: 2, hour: 22)
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: makeDate(year: 2026, month: 7, day: 1, hour: 12)
        )

        let oneDayBefore = try XCTUnwrap(requests.first { $0.milestone == .oneDayBefore })
        let expected = Bundle.main.preferredLocalizations.first == "en"
            ? "It starts tomorrow. Listen to some music for the show."
            : BSLocalization.text("明天开始。") + BSLocalization.text("先听听这场的歌吧。")
        XCTAssertEqual(oneDayBefore.body, expected)
    }

    func testListeningReminderUsesFullShowNameAsTitleWithoutRepeatingItInBody() throws {
        let longName = "2026 超级超级超级长名字音乐节特别企划最终特别加长版上海站第一日"
        let show = try Show(
            name: longName,
            date: makeDate(year: 2026, month: 8, day: 1),
            startTime: makeDate(year: 2026, month: 8, day: 1, hour: 19)
        )

        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(
            for: show,
            now: makeDate(year: 2026, month: 7, day: 1)
        )

        let oneDayBefore = try XCTUnwrap(requests.first { $0.milestone == .oneDayBefore })
        XCTAssertEqual(oneDayBefore.title, longName)
        XCTAssertFalse(oneDayBefore.body.contains(longName))
        XCTAssertFalse(oneDayBefore.body.contains("…"))
    }

    func testNotificationSchedulingIsTimezoneAware() throws {
        // Show is at June 25, 2026 at 20:00 UTC.
        let showDateUTC = DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: 2026, month: 6, day: 25, hour: 20
        ).date!
        
        let show = try Show(name: "跨时区通知现场", date: showDateUTC, startTime: Date())
        
        // Scenario A: UTC Calendar
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let utcScheduler = LocalNotificationScheduler(calendar: utcCalendar)
        let utcRequests = utcScheduler.futureRequests(for: show, now: now)
        
        if let utcT1 = utcRequests.first(where: { $0.milestone == .oneDayBefore }) {
            // T-1 should be June 24 at 20:00 UTC
            let expectedUTCFireDate = DateComponents(
                calendar: utcCalendar,
                timeZone: utcCalendar.timeZone,
                year: 2026, month: 6, day: 24, hour: 20
            ).date!
            XCTAssertEqual(utcT1.fireDate, expectedUTCFireDate, "T-1 fire date should match UTC local hour")
        } else {
            XCTFail("Should find T-1 notification in UTC")
        }
        
        // Scenario B: Shanghai Calendar (GMT+8)
        // June 25 at 20:00 UTC is June 26 at 04:00 AM in Shanghai.
        // Therefore, T-1 should be June 25 at 20:00 Shanghai time (which is June 25 at 12:00 UTC).
        var shanghaiCalendar = Calendar(identifier: .gregorian)
        shanghaiCalendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let shanghaiScheduler = LocalNotificationScheduler(calendar: shanghaiCalendar)
        let shanghaiRequests = shanghaiScheduler.futureRequests(for: show, now: now)
        
        if let shanghaiT1 = shanghaiRequests.first(where: { $0.milestone == .oneDayBefore }) {
            let expectedShanghaiFireDate = DateComponents(
                calendar: shanghaiCalendar,
                timeZone: shanghaiCalendar.timeZone,
                year: 2026, month: 6, day: 25, hour: 20
            ).date!
            XCTAssertEqual(shanghaiT1.fireDate, expectedShanghaiFireDate, "T-1 fire date should match Shanghai local hour")
        } else {
            XCTFail("Should find T-1 notification in Shanghai")
        }
    }

    /// 当前现场确认散场后仍保留次日那条；其他现场只排开场前 3 小时。
    func testConfirmedEndedCurrentShowKeepsAfterShowWhileOtherShowsOnlyGetShowDay() throws {
        let ended = try Show(
            name: "已落幕的现场",
            date: makeDate(year: 2026, month: 6, day: 14),
            startTime: makeDate(year: 2026, month: 6, day: 14, hour: 20)
        )
        ended.markEnded(at: makeDate(year: 2026, month: 6, day: 14, hour: 22))
        let next = try Show(
            name: "下一场",
            date: makeDate(year: 2026, month: 6, day: 25),
            startTime: makeDate(year: 2026, month: 6, day: 25, hour: 19)
        )
        let staleRecord = ShowNotificationScheduleRecord(
            showID: ended.id,
            milestone: .afterShow,
            fireDate: makeDate(year: 2026, month: 6, day: 15, hour: 11)
        )

        let plan = NotificationPortfolioPlanner(calendar: calendar).plan(
            shows: [ended, next],
            existingRecords: [staleRecord],
            currentShowID: ended.id,
            now: now
        )

        let afterShow = try XCTUnwrap(
            plan.scheduledRequests.first {
                $0.showID == ended.id && $0.milestone == .afterShow
            }
        )
        XCTAssertEqual(afterShow.fireDate, makeDate(year: 2026, month: 6, day: 15, hour: 11))
        XCTAssertEqual(
            afterShow.body,
            BSLocalization.text("这场结束了，留下一点记忆。")
        )
        let nextMilestones = plan.scheduledRequests.filter { $0.showID == next.id }.map(\.milestone)
        XCTAssertEqual(nextMilestones, [.showDay])
    }

    /// 确认散场后，散场后的节点按真实散场时间排；早就结束的现场不再排。
    func testPostShowNodesFollowConfirmedEnd() throws {
        let scheduler = LocalNotificationScheduler(calendar: calendar)

        let longAgo = try Show(
            name: "早就结束的现场",
            date: makeDate(year: 2026, month: 6, day: 1),
            startTime: makeDate(year: 2026, month: 6, day: 1, hour: 20)
        )
        longAgo.markEnded(at: makeDate(year: 2026, month: 6, day: 1, hour: 22))
        XCTAssertEqual(scheduler.futureRequests(for: longAgo, now: now), [])

        // 跨午夜散场：按真实 endedAt 的次日 11:00,而不是开场日的次日。
        let pastMidnight = try Show(
            name: "跨午夜散场的现场",
            date: makeDate(year: 2026, month: 6, day: 14),
            startTime: makeDate(year: 2026, month: 6, day: 14, hour: 22)
        )
        pastMidnight.markEnded(at: makeDate(year: 2026, month: 6, day: 15, hour: 1, minute: 30))
        let requests = scheduler.futureRequests(for: pastMidnight, now: now)
        let afterShow = try XCTUnwrap(requests.first { $0.milestone == .afterShow })
        XCTAssertEqual(afterShow.fireDate, makeDate(year: 2026, month: 6, day: 16, hour: 11))
        let arrival = try XCTUnwrap(requests.first { $0.milestone == .footprintArrival })
        XCTAssertEqual(arrival.fireDate, makeDate(year: 2026, month: 6, day: 18, hour: 20))
        XCTAssertEqual(arrival.feature, .footprint)
        XCTAssertEqual(arrival.destination, .footprint)

        // 散场仪式做过了，就不再推散场后的仪式通知。
        try pastMidnight.setClosingRitual(rating: 4, note: nil, markCeremonyCompleted: true)
        let afterRitual = scheduler.futureRequests(for: pastMidnight, now: now).map(\.milestone)
        XCTAssertEqual(afterRitual, [.footprintArrival])
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 20, minute: Int = 0) -> Date {
        DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute
        ).date!
    }
}

final class NotificationCopyFixTests: XCTestCase {
    func testShowDayWeatherTipHasNoStrayGap() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 20))!
        let show = try Show(name: "夜场", date: start, startTime: start, createdAt: start.addingTimeInterval(-30 * 86_400))
        let state = CurrentShowTimeState(show: show, calendar: calendar, now: start.addingTimeInterval(-86_400))
        let copy = NotificationCopy(context: NotificationCopyContext(show: show, timeState: state, calendar: calendar))
        XCTAssertFalse(copy.showDay(remainingSeconds: nil, weatherTip: "带伞。").contains("。 "))
    }

    func testWantedSetReminderLandsOnTheHomeStage() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.startOfDay(for: Date().addingTimeInterval(3 * 86_400)).addingTimeInterval(12 * 3600)
        let show = try Show(name: "音乐节", date: start, startTime: start)
        let perf = try TimetablePerformance(artistName: "A", startsAt: start.addingTimeInterval(3600), endsAt: start.addingTimeInterval(7200))
        perf.isInterested = true
        let stage = try TimetableStage(name: "主舞台", performances: [perf])
        let dayEntry = try TimetableDay(date: calendar.startOfDay(for: start), stages: [stage])
        show.timetable = try Timetable(timeZoneIdentifier: "UTC", days: [dayEntry])
        let requests = LocalNotificationScheduler(calendar: calendar).futureRequests(for: show, now: Date(), scope: .all)
        let wanted = try XCTUnwrap(requests.first { $0.milestone == .interestedPerformance })
        XCTAssertEqual(wanted.destination, .home)
    }
}
