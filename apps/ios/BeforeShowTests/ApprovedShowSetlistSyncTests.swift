import Foundation
import SwiftData
import XCTest
@testable import BeforeShow

@MainActor
final class ApprovedShowSetlistSyncTests: XCTestCase {
    private struct StubSession: URLSessionProtocol {
        let statusCode: Int
        let body: String

        func data(for request: URLRequest) async throws -> (Data, URLResponse) {
            var components = URLComponents()
            components.scheme = "https"
            components.host = ShowShareLink.host
            let response = HTTPURLResponse(
                url: request.url ?? components.url!,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: nil
            )!
            return (Data(body.utf8), response)
        }
    }

    func testSyncWritesPreviewSetlistAndCompletesFestivalArtistsIdempotently() async throws {
        let container = try ModelContainerFactory.make(isStoredInMemoryOnly: true)
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_809_151_200)

        let show = try Show(
            name: "2027 北京超级草莓音乐节",
            date: start,
            startTime: start,
            city: "北京",
            venueName: "北京世园公园飞行营地",
            artists: [ArtistSlot(name: "万能青年旅店", avatarURL: nil)]
        )
        context.insert(show)
        try context.save()

        let payload = """
        {
          "ok": true,
          "show": {
            "_id": "bj-2027-0501",
            "artists": [
              { "name": "万能青年旅店" },
              { "name": "草东没有派对" },
              { "name": "落日飞车" }
            ],
            "setlist": [
              { "order": 1, "title": "山雀", "artistName": "万能青年旅店", "isNewlyAdded": false },
              { "order": 2, "title": "大风吹", "artistName": "草东没有派对", "isNewlyAdded": true }
            ]
          }
        }
        """

        let service = ApprovedShowSetlistSyncService(
            session: StubSession(statusCode: 200, body: payload)
        )
        await service.syncIfNeeded(approvalID: "bj-2027-0501", showID: show.id, in: context)
        // Second call verifies idempotency (no duplicate song rows)
        await service.syncIfNeeded(approvalID: "bj-2027-0501", showID: show.id, in: context)

        XCTAssertEqual(show.artistNames, ["万能青年旅店", "草东没有派对", "落日飞车"])

        let memories = try ShowSetlistRecording.memories(showID: show.id, in: context)
            .sorted { ($0.order ?? 0) < ($1.order ?? 0) }
        XCTAssertEqual(memories.count, 2)
        XCTAssertEqual(memories[0].manualTitle, "山雀")
        XCTAssertEqual(memories[0].manualArtistName, "万能青年旅店")
        XCTAssertEqual(memories[0].wasPlayed, false)
        XCTAssertFalse(memories[0].isMostSurprising)

