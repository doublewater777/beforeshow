import Foundation
import MusicKit

/// Builds an Apple Music library playlist from songs we may only know by name.
enum AppleMusicPlaylistCreator {
    struct Outcome: Equatable {
        let added: Int
        let missing: Int
    }

    enum Failure: Error, Equatable {
        case notAuthorized
        case nothingMatched
        case libraryUnavailable
    }

    static func create(name: String, songs: [PlaylistExport.Song]) async throws -> Outcome {
        guard await MusicAuthorization.request() == .authorized else { throw Failure.notAuthorized }
        let catalog = await catalogSongs(for: songs)
        guard !catalog.isEmpty else { throw Failure.nothingMatched }
        do {
            try await MusicLibrary.shared.createPlaylist(name: name, items: catalog)
        } catch {
            // Without an Apple Music subscription or Sync Library, the library refuses new playlists.
            throw Failure.libraryUnavailable
        }
        return Outcome(added: catalog.count, missing: songs.count - catalog.count)
    }

    /// A search hit counts only when the title matches and the artist is the one we asked for.
    static func isSameSong(title: String, artistName: String, as song: PlaylistExport.Song) -> Bool {
        let wanted = ShowSetlistRecording.normalized(song.artistName)
        return ShowSetlistRecording.normalized(title) == ShowSetlistRecording.normalized(song.title)
            && (wanted.isEmpty || ShowSetlistRecording.normalized(artistName).contains(wanted))
    }

    private static func catalogSongs(for songs: [PlaylistExport.Song]) async -> [Song] {
        let ids = songs.compactMap(\.appleMusicSongID).map { MusicItemID($0) }
        var byID: [MusicItemID: Song] = [:]
        if !ids.isEmpty, let response = try? await MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: ids).response() {
            byID = Dictionary(response.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        var seen = Set<MusicItemID>()
        var result: [Song] = []
        for song in songs {
            // An ID saved under another storefront can be missing here; the name still finds it.
            var match = song.appleMusicSongID.flatMap { byID[MusicItemID($0)] }
            if match == nil { match = await searchMatch(for: song) }
            if let match, seen.insert(match.id).inserted { result.append(match) }
        }
        return result
    }

    private static func searchMatch(for song: PlaylistExport.Song) async -> Song? {
        var request = MusicCatalogSearchRequest(term: "\(song.title) \(song.artistName)", types: [Song.self])
        request.limit = 5
        let hits = (try? await request.response())?.songs ?? []
        return hits.first { isSameSong(title: $0.title, artistName: $0.artistName, as: song) }
    }
}
