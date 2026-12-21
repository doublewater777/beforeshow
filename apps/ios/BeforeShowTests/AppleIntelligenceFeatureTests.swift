import CoreSpotlight
import Foundation
import XCTest
@testable import BeforeShow

final class AppleIntelligenceFeatureTests: XCTestCase {
    // MARK: - Phase 1: Siri AppIntents & CoreSpotlight

    func testSpotlightIndexerRoundTripsShowIDAndBuildsMetadata() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let showDate = calendar.date(from: DateComponents(year: 2027, month: 5, day: 18, hour: 20, minute: 0))!
        let show = try Show(
            name: "草莓音乐节 · 杭州站",
            date: showDate,
            startTime: showDate,
            city: "杭州",
            venueName: "大运河杭钢公园",
            artists: [ArtistSlot(name: "草东没有派对"), ArtistSlot(name: "落日飞车")],
            createdAt: showDate
        )
        show.closingNote = "雨夜大合唱太难忘了"

        let item = ShowSpotlightIndexer.searchableItem(for: show, calendar: calendar)
        XCTAssertEqual(item.domainIdentifier, ShowSpotlightIndexer.domainIdentifier)
        XCTAssertEqual(ShowSpotlightIndexer.showID(from: item.uniqueIdentifier), show.id)
        XCTAssertEqual(item.attributeSet.title, "草莓音乐节 · 杭州站")
        XCTAssertTrue(item.attributeSet.contentDescription?.contains("杭州") == true)
        XCTAssertTrue(item.attributeSet.contentDescription?.contains("草东没有派对") == true)
        XCTAssertTrue(item.attributeSet.contentDescription?.contains("雨夜大合唱太难忘了") == true)
        XCTAssertTrue(item.attributeSet.keywords?.contains("落日飞车") == true)
        XCTAssertTrue(item.attributeSet.keywords?.contains("2027") == true)

