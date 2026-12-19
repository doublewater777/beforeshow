import SwiftData
import XCTest
@testable import BeforeShow

@MainActor
final class ListeningPersistenceTests: XCTestCase {
    func testModelContainerFactoryRegistersAllListeningModels() throws {
        let container = try ModelContainerFactory.make(isStoredInMemoryOnly: true)
        let context = container.mainContext
        let showID = UUID()
        context.insert(ArtistCatalogSnapshot(artistID: "1", artistName: "A"))
        context.insert(CatalogSong(appleMusicSongID: "10", title: "Song", artistName: "A"))
        context.insert(CatalogAlbum(appleMusicAlbumID: "20", title: "Album"))
        context.insert(SongFamiliarityRecord(songID: "10", manualConfirmedAt: Date()))
        context.insert(ShowArtistListeningPreference(showID: showID, artistID: "1", isExcluded: true))
        context.insert(ShowSetlistMemory(showID: showID, catalogSongID: "10"))
        try context.save()

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ArtistCatalogSnapshot>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CatalogSong>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CatalogAlbum>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SongFamiliarityRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ShowArtistListeningPreference>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ShowSetlistMemory>()), 1)
    }

    func testConfirmActualFamiliarityUpdatesExistingRecordWithoutDuplicating() throws {
        let container = try ModelContainerFactory.make(isStoredInMemoryOnly: true)
        let context = container.mainContext
        let firstDate = Date(timeIntervalSince1970: 100)
        let secondDate = Date(timeIntervalSince1970: 200)

        try ListeningPlaybackEvidenceCoordinator.confirmActualFamiliarity(songID: "10", at: firstDate, in: context)
        try ListeningPlaybackEvidenceCoordinator.confirmActualFamiliarity(songID: "10", at: secondDate, in: context)
        try context.save()

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SongFamiliarityRecord>()), 1)
        let familiarity = try XCTUnwrap(context.fetch(FetchDescriptor<SongFamiliarityRecord>()).first)
        XCTAssertEqual(familiarity.actualListeningAt, firstDate)
    }

    func testArtistIdentityMigrationCopiesArrayAndIsIdempotent() throws {
        let container = try ModelContainerFactory.make(isStoredInMemoryOnly: true)
        let context = container.mainContext
        let show = try Show(
            name: "Identity",
            date: Date(),
            startTime: Date(),
            artists: [ArtistSlot(
                name: "Artist",
                avatarURL: nil,
                appleMusicURL: "https://music.apple.com/cn/artist/artist-name/123456789"
            )]
        )
        context.insert(show)
        try context.save()

        AppleMusicArtistIdentityMigration.migrateIfNeeded(in: context)
        AppleMusicArtistIdentityMigration.migrateIfNeeded(in: context)

        let stored = try XCTUnwrap(context.fetch(FetchDescriptor<Show>()).first)
        XCTAssertEqual(stored.artists.first?.appleMusicArtistID, "123456789")
        XCTAssertEqual(stored.artists.count, 1)
        XCTAssertNil(AppleMusicArtistIdentity.artistID(from: "https://example.com/artist/123"))
        XCTAssertNil(AppleMusicArtistIdentity.artistID(from: "https://music.apple.com/cn/artist/name/not-a-number"))
        for url in [
            "https://music.apple.com/cn/album/name/123456789?i=987654321",
            "https://music.apple.com/cn/song/name/123456789",
            "https://music.apple.com/cn/playlist/name/123456789",
            "https://music.apple.com/album/artist/123456789",
            "https://music.apple.com/cn/artist/name/１２３",
            "https://music.apple.com/cn/artist/name/123456789/extra/987654321"
        ] {
            XCTAssertNil(AppleMusicArtistIdentity.artistID(from: url), url)
        }
    }

    func testEditingArtistNameClearsCatalogIdentity() throws {
        let now = Date()
        let show = try Show(
            name: "Edit",
            date: now,
            startTime: now,
            artists: [ArtistSlot(
                name: "Old",
                avatarURL: "avatar",
                appleMusicURL: "https://music.apple.com/cn/artist/old/123",
                appleMusicArtistID: "123",
                albumArtworkURL: "album"
            )]
        )
        var draft = ShowDraft(
            name: "Edit",
            date: now,
            startTime: now,
            artists: [ArtistSlot(
                name: "New",
                avatarURL: "avatar",
                appleMusicURL: "https://music.apple.com/cn/artist/old/123",
                appleMusicArtistID: "123",
                albumArtworkURL: "album"
            )]
        )
        draft.artists[0].name = "New"

        try show.apply(draft)

        XCTAssertNil(show.artists[0].avatarURL)
        XCTAssertNil(show.artists[0].appleMusicURL)
        XCTAssertNil(show.artists[0].appleMusicArtistID)
        XCTAssertNil(show.artists[0].albumArtworkURL)
    }

    func testSavingNewArtistSelectionPreservesConfirmedIdentity() throws {
        let show = try Show(name: "Edit", date: .now, startTime: .now,
                            artists: [ArtistSlot(name: "Old", avatarURL: nil, appleMusicArtistID: "123")])
        var draft = ShowDraft(show: show)
        draft.artists[0].name = "庄达菲"
        draft.artists[0].avatarURL = "https://example.com/new.jpg"
        draft.attachArtistIdentity(RecognizedArtist(
            id: "1483458284", canonicalName: "庄达菲", avatarURL: nil,
            appleMusicURL: URL(string: "https://music.apple.com/cn/artist/1483458284")
        ), at: 0)
        try show.apply(draft)
        XCTAssertEqual(show.artists[0].appleMusicArtistID, "1483458284")
        XCTAssertEqual(show.artists[0].avatarURL, "https://example.com/new.jpg")
    }

    func testTypingArtistNameClearsIdentityBeforeCreatingShow() throws {
        var draft = ShowDraft(name: "New Show", date: .now, startTime: .now,
                              artists: [ArtistSlot(name: "Old", avatarURL: "avatar", appleMusicURL: "https://music.apple.com/cn/artist/123", appleMusicArtistID: "123", albumArtworkURL: "album")])
        draft.updateArtistName("New", at: 0)
        let show = try draft.makeShow()
        XCTAssertNil(show.artists[0].appleMusicArtistID)
        XCTAssertNil(show.artists[0].avatarURL)
        XCTAssertNil(show.artists[0].appleMusicURL)
        XCTAssertNil(show.artists[0].albumArtworkURL)
    }

    func testDeletingPrecedingArtistKeepsRemainingIdentity() throws {
        let show = try Show(name: "Edit", date: .now, startTime: .now, artists: [
            ArtistSlot(name: "First", avatarURL: nil, appleMusicArtistID: "123"),
            ArtistSlot(name: "Second", avatarURL: nil, appleMusicArtistID: "456")
        ])
        var draft = ShowDraft(show: show)
        draft.artists.removeFirst()
        try show.apply(draft)
        XCTAssertEqual(show.artists.first?.appleMusicArtistID, "456")
    }
}
