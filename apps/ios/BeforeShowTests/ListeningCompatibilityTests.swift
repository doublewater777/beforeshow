import Foundation
import SwiftData
import XCTest
@testable import BeforeShow

@MainActor
final class ListeningCompatibilityTests: XCTestCase {
    func testArtistSlotDecodesPreArtistIDPayload() throws {
        let data = Data(#"{"name":"Artist","avatarURL":null,"appleMusicURL":"https://music.apple.com/cn/artist/name/123","albumArtworkURL":null}"#.utf8)

        let decoded = try JSONDecoder().decode(ArtistSlot.self, from: data)

        XCTAssertEqual(decoded.name, "Artist")
        XCTAssertEqual(decoded.appleMusicURL, "https://music.apple.com/cn/artist/name/123")
        XCTAssertNil(decoded.appleMusicArtistID)
    }

    func testOrphanRepairRemovesOnlyShowScopedListeningRows() throws {
        let container = try ModelContainerFactory.make(isStoredInMemoryOnly: true)
        let context = container.mainContext
        let missingShowID = UUID()
        let now = Date()
        context.insert(ShowArtistListeningPreference(showID: missingShowID, artistID: "artist", isExcluded: true))
        context.insert(ShowSetlistMemory(showID: missingShowID, catalogSongID: "song"))
        context.insert(SongFamiliarityRecord(songID: "song", actualListeningAt: now))
        context.insert(CatalogSong(appleMusicSongID: "song", title: "Song", artistName: "Artist"))
        try context.save()

        try ListeningShowDataCleaner.deleteOrphans(in: context)
        try context.save()

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ShowArtistListeningPreference>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ShowSetlistMemory>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SongFamiliarityRecord>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CatalogSong>()), 1)
    }
}