        let activity = NSUserActivity(activityType: CSSearchableItemActionType)
        activity.userInfo = [CSSearchableItemActivityIdentifier: item.uniqueIdentifier]
        XCTAssertEqual(ShowSpotlightIndexer.showID(from: activity), show.id)
    }

    func testIntentReaderSelectsNextUpcomingShowAndFormatsCountdownDialog() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let now = calendar.date(from: DateComponents(year: 2027, month: 5, day: 10, hour: 12, minute: 0))!
        let pastDate = calendar.date(byAdding: .day, value: -5, to: now)!
        let nextDate = calendar.date(byAdding: .day, value: 4, to: now)!
        let laterDate = calendar.date(byAdding: .day, value: 20, to: now)!

        let pastShow = try Show(name: "过去场", date: pastDate, startTime: pastDate, createdAt: pastDate)
        pastShow.endedAt = pastDate
        let nextShow = try Show(name: "告五人上海站", date: nextDate, startTime: nextDate, city: "上海", createdAt: now)
        let laterShow = try Show(name: "更晚场", date: laterDate, startTime: laterDate, createdAt: now)

        let selected = ShowIntentStoreReader.selectNextUpcomingShow(
            from: [laterShow, pastShow, nextShow],
            referenceDate: now
        )
        XCTAssertEqual(selected?.id, nextShow.id)
        XCTAssertTrue(selected?.matches(query: "上海") == true)
        XCTAssertFalse(selected?.matches(query: "成都") == true)

        let dialog = ShowIntentStoreReader.countdownDialog(for: selected, referenceDate: now, calendar: calendar)
        XCTAssertEqual(dialog, BSLocalization.format("距离「%@」还有 %lld 天。", "告五人上海站", 4))
    }

    // MARK: - Phase 2: Local-First Poster & Text Extraction

    func testSemanticTextParserSanitizesSensitiveTicketLinesBeforeCallingEngine() async {
        let spy = SpyTextExtractionEngine(
            payload: OnDeviceExtractedShowPayload(
                showName: "落日飞车 2027 巡演",
                artists: ["落日飞车", "HYUKOH"],
                dateISO: "2027-06-15",
                startTimeHHmm: "20:00",
                city: "上海",
                venueName: "梅赛德斯-奔驰文化中心",
                isDateUnannounced: false
            )
        )
        let parser = ShowTextSemanticDraftParser(semanticEngine: spy)
        let ocrText = """
        落日飞车 2027 巡演
        2027-06-15 20:00
        订单号：9988776655
        身份证：330102199501011234
        取票码：ABCD1234
        上海 梅赛德斯-奔驰文化中心
        """

        let draft = await parser.draftFromOCR(recognizedText: ocrText)
        let receivedText = await spy.lastInputText

        XCTAssertNotNil(draft)
        XCTAssertFalse(receivedText?.contains("9988776655") == true)
        XCTAssertFalse(receivedText?.contains("330102199501011234") == true)
        XCTAssertFalse(receivedText?.contains("ABCD1234") == true)
        XCTAssertEqual(draft?.name, "落日飞车 2027 巡演")
        XCTAssertEqual(draft?.city, "上海")
        XCTAssertEqual(draft?.venueName, "梅赛德斯-奔驰文化中心")
        XCTAssertEqual(draft?.artists.map(\.name), ["落日飞车", "HYUKOH"])
        XCTAssertTrue(draft?.recognizedFields.contains(.date) == true)
    }

    func testSemanticMergePrefersExplicitRegexDateAndHandlesUnannouncedTBA() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let ref = calendar.date(from: DateComponents(year: 2027, month: 3, day: 1))!
        let regexDate = calendar.date(from: DateComponents(year: 2027, month: 5, day: 20))!

        var regexDraft = ShowDraft(name: "旧标题", date: regexDate, source: .screenshotOCR)
        regexDraft.recognizedFields = [.name, .date]

        let semantic = OnDeviceExtractedShowPayload(
            showName: "干净演出标题",
            artists: ["万能青年旅店"],
            dateISO: "2027-09-09",
            startTimeHHmm: "19:30",
            city: "杭州",
            venueName: "MAO Livehouse",
            isDateUnannounced: false
        )

        let merged = ShowTextSemanticDraftParser.merge(
            regexDraft: regexDraft,
            semanticPayload: semantic,
            source: .screenshotOCR,
            referenceDate: ref,
            calendar: calendar
        )
        XCTAssertEqual(merged?.date, regexDate)
        XCTAssertEqual(merged?.name, "干净演出标题")
        XCTAssertEqual(merged?.city, "杭州")
        XCTAssertEqual(merged?.venueName, "MAO Livehouse")
        XCTAssertEqual(merged?.artists.map(\.name), ["万能青年旅店"])

        let tbaMerged = ShowTextSemanticDraftParser.merge(
            regexDraft: nil,
            semanticPayload: OnDeviceExtractedShowPayload(
                showName: "时间待定巡演",
                artists: ["草东没有派对"],
                dateISO: nil,
                startTimeHHmm: nil,
                city: "北京",
                venueName: nil,
                isDateUnannounced: true
            ),
            source: .link,
            referenceDate: ref,
            calendar: calendar
        )
        let expectedTBA = calendar.date(byAdding: .month, value: 1, to: calendar.startOfDay(for: ref))
        XCTAssertEqual(tbaMerged?.date, expectedTBA)
        XCTAssertFalse(tbaMerged?.recognizedFields.contains(.date) == true)
    }

    func testLinkDraftParserHandlesAnnouncementTextWhileRejectingBareTitle() async throws {
        let spyEngine = SpyTextExtractionEngine(
            payload: OnDeviceExtractedShowPayload(
                showName: "海龟先生杭州专场",
                artists: ["海龟先生"],
                dateISO: "2027-08-12",
                startTimeHHmm: "20:00",
                city: "杭州",
                venueName: "酒球会",
                isDateUnannounced: false
            )
        )
        let parser = ShowLinkDraftParser(
            service: FailingLinkService(),
            semanticTextParser: ShowTextSemanticDraftParser(semanticEngine: spyEngine)
        )

        let announcement = "【演出通知】海龟先生杭州专场 2027年8月12日 20:00 杭州 酒球会 不见不散"
        let parsed = try await parser.draft(from: announcement)
        XCTAssertEqual(parsed.name, "海龟先生杭州专场")
        XCTAssertEqual(parsed.venueName, "酒球会")

        let noAIService = ShowLinkDraftParser(
            service: FailingLinkService(),
            semanticTextParser: ShowTextSemanticDraftParser(semanticEngine: SpyTextExtractionEngine(payload: nil))
        )
        do {
            _ = try await noAIService.draft(from: "草东没有派对 上海演唱会")
            XCTFail("Bare title without date/venue should throw unsupportedSource")
        } catch let error as ShowLinkParsingError {
            XCTAssertEqual(error, .unsupportedSource)
        }
    }

    // MARK: - Phase 3: Festival Clash Timetable Advisor

    func testClashAnalyzerDetectsOverlapsAndProtectsLockedMustSee() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let a = TimetableAdvisorPerformanceSnapshot(
            id: UUID(), artistName: "草东没有派对", stageName: "草莓舞台",
            startsAt: base, endsAt: base.addingTimeInterval(45 * 60), isInterested: true
        )
        let b = TimetableAdvisorPerformanceSnapshot(
            id: UUID(), artistName: "落日飞车", stageName: "爱舞台",
            startsAt: base.addingTimeInterval(15 * 60), endsAt: base.addingTimeInterval(65 * 60), isInterested: false
        )
        let c = TimetableAdvisorPerformanceSnapshot(
            id: UUID(), artistName: "新裤子", stageName: "草莓舞台",
            startsAt: base.addingTimeInterval(120 * 60), endsAt: base.addingTimeInterval(165 * 60), isInterested: false
        )

        let groups = TimetableClashAnalyzer.clashGroups(from: [a, b, c])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].performances.map(\.id), [a.id, b.id])

        // 即使端侧试图改选 b 或吐出非法 ID，也必须保护用户唯一锁定的 must-see (a)
        let signals = TimetableUserTasteSignals(
            seenCountByNormalizedArtist: [:],
            highestRatingByNormalizedArtist: [:],
            preferredArtistNames: []
        )
        let merged = TimetableClashAnalyzer.mergeDecisions(
            groups: groups,
            decisions: [TimetableAdvisorDecision(chosenSlotID: b.id.uuidString, reason: "想改选 B", splitTip: nil)],
            signals: signals
        )
        XCTAssertEqual(merged.first?.chosenPerformanceID, a.id)
        XCTAssertFalse(merged.first?.usedAppleIntelligence ?? true)
        XCTAssertNotNil(merged.first?.splitTip)
    }

    // MARK: - Phase 4: Grounded Artist Recommendations

    func testFestivalLineupGemsRejectsHallucinatedArtistsOutsideLineup() async {
        let engine = StubArtistDiscoveryEngine(
            festivalSuggestions: [
                OnDeviceArtistSuggestion(artistName: "虚构乐队XYZ", reason: "幻觉"),
                OnDeviceArtistSuggestion(artistName: "橘子海", reason: "很适合你的浪漫现场口味")
            ],
            crossShowSuggestions: nil
        )
        let grounding = StubArtistCatalogGrounding(samples: [
            "橘子海": GroundedArtistSample(
                canonicalName: "橘子海",
                appleMusicArtistID: "123",
                avatarURL: URL(string: "https://example.com/jzh.jpg"),
                sampleTrackTitle: "夏日漱石",
                samplePreviewURL: URL(string: "https://example.com/jzh.m4a")
            )
        ])
        let service = ArtistRecommendationService(discoveryEngine: engine, grounding: grounding)

        let picks = await service.festivalLineupGems(
            festivalName: "草莓音乐节",
            lineupNames: ["草东没有派对", "橘子海", "康姆士", "法兹乐队", "回春丹"],
            familiarNames: ["草东没有派对"],
            tasteArtists: ["草东没有派对", "落日飞车"],
            limit: 2
        )

        XCTAssertEqual(picks.count, 2)
        XCTAssertEqual(picks[0].artistName, "橘子海")
        XCTAssertTrue(picks[0].usedAppleIntelligence)
        XCTAssertEqual(picks[0].sampleTrackTitle, "夏日漱石")
        // 第二个应由真实阵容里的陌生乐队兜底，绝不出现幻觉乐队
        XCTAssertFalse(picks.contains { $0.artistName == "虚构乐队XYZ" })
        XCTAssertEqual(picks[1].artistName, "康姆士")
        XCTAssertFalse(picks[1].usedAppleIntelligence)
    }

    func testCrossShowRecommendationsDropsUnverifiedOrUnplayableArtistsAndCaches() async {
        let engine = StubArtistDiscoveryEngine(
            festivalSuggestions: nil,
            crossShowSuggestions: [
                OnDeviceArtistSuggestion(artistName: "不存在的幻觉乐队", reason: "编造"),
                OnDeviceArtistSuggestion(artistName: "无试听乐队", reason: "没音频"),
                OnDeviceArtistSuggestion(artistName: "落日飞车", reason: "已看过应过滤"),
                OnDeviceArtistSuggestion(artistName: "deca joins", reason: "慵懒现场张力很贴近你的星图")
            ]
        )
        let grounding = StubArtistCatalogGrounding(samples: [
            "无试听乐队": GroundedArtistSample(
                canonicalName: "无试听乐队",
                appleMusicArtistID: "99",
                avatarURL: nil,
                sampleTrackTitle: nil,
                samplePreviewURL: nil
            ),
            "deca joins": GroundedArtistSample(
                canonicalName: "deca joins",
                appleMusicArtistID: "456",
                avatarURL: URL(string: "https://example.com/dj.jpg"),
                sampleTrackTitle: "海浪",
                samplePreviewURL: URL(string: "https://example.com/dj.m4a")
            )
        ])
        let suiteName = "AppleIntelligenceFeatureTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let service = ArtistRecommendationService(discoveryEngine: engine, grounding: grounding)
        let first = await service.crossShowRecommendations(
            tasteArtists: ["落日飞车", "草东没有派对"],
            excludedArtists: ["落日飞车", "草东没有派对"],
            limit: 4,
            defaults: defaults
        )

        XCTAssertEqual(first.map(\.artistName), ["deca joins"])
        XCTAssertEqual(first.first?.sampleTrackTitle, "海浪")

        // 命中缓存时不再重新调用引擎
        let cached = await service.crossShowRecommendations(
            tasteArtists: ["落日飞车", "草东没有派对"],
            excludedArtists: ["落日飞车", "草东没有派对"],
            limit: 4,
            defaults: defaults
        )
        XCTAssertEqual(cached, first)
        let callCount = await engine.crossShowCallCount
        XCTAssertEqual(callCount, 1)
    }

    // MARK: - Review Bug-Fix Regressions

    func testPostponedShowUsesPostponedDateInAppEntityAndCountdown() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let now = calendar.date(from: DateComponents(year: 2027, month: 5, day: 10, hour: 12, minute: 0))!
        let originalDate = calendar.date(byAdding: .day, value: -2, to: now)!
        let postponedDate = calendar.date(byAdding: .day, value: 9, to: now)!

        let show = try Show(name: "延期巡演", date: originalDate, startTime: originalDate, createdAt: originalDate)
        show.postponedDate = postponedDate

        let entity = ShowIntentStoreReader.selectNextUpcomingShow(from: [show], referenceDate: now)
        XCTAssertEqual(entity?.date, postponedDate)
        let dialog = ShowIntentStoreReader.countdownDialog(for: entity, referenceDate: now, calendar: calendar)
        XCTAssertEqual(dialog, BSLocalization.format("距离「%@」还有 %lld 天。", "延期巡演", 9))
    }

    func testClashUpdatesOnlyClearActualOverlapsAndOverrideRecomputesSplitTip() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let a = TimetableAdvisorPerformanceSnapshot(
            id: UUID(), artistName: "乐队A", stageName: "主舞台",
            startsAt: base, endsAt: base.addingTimeInterval(60 * 60), isInterested: false
        )
        let b = TimetableAdvisorPerformanceSnapshot(
            id: UUID(), artistName: "乐队B", stageName: "二舞台",
            startsAt: base.addingTimeInterval(30 * 60), endsAt: base.addingTimeInterval(90 * 60), isInterested: false
        )
        let c = TimetableAdvisorPerformanceSnapshot(
            id: UUID(), artistName: "乐队C", stageName: "主舞台",
            startsAt: base.addingTimeInterval(60 * 60), endsAt: base.addingTimeInterval(120 * 60), isInterested: true
        )

        let group = TimetableClashGroup(id: "chain", performances: [a, b, c])
        var rec = TimetableClashRecommendation(
            group: group,
            chosenPerformanceID: a.id,
            reason: "原始建议",
            splitTip: TimetableClashAnalyzer.splitTip(for: group, chosen: a),
            usedAppleIntelligence: false
        )

        let updates = TimetableClashAnalyzer.interestedUpdates(for: [rec])
        XCTAssertEqual(updates[a.id], true)
        XCTAssertEqual(updates[b.id], false)
        // C 与 A 无时间重叠，绝不能被误清
        XCTAssertNil(updates[c.id])

        // 手动改选 B 后，标记为已覆盖，且 splitTip 不再错误推荐 B 自己
        rec.chosenPerformanceID = b.id
        XCTAssertTrue(rec.isOverriddenByUser)
        XCTAssertFalse(rec.effectiveSplitTip?.contains("乐队B") == true)
    }

    func testUnfamiliarLineupCandidatesExcludesBilingualAliasesOfFamiliarArtists() {
        let candidates = ArtistRecommendationService.unfamiliarLineupCandidates(
            lineupNames: [
                "落日飞车 Sunset Rollercoaster",
                "万能青年旅店 Omnipotent Youth Society",
                "橘子海"
            ],
            familiarNames: ["落日飞车", "Omnipotent Youth Society"]
        )
        XCTAssertEqual(candidates, ["橘子海"])
    }
}

