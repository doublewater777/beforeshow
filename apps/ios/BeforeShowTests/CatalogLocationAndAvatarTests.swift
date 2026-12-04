import Foundation
import XCTest
@testable import BeforeShow

@MainActor
final class CatalogLocationAndAvatarTests: XCTestCase {
    private actor StubArtistSearch: ArtistSearchServicing {
        let responses: [String: [RecognizedArtist]]
        private(set) var queries: [String] = []

        init(responses: [String: [RecognizedArtist]]) {
            self.responses = responses
        }

        func searchArtists(query: String) async throws -> [RecognizedArtist] {
            queries.append(query)
            return responses[query] ?? []
        }

        func recordedQueries() -> [String] {
            queries
        }
    }

    private func makeShow(
        id: String,
        region: String = "华东",
        city: String = "上海",
        name: String = "测试演唱会",
        date: String = "2026-12-20",
        artists: [String] = ["周杰伦"],
        artistAvatarURL: String? = nil,
        artistAvatars: [String: String]? = nil
    ) -> ApprovedCatalogShow {
        ApprovedCatalogShow(
            id: id,
            region: region,
            city: city,
            name: name,
            date: date,
            startTime: "19:30",
            hasExactStartTime: true,
            endDate: nil,
            venueName: "测试场馆",
            venueAddress: nil,
            approvalNo: "TEST-001",
            approvalSourcePlatform: "文旅局",
            approvalSourceURL: "https://zwfw.mct.gov.cn/test",
            approvalType: "new",
            amendmentSummary: nil,
            artists: artists,
            setlist: [],
            coverImageURL: nil,
            artistAvatarURL: artistAvatarURL,
            artistAvatars: artistAvatars,
            shareUrl: nil
        )
    }

    func testLocationMatcherHandlesCitiesCountiesEnglishAliasesRegionsAndOverseas() {
        let shows = [
            makeShow(id: "sh1", region: "华东", city: "上海", date: "2026-12-10"),
            makeShow(id: "gz1", region: "华南", city: "广州", date: "2026-12-11"),
            makeShow(id: "yw1", region: "华东", city: "义乌", date: "2026-12-12"),
            makeShow(id: "cm1", region: "华南", city: "澄迈县", date: "2026-12-13"),
            makeShow(id: "bj1", region: "华北", city: "北京", date: "2026-12-14")
        ]

        // Chinese municipality with suffix
        XCTAssertEqual(
            ApprovedShowCatalogLocationMatcher.match(UserLocatedPlace(city: "上海市", administrativeArea: "上海市"), in: shows),
            .city("上海")
        )

        // English city name fallback
        XCTAssertEqual(
            ApprovedShowCatalogLocationMatcher.match(UserLocatedPlace(city: "Shanghai", administrativeArea: "Shanghai"), in: shows),
            .city("上海")
        )

        // County-level city via subLocality
        XCTAssertEqual(
            ApprovedShowCatalogLocationMatcher.match(
                UserLocatedPlace(city: "金华市", administrativeArea: "浙江省", subLocality: "义乌市"),
                in: shows
            ),
            .city("义乌")
        )

        // County without trailing 县 still matches 澄迈县
        XCTAssertEqual(
            ApprovedShowCatalogLocationMatcher.match(
                UserLocatedPlace(city: "澄迈", administrativeArea: "海南省"),
                in: shows
            ),
            .city("澄迈县")
        )

        // City with no shows falls back to its region
        XCTAssertEqual(
            ApprovedShowCatalogLocationMatcher.match(
                UserLocatedPlace(city: "嘉兴市", administrativeArea: "浙江省"),
                in: shows
            ),
            .region("华东", displayCity: "嘉兴")
        )

        // Overseas user falls back cleanly without filtering out all shows
        XCTAssertEqual(
            ApprovedShowCatalogLocationMatcher.match(
                UserLocatedPlace(city: "Cupertino", administrativeArea: "CA"),
                in: shows
            ),
            .unmatched(displayCity: "Cupertino")
        )
    }

