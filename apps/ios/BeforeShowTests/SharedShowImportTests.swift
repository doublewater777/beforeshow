import SwiftData
import XCTest
@testable import BeforeShow

/// 扫到别人分享的现场：没有就打开预填好的添加现场，已经有了只提示一次。
@MainActor
final class SharedShowImportTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_900_000_000)

    func testNewShowOpensAddShowPrefilled() throws {
        let context = try makeContext()
        let draft = try sharedDraft()

        guard case .prefill(let prefilled) = try SharedShowImportRouting.resolve(draft, isOnboardingActive: false, in: context) else {
            return XCTFail("Expected the add-show flow")
        }
        XCTAssertEqual(prefilled, draft)
        XCTAssertTrue(try context.fetch(FetchDescriptor<Show>()).isEmpty, "Nothing is added until the user saves")
        XCTAssertEqual(try prefilled.makeShow().creationOrigin, .user)
    }

    func testShowAlreadyHereMergesIntoExistingShow() throws {
        let context = try makeContext()
        let existing = try Show(
            name: "草东没有派对",
            date: start,
            startTime: start,
            timeZoneIdentifier: "Asia/Shanghai",
            city: "上海",
            venueName: "MAO",
            artists: [ArtistSlot(name: "草东没有派对", avatarURL: "https://example.com/avatar.jpg", appleMusicArtistID: "am-1")]
        )
        context.insert(existing)
        try context.save()

        var incoming = try sharedDraft()
        incoming.coverImageURL = "https://beforeshow.doublewaterapps.com/approvals/covers/sh-test.jpg"
        incoming.venueAddress = "重庆南路308号"
        incoming.approvalID = "sh-test"
        incoming.artists = [ArtistSlot(name: "草东没有派对"), ArtistSlot(name: "万能青年旅店")]

        guard case .merge(let existingShowID, let mergedDraft) = try SharedShowImportRouting.resolve(
            incoming,
            isOnboardingActive: false,
            in: context
        ) else {
            return XCTFail("Expected duplicate shared show to resolve as .merge")
        }

        XCTAssertEqual(existingShowID, existing.id)
        XCTAssertEqual(mergedDraft.coverImageURL, "https://beforeshow.doublewaterapps.com/approvals/covers/sh-test.jpg")
        XCTAssertEqual(mergedDraft.venueAddress, "重庆南路308号")
        XCTAssertEqual(mergedDraft.approvalID, "sh-test")
        XCTAssertEqual(mergedDraft.artists.map(\.name), ["草东没有派对", "万能青年旅店"])
        XCTAssertEqual(mergedDraft.artists.first?.appleMusicArtistID, "am-1")
    }

    func testScanWaitsForOnboarding() throws {
        XCTAssertEqual(try SharedShowImportRouting.resolve(try sharedDraft(), isOnboardingActive: true, in: makeContext()), .deferred)
    }

    func testShareWithoutALinkIsParsedLocally() async {
        let service = RecordingLinkParsingService()
        let draft = await SharedShowImportRouting.draft(
            from: "Phoebe Bridgers at Madison Square Garden on 2026-06-14 20:00",
            linkParser: ShowLinkDraftParser(service: service)
        )

        XCTAssertEqual(draft?.name, "Phoebe Bridgers")
        let requestedLinks = await service.requestedLinks
        XCTAssertTrue(requestedLinks.isEmpty)
    }

    func testShareSendsOnlyTheLinkForRemoteParsing() async {
        let service = RecordingLinkParsingService()
        let link = "https://dice.fm/event/abc"
        let draft = await SharedShowImportRouting.draft(
            from: "Phoebe Bridgers at Madison Square Garden on 2026-06-14 20:00 \(link)",
            linkParser: ShowLinkDraftParser(service: service)
        )

        XCTAssertEqual(draft?.name, "Phoebe Bridgers")
        let requestedLinks = await service.requestedLinks
        XCTAssertEqual(requestedLinks, [link])
    }

    func testInboxTakesShowLinksOnly() throws {
        let inbox = SharedShowInbox()
        let link = try sharedLink()
        let now = Date()

        XCTAssertFalse(inbox.receive(try XCTUnwrap(URL(string: "beforeshow://listen")), now: now))
        XCTAssertTrue(inbox.receive(try XCTUnwrap(URL(string: "https://beforeshow.doublewaterapps.com/s/broken")), now: now))
        XCTAssertNil(inbox.pending, "A broken link opens the app and nothing else")

        XCTAssertTrue(inbox.receive(link, now: now))
        XCTAssertEqual(inbox.pending?.draft.name, "草东没有派对")
    }

    func testOneOpenDeliveredTwiceIsHandledOnceButAScanLaterCountsAgain() throws {
        let inbox = SharedShowInbox()
        let link = try sharedLink()
        let now = Date()

        inbox.receive(link, now: now)
        inbox.pending = nil
        inbox.receive(link, now: now.addingTimeInterval(0.2))
        XCTAssertNil(inbox.pending, "The scene delegate and SwiftUI deliver the same open")

        inbox.receive(link, now: now.addingTimeInterval(60))
        XCTAssertNotNil(inbox.pending, "Scanning the same code again after cancelling opens it again")
    }

    // MARK: Helpers

    private func sharedLink() throws -> URL {
        let show = try Show(name: "草东没有派对", date: start, startTime: start, timeZoneIdentifier: "Asia/Shanghai", city: "上海", venueName: "MAO")
        return ShowShareLink.url(for: show)
    }

    private func sharedDraft() throws -> ShowDraft {
        try XCTUnwrap(ShowShareLink.draft(from: sharedLink()))
    }

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Show.self,
            CurrentShowSelection.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        addTeardownBlock { _ = container }
        return container.mainContext
    }
}

private actor RecordingLinkParsingService: ShowLinkParsingService {
    private(set) var requestedLinks: [String] = []

    func parse(link: String) async throws -> ShowDraft {
        requestedLinks.append(link)
        throw ShowLinkDraftParser.ParseError.unsupportedSource
    }
}
