import Foundation
import SwiftData

@Model
final class ArtistCatalogSnapshot {
    @Attribute(.unique)
    private(set) var artistID: String
    var artistName: String
    var artworkURL: String?
    var editorialText: String?
    var genreNames: [String]
    var orderedSongIDs: [String]
    var topSongIDs: [String]
    var albumIDs: [String]
    private var featuredPlaylistsData: Data?
    var fetchedAt: Date

    var featuredPlaylists: [ListeningCatalogPlaylistPayload] {
        guard let featuredPlaylistsData else { return [] }
        return (try? JSONDecoder().decode([ListeningCatalogPlaylistPayload].self, from: featuredPlaylistsData)) ?? []
    }

    init(
        artistID: String,
        artistName: String,
        artworkURL: String? = nil,
        editorialText: String? = nil,
        genreNames: [String] = [],
        orderedSongIDs: [String] = [],
        topSongIDs: [String] = [],
        albumIDs: [String] = [],
        featuredPlaylists: [ListeningCatalogPlaylistPayload] = [],
        fetchedAt: Date = Date()
    ) {
        self.artistID = artistID
        self.artistName = artistName
        self.artworkURL = artworkURL
        self.editorialText = editorialText
        self.genreNames = genreNames
        self.orderedSongIDs = orderedSongIDs
        self.topSongIDs = topSongIDs
        self.albumIDs = albumIDs
        self.featuredPlaylistsData = try? JSONEncoder().encode(featuredPlaylists)
        self.fetchedAt = fetchedAt
    }

    convenience init(payload: ListeningArtistCatalogPayload) {
        self.init(
            artistID: payload.artistID, artistName: payload.artistName, artworkURL: payload.artworkURL,
            editorialText: payload.editorialText, genreNames: payload.genreNames,
            orderedSongIDs: payload.orderedSongIDs, topSongIDs: payload.topSongIDs,
            albumIDs: payload.albumIDs, featuredPlaylists: [], fetchedAt: payload.fetchedAt
        )
    }

    func apply(payload: ListeningArtistCatalogPayload) {
        artistName = payload.artistName
        artworkURL = payload.artworkURL
        editorialText = payload.editorialText
        genreNames = payload.genreNames
        orderedSongIDs = payload.orderedSongIDs
        topSongIDs = payload.topSongIDs
        albumIDs = payload.albumIDs
        fetchedAt = payload.fetchedAt
    }

    func updateFeaturedPlaylists(_ featuredPlaylists: [ListeningCatalogPlaylistPayload]) {
        featuredPlaylistsData = try? JSONEncoder().encode(featuredPlaylists)
    }
}