    func testLocationMatcherSectionsNearbyBeforeOtherCitiesPreservingDateOrder() {
        let shows = [
            makeShow(id: "gz1", region: "华南", city: "广州", date: "2026-12-10"),
            makeShow(id: "sh1", region: "华东", city: "上海", date: "2026-12-11"),
            makeShow(id: "bj1", region: "华北", city: "北京", date: "2026-12-12"),
            makeShow(id: "sh2", region: "华东", city: "上海", date: "2026-12-15")
        ]

        let citySectioned = ApprovedShowCatalogLocationMatcher.section(shows, near: .city("上海"))
        XCTAssertEqual(citySectioned.nearbyTitle, "上海")
        XCTAssertEqual(citySectioned.nearbyShows.map(\.id), ["sh1", "sh2"])
        XCTAssertEqual(citySectioned.otherShows.map(\.id), ["gz1", "bj1"])

        let regionSectioned = ApprovedShowCatalogLocationMatcher.section(shows, near: .region("华南", displayCity: "深圳"))
        XCTAssertEqual(regionSectioned.nearbyTitle, "华南")
        XCTAssertEqual(regionSectioned.nearbyShows.map(\.id), ["gz1"])
        XCTAssertEqual(regionSectioned.otherShows.map(\.id), ["sh1", "bj1", "sh2"])

        let unmatched = ApprovedShowCatalogLocationMatcher.section(shows, near: .unmatched(displayCity: "Tokyo"))
        XCTAssertNil(unmatched.nearbyTitle)
        XCTAssertTrue(unmatched.nearbyShows.isEmpty)
        XCTAssertEqual(unmatched.otherShows.map(\.id), ["gz1", "sh1", "bj1", "sh2"])
    }

    func testAddressPartsParserNormalizesAppleMapsAddressRepresentations() {
        let place = ApprovedShowCatalogLocationMatcher.placeFromAddressParts(
            cityName: "杭州市",
            cityWithContext: "杭州市, 浙江省",
            fullAddress: "浙江省杭州市西湖区"
        )
        XCTAssertEqual(place?.city, "杭州")
        XCTAssertEqual(place?.administrativeArea, "浙江")
    }

    func testMultiArtistAvatarsDecodeDraftAndRenderDoubleBillPairThumbnail() throws {
        let json = """
        {
          "id": "double-bill-1",
          "region": "华东",
          "city": "上海",
          "name": "SHQT & Fayzz 双专场",
          "date": "2026-12-18",
          "venueName": "育音堂音乐公园",
          "artists": ["SHQT（上海秋天）", "Fayzz"],
          "setlist": [],
          "artistAvatarURL": "https://example.com/shqt.jpg",
          "artistAvatars": {
            "SHQT（上海秋天）": "https://example.com/shqt.jpg",
            "Fayzz": "https://example.com/fayzz.jpg"
          }
        }
        """
        let show = try JSONDecoder().decode(ApprovedCatalogShow.self, from: Data(json.utf8))
        XCTAssertEqual(show.avatarURL(forArtist: "Fayzz"), "https://example.com/fayzz.jpg")

        let draft = show.draft()
        XCTAssertEqual(draft.artists.map(\.avatarURL), [
            "https://example.com/shqt.jpg",
            "https://example.com/fayzz.jpg"
        ])

        let artwork = ApprovedCatalogArtwork(item: show, portraits: [:])
        XCTAssertEqual(artwork.thumbnail, .pair("https://example.com/shqt.jpg", "https://example.com/fayzz.jpg"))
    }