        XCTAssertEqual(memories[1].manualTitle, "大风吹")
        XCTAssertEqual(memories[1].manualArtistName, "草东没有派对")
        XCTAssertEqual(memories[1].wasPlayed, false)
        XCTAssertTrue(memories[1].isMostSurprising)
    }

    func testLateSetlistSyncAppendsNewSongsAndKeepsPersonalOrderAndPlayedStatus() async throws {
        let container = try ModelContainerFactory.make(isStoredInMemoryOnly: true)
        let context = container.mainContext
        let show = try Show(name: "任贤齐上海站", date: .now, startTime: .now,
                            artists: [ArtistSlot(name: "任贤齐", avatarURL: nil)])
        context.insert(show)
        let existing = [
            ShowSetlistMemory(showID: show.id, manualTitle: "对面的女孩看过来", manualArtistName: "任贤齐", wasPlayed: true, order: 1),
            ShowSetlistMemory(showID: show.id, manualTitle: "心太软", manualArtistName: "任贤齐", wasPlayed: false)
        ]
        existing.forEach(context.insert)
        try context.save()
        let service = ApprovedShowSetlistSyncService(session: StubSession(statusCode: 200, body: """
        {"ok":true,"show":{"setlist":[
          {"order":1,"title":"對面的女孩看過來","artistName":"任賢齊","isNewlyAdded":true},
          {"order":2,"title":"春天花会开","artistName":"任賢齊"}
        ]}}
        """))
        for _ in 0..<2 {
            await service.syncIfNeeded(approvalID: "review-setlist", showID: show.id, in: context)
        }

        let songs = ShowSetlistRecording.ordered(try ShowSetlistRecording.memories(showID: show.id, in: context))
        XCTAssertEqual(songs.map(\.manualTitle), ["对面的女孩看过来", "心太软", "春天花会开"])
        XCTAssertEqual(songs.map(\.wasPlayed), [true, false, false])
        XCTAssertTrue(try XCTUnwrap(songs.first).isMostSurprising)
    }

    func testOfflineFallbackSyncsFromInAppApprovedCatalogWhenCloudUnavailable() async throws {
        let staged = ApprovedCatalogShow(
            id: "cd-2026-0861",
            region: "西南",
            city: "成都",
            name: "王嘉尔「MAGICMAN 2」世界巡回演唱会 - 成都站",
            date: "2026-12-11",
            startTime: "19:30",
            hasExactStartTime: true,
            endDate: "2026-12-12",
            venueName: "五粮液文化体育中心综合体育馆",
            venueAddress: "金牛区北星大道一段4228号",
            approvalNo: "510100522026000861",
            approvalSourcePlatform: "成都市文化广电旅游局",
            approvalSourceURL: nil,
            approvalType: "amendment",
            amendmentSummary: "新增报批演唱曲目",
            artists: ["王嘉尔"],
            setlist: [
                .init(order: 1, title: "High Alone", artistName: "王嘉尔", isNewlyAdded: false),
                .init(order: 2, title: "Made Me a Man", artistName: "王嘉尔", isNewlyAdded: true)
            ],
            shareUrl: nil
        )
        ApprovedShowCatalogService.stage(staged)

        let draft = staged.draft()
        XCTAssertEqual(draft.approvalID, "cd-2026-0861")
        XCTAssertEqual(draft.coverImageURL, "https://beforeshow.doublewaterapps.com/approvals/covers/cd-2026-0861.jpg")
        XCTAssertEqual(draft.city, "成都")
        XCTAssertEqual(draft.venueName, "五粮液文化体育中心综合体育馆")
        XCTAssertEqual(draft.artists.map(\.name), ["王嘉尔"])
        XCTAssertTrue(draft.recognizedFields.contains(.date))
        XCTAssertTrue(draft.recognizedFields.contains(.startTime))

        let container = try ModelContainerFactory.make(isStoredInMemoryOnly: true)
        let context = container.mainContext
        let show = try draft.makeShow()
        context.insert(show)
        try context.save()

        let offlineService = ApprovedShowSetlistSyncService(
            session: StubSession(statusCode: 404, body: "{\"ok\":false}")
        )
        await offlineService.syncIfNeeded(approvalID: draft.approvalID, showID: show.id, in: context)

        let memories = try ShowSetlistRecording.memories(showID: show.id, in: context)
            .sorted { ($0.order ?? 0) < ($1.order ?? 0) }
        XCTAssertEqual(memories.count, 2)
        XCTAssertEqual(memories[0].manualTitle, "High Alone")
        XCTAssertFalse(memories[0].isMostSurprising)
        XCTAssertEqual(memories[1].manualTitle, "Made Me a Man")
        XCTAssertTrue(memories[1].isMostSurprising)

        let planned = PlayedSongs.resolvePlanned(memories, catalog: [])
        XCTAssertEqual(planned.map(\.title), ["High Alone", "Made Me a Man"])
        XCTAssertEqual(planned.map(\.isMostSurprising), [false, true])

        let catalogSong = CatalogSong(
            appleMusicSongID: "am-song-1",
            title: "High Alone",
            artistName: "Jackson Wang",
            previewURL: "https://example.com/preview.m4a"
        )
        let listeningDisc = try XCTUnwrap(
            ListeningSetlistDiscBuilder.disc(
                for: show,
                memories: memories,
                catalogSongs: [catalogSong],
                coverURL: nil
            )
        )
        XCTAssertEqual(listeningDisc.title, BSLocalization.text("报批歌单"))
        XCTAssertEqual(listeningDisc.tracks.count, 2)
        XCTAssertEqual(listeningDisc.tracks[0].id, "am-song-1")
        XCTAssertFalse(ListeningSetlistDiscBuilder.isUnmatchedTrack(listeningDisc.tracks[0]))
        XCTAssertTrue(ListeningSetlistDiscBuilder.isUnmatchedTrack(listeningDisc.tracks[1]))
        XCTAssertEqual(listeningDisc.tracks[1].title, "Made Me a Man")
    }

    func testCatalogFilteringAndBeforeShowLinkRecognition() async throws {
        XCTAssertEqual(
            ShowLinkPlatformCatalog.displayName(forHost: ShowShareLink.host),
            "开场前"
        )

        let bundled = ApprovedShowCatalogService.bundledShows()
        if !bundled.isEmpty {
            XCTAssertGreaterThanOrEqual(bundled.count, 100)
            let regions = Set(bundled.map(\.region))
            for expected in ["华东", "华南", "华北", "西南", "华中", "东北", "西北"] {
                XCTAssertTrue(regions.contains(expected), "Missing region: \(expected)")
            }
            for item in bundled {
                let rawURL = try XCTUnwrap(item.approvalSourceURL, "Missing approvalSourceURL on \(item.id)")
                let host = try XCTUnwrap(URL(string: rawURL)?.host?.lowercased(), "Invalid URL on \(item.id)")
                XCTAssertTrue(host.hasSuffix(".gov.cn"), "Non-gov source URL on \(item.id): \(rawURL)")
            }

            let southwest = ApprovedShowCatalogService.filter(bundled, region: "西南", city: nil, query: "")
            XCTAssertFalse(southwest.isEmpty)
            XCTAssertTrue(southwest.allSatisfy { $0.region == "西南" })

            if let first = bundled.first, let firstShare = first.shareUrl {
                let parser = ShowLinkDraftParser()
                let parsed = try await parser.draft(from: firstShare)
                XCTAssertEqual(parsed.approvalID, first.id)
                XCTAssertEqual(parsed.coverImageURL, first.resolvedCoverImageURL)
            }
        }
        let customShow = try Show(
            name: "自定义海报",
            date: Date(),
            startTime: Date(),
            artists: [ArtistSlot(name: "任贤齐", avatarURL: "https://example.com/artist.jpg")],
            coverImageURL: "https://example.com/custom-poster.jpg"
        )
        XCTAssertEqual(
            ShowArtworkPolicy.coverURL(for: customShow)?.absoluteString,
            "https://example.com/custom-poster.jpg"
        )

        let approvalShow = try Show(
            name: "任贤齐上海站",
            date: Date(),
            startTime: Date(),
            artists: [ArtistSlot(name: "任贤齐", avatarURL: "https://example.com/artist.jpg")],
            coverImageURL: "https://beforeshow.doublewaterapps.com/approvals/covers/sh-2026-6635.jpg"
        )
        XCTAssertEqual(
            ShowArtworkPolicy.coverURL(for: approvalShow)?.absoluteString,
            "https://example.com/artist.jpg"
        )

        let memory = ShowSetlistMemory(showID: approvalShow.id, manualTitle: "心太软", manualArtistName: "任贤齐", order: 1)
        let dummyTrack = ListeningDiscTrack(id: "t1", title: "心太软", artistName: "任贤齐", artworkURL: nil, duration: 240, previewURL: nil)
        let rehearsal = ListeningDisc(
            id: "compilation-\(approvalShow.id)-rehearsal",
            title: ListeningCopy.text("彩排"),
            artworkURL: nil,
            tracks: [dummyTrack],
            origin: .compilation(showID: approvalShow.id, number: 1)
        )
        let singalong = ListeningDisc(
            id: "compilation-\(approvalShow.id)-singalong",
            title: ListeningCopy.text("大合唱"),
            artworkURL: nil,
            tracks: [dummyTrack],
            origin: .compilation(showID: approvalShow.id, number: 2)
        )
        let merged = ListeningSetlistDiscBuilder.prependIfPresent(
            to: [rehearsal, singalong],
            show: approvalShow,
            memories: [memory],
            catalogSongs: [],
            coverURL: nil
        )
        XCTAssertEqual(merged.map(\.title), [BSLocalization.text("报批歌单"), ListeningCopy.text("大合唱")])
    }

    func testSavedCoverUsesOneSourceAndDoesNotPromoteAFestivalPerformer() throws {
        let photo = "https://example.com/artist.jpg"
        let generated = "https://beforeshow.doublewaterapps.com/approvals/covers/example.jpg"
        let slot = ArtistSlot(name: "任贤齐", avatarURL: photo)
        let concert = try Show(name: "任贤齐上海站", date: .now, startTime: .now,
                               artists: [ArtistSlot(name: "任賢齊", avatarURL: nil), slot], coverImageURL: generated)
        let festival = try Show(name: "春日音乐节", date: .now, startTime: .now,
                                artists: [slot], coverImageURL: generated)
        let doubleBill = try Show(name: "双专场", date: .now, startTime: .now,
                                  artists: [slot, ArtistSlot(name: "另一位", avatarURL: nil)], coverImageURL: generated)
        XCTAssertEqual(ShowArtworkPolicy.coverURL(for: concert)?.absoluteString, photo)
        XCTAssertEqual(WidgetShowSnapshot(show: concert, generatedAt: .now).coverImageURL, photo)
        XCTAssertNil(ShowArtworkPolicy.coverURL(for: festival))
        XCTAssertNil(ShowArtworkPolicy.coverURL(for: doubleBill))
        XCTAssertNil(WidgetShowSnapshot(show: festival, generatedAt: .now).coverImageURL)
    }

    func testCatalogArtworkUsesKnownPortraitsAndFallsBackForIncompleteLineups() throws {
        var item = try XCTUnwrap(ApprovedShowCatalogService.bundledShows().first)
        item.name = "春日双专场"
        item.artists = ["乐队 A", "乐队 B"]
        item.artistAvatarURL = "https://example.com/a.jpg"
        item.coverImageURL = ApprovedShowCatalogService.defaultCoverURLString(for: item.id)
        let portraits = [ArtistNameMatching.normalized("乐队 B"): "https://example.com/b.jpg"]
        XCTAssertEqual(ApprovedCatalogArtwork(item: item, portraits: portraits).thumbnail,
                       .pair("https://example.com/a.jpg", "https://example.com/b.jpg"))
        XCTAssertEqual(ApprovedCatalogArtwork(item: item, portraits: [:]).thumbnail, .lineup(item.artists))
        item.name = "春日音樂節"
        item.artists = ["乐队 A"]
        XCTAssertEqual(ApprovedCatalogArtwork(item: item, portraits: portraits).thumbnail, .event)
        item.name = "春日雙專場"
        XCTAssertEqual(ApprovedCatalogArtwork(item: item, portraits: portraits).thumbnail, .event)
    }

    func testCatalogOrdersByDateAndDoesNotPresentAnEstimatedStartAsConfirmed() throws {
        var later = try XCTUnwrap(ApprovedShowCatalogService.bundledShows().first { !$0.setlist.isEmpty })
        later.date = "2030-08-12"
        later.endDate = nil
        var earlier = later
        earlier.id = "earlier"
        earlier.date = "2030-08-11"
        earlier.setlist = []
        earlier.startTime = "19:30"
        earlier.hasExactStartTime = false
        XCTAssertEqual(ApprovedShowCatalogService.sortShows([later, earlier]).map(\.id), [earlier.id, later.id])
        XCTAssertEqual(earlier.dateSummary, earlier.date)
        XCTAssertNil(earlier.draft().startTime)
    }

    func testCloudSummaryKeepsDetailedCatalogMetadata() async throws {
        let local = try XCTUnwrap(ApprovedShowCatalogService.bundledShows().first {
            !$0.setlist.isEmpty && !$0.artists.isEmpty && $0.confirmedStartTime != nil
        })
        let revisedName = local.name + "（更新）"
        let data = try JSONSerialization.data(withJSONObject: [
            "ok": true,
            "shows": [["_id": local.id, "city": local.city, "name": revisedName,
                       "date": local.date, "venueName": local.venueName]]
        ])
        let service = ApprovedShowCatalogService(session: StubSession(
            statusCode: 200, body: String(decoding: data, as: UTF8.self)
        ))
        let results = await service.loadShows()
        let merged = try XCTUnwrap(results.first { $0.id == local.id })
        XCTAssertEqual(merged.artists, local.artists)
        XCTAssertEqual(merged.setlist, local.setlist)
        XCTAssertEqual(merged.confirmedStartTime, local.confirmedStartTime)
        XCTAssertEqual(merged.artistAvatarURL, local.artistAvatarURL)

        XCTAssertEqual(ApprovedShowCatalogService.cachedOrBundledShows().first { $0.id == local.id }?.name, revisedName)
        let offlineService = ApprovedShowCatalogService(session: StubSession(statusCode: 503, body: ""))
        let offlineResults = await offlineService.loadShows()
        XCTAssertEqual(offlineResults.first { $0.id == local.id }?.name, revisedName)
        XCTAssertEqual(ApprovedShowCatalogService.cachedOrBundledShow(id: local.id)?.name, revisedName)
    }
}
