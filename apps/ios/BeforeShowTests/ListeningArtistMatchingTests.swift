import Foundation
import XCTest
import SwiftData
@testable import BeforeShow

@MainActor final class ListeningArtistMatchingTests: XCTestCase {
    func testCandidateDoesNotWriteUntilConfirmation() async throws {
        let (container, show) = try ListenTestData.make()
        let room = ListenTestData.room(container.mainContext)
        await room.load(show: show)
        let candidate = RecognizedArtist(id: "new", canonicalName: "New Artist", avatarURL: nil, appleMusicURL: URL(string: "https://music.apple.com/artist/123"))
        XCTAssertNil(show.artists[1].appleMusicArtistID)
        await room.rematch(slotIndex: 1, artist: candidate)
        XCTAssertEqual(show.artists[1].appleMusicArtistID, "new")
        XCTAssertEqual(show.artists[1].name, "New Artist")
        XCTAssertEqual(show.artists[1].appleMusicURL, candidate.appleMusicURL?.absoluteString)
    }
}

@MainActor final class ListeningArtistLibraryTests: XCTestCase {
    func testTopAndAlbumOrderUseCatalogAndUnconnectedDoesNotBlock() async throws {
        let (container, show) = try ListenTestData.make()
        let room = ListenTestData.room(container.mainContext)
        await room.load(show: show)
        XCTAssertEqual(room.discs.first?.tracks.map(\.id), ["a2"])
        let artist = try XCTUnwrap(room.artistPresentations["a"])
        XCTAssertEqual(artist.top.map(\.id), ["a2"])
        XCTAssertEqual(artist.albums.first?.tracks.map(\.id), ["a2", "a1"])
        XCTAssertTrue(try XCTUnwrap(room.artistPresentations["c"]).top.isEmpty)
        room.loadDisc(try XCTUnwrap(artist.albums.first), songID: artist.all[1].id, autoplay: true)
        try await ListenTestData.settle(room) { room.isPlaying && room.track?.id == "a2" }
        XCTAssertEqual(room.loadedDisc?.id, "album")
        room.setActive(false)
    }
}

@MainActor final class ListeningArtistRematchTests: XCTestCase {
    func testRematchKeepsGlobalEvidenceAndPrunesOldExclusion() async throws {
        let (container, show) = try ListenTestData.make(ended: true)
        let context = container.mainContext
        try ListeningPlaybackEvidenceCoordinator.confirmActualFamiliarity(songID: "a1", at: Date().addingTimeInterval(-20000), in: context)
        context.insert(ShowArtistListeningPreference(showID: show.id, artistID: "a", isExcluded: true))
        try context.save()
        let room = ListenTestData.room(context)
        await room.load(show: show)
        await room.rematch(slotIndex: 0, artist: .init(id: "replacement", canonicalName: "Replacement", avatarURL: nil, appleMusicURL: nil))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SongFamiliarityRecord>()), 1)
        XCTAssertFalse(try context.fetch(FetchDescriptor<ShowArtistListeningPreference>()).contains { $0.artistID == "a" })
    }
}