    func testCatalogArtistAvatarStoreResolvesParentheticalQueriesAndAppliesIdentities() async {
        let fkj = RecognizedArtist(
            id: "576449771",
            canonicalName: "FKJ",
            avatarURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/fkj/800x800cc.jpg"),
            appleMusicURL: URL(string: "https://music.apple.com/cn/artist/fkj/576449771"),
            isOfficialArtistPhoto: true
        )
        let stub = StubArtistSearch(responses: ["FKJ": [fkj]])
        let store = CatalogArtistAvatarStore(search: stub)

        XCTAssertEqual(
            CatalogArtistAvatarStore.lookupQueries(for: "FKJ（French Kiwi Juice）").prefix(2),
            ["FKJ", "French Kiwi Juice"]
        )

        let resolved = await store.resolve(artistName: "FKJ（French Kiwi Juice）")
        XCTAssertEqual(resolved?.id, "576449771")
        XCTAssertEqual(
            store.portraitURL(for: "FKJ（French Kiwi Juice）"),
            "https://is1-ssl.mzstatic.com/image/thumb/fkj/800x800cc.jpg"
        )

        // Second lookup is served from memory without another remote query
        _ = await store.resolve(artistName: "FKJ（French Kiwi Juice）")
        let queries = await stub.recordedQueries()
        XCTAssertEqual(queries, ["FKJ"])

        var draft = makeShow(id: "fkj-1", name: "FKJ 上海巡演", artists: ["FKJ（French Kiwi Juice）"]).draft()
        store.applyResolvedIdentities(to: &draft)
        XCTAssertEqual(draft.artists.first?.appleMusicArtistID, "576449771")
        XCTAssertEqual(
            draft.artists.first?.avatarURL,
            "https://is1-ssl.mzstatic.com/image/thumb/fkj/800x800cc.jpg"
        )
    }

    func testCatalogPlaceholderShowUpgradesCleanlyWhenMergedWithTicketLink() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let day = calendar.date(from: DateComponents(year: 2026, month: 6, day: 20))!
        let start = calendar.date(from: DateComponents(year: 2026, month: 6, day: 20, hour: 19, minute: 30))!
        let end = calendar.date(from: DateComponents(year: 2026, month: 6, day: 20, hour: 21, minute: 30))!

        let existing = try Show(
            name: "测试音乐节",
            date: day,
            startTime: start,
            endDate: nil,
            endTime: nil,
            city: "上海",
            venueName: "世博公园",
            artists: [ArtistSlot(name: "落日飞车")],
            coverImageURL: "https://\(ShowShareLink.host)/approvals/covers/gov-123.png",
            sourceURL: "https://\(ShowShareLink.host)/s/abc"
        )

        let ticketDraft = ShowDraft(
            name: "测试音乐节",
            date: day,
            startTime: start,
            endDate: day,
            endTime: end,
            city: "上海",
            venueName: "世博公园",
            venueAddress: "浦东新区世博大道",
            artists: [ArtistSlot(name: "落日飞车"), ArtistSlot(name: "新裤子"), ArtistSlot(name: "痛仰")],
            coverImageURL: "https://img.alicdn.com/damai-poster.jpg",
            sourceURL: "https://m.damai.cn/shows/item.html?itemId=999",
            source: .link,
            recognizedFields: [.name, .date, .startTime, .city, .venueName, .artist]
        )

        let merged = ShowDraft.merging(incoming: ticketDraft, into: existing)
        XCTAssertEqual(merged.startTime, start)
        XCTAssertEqual(merged.endTime, end)
        XCTAssertEqual(merged.coverImageURL, "https://img.alicdn.com/damai-poster.jpg")
        XCTAssertEqual(merged.sourceURL, "https://m.damai.cn/shows/item.html?itemId=999")
        XCTAssertEqual(merged.artists.map(\.name), ["落日飞车", "新裤子", "痛仰"])

        let incomingShow = try ticketDraft.makeShow()
        existing.mergeDetails(from: incomingShow)
        XCTAssertEqual(existing.startTime, start)
        XCTAssertEqual(existing.endTime, end)
        XCTAssertEqual(existing.coverImageURL, "https://img.alicdn.com/damai-poster.jpg")
        XCTAssertEqual(existing.sourceURL, "https://m.damai.cn/shows/item.html?itemId=999")
        XCTAssertEqual(existing.artistNames, ["落日飞车", "新裤子", "痛仰"])
    }
}