// MARK: - Test Doubles

private actor SpyTextExtractionEngine: OnDeviceShowTextExtracting {
    let payload: OnDeviceExtractedShowPayload?
    private(set) var lastInputText: String?

    init(payload: OnDeviceExtractedShowPayload?) {
        self.payload = payload
    }

    func extractShow(from sanitizedText: String, referenceDate: Date) async -> OnDeviceExtractedShowPayload? {
        lastInputText = sanitizedText
        return payload
    }
}

private struct FailingLinkService: ShowLinkParsingService {
    func parse(link: String) async throws -> ShowDraft {
        throw ShowLinkParsingError.networkFailure
    }
}

private actor StubArtistDiscoveryEngine: OnDeviceArtistDiscovering {
    let festivalSuggestions: [OnDeviceArtistSuggestion]?
    let crossShowSuggestions: [OnDeviceArtistSuggestion]?
    private(set) var crossShowCallCount = 0

    init(
        festivalSuggestions: [OnDeviceArtistSuggestion]?,
        crossShowSuggestions: [OnDeviceArtistSuggestion]?
    ) {
        self.festivalSuggestions = festivalSuggestions
        self.crossShowSuggestions = crossShowSuggestions
    }

    func pickFestivalGems(
        festivalName: String,
        tasteArtists: [String],
        unfamiliarLineupCandidates: [String],
        limit: Int,
        languageCode: String
    ) async -> [OnDeviceArtistSuggestion]? {
        festivalSuggestions
    }

    func suggestCrossShowArtists(
        tasteArtists: [String],
        excludedArtists: [String],
        limit: Int,
        languageCode: String
    ) async -> [OnDeviceArtistSuggestion]? {
        crossShowCallCount += 1
        return crossShowSuggestions
    }
}

private struct StubArtistCatalogGrounding: ArtistRecommendationCatalogGrounding {
    let samples: [String: GroundedArtistSample]

    func verifyAndLoadSample(artistName: String) async -> GroundedArtistSample? {
        samples[artistName]
    }
}
