import Foundation
@testable import BeforeShow

struct TestStaticCatalog: ListeningMusicCatalogServicing {
    var authorization: ListeningMusicAuthorizationStatus = .authorized
    var canPlayCatalogContent: Bool = true

    func currentAuthorizationStatus() -> ListeningMusicAuthorizationStatus { authorization }
    func requestAuthorization() async -> ListeningMusicAuthorizationStatus { authorization }
    func currentAccess() async -> ListeningMusicAccess {
        ListeningMusicAccess(authorizationStatus: authorization, canPlayCatalogContent: canPlayCatalogContent)
    }
    func fetchArtistCatalog(artistID: String, fetchedAt: Date) async throws -> ListeningArtistCatalogPayload {
        throw ListeningCatalogError.artistNotFound(artistID)
    }
}

struct TestClosureArtistSearch: ArtistSearchServicing {
    let handler: @Sendable (String) async throws -> [RecognizedArtist]

    init(_ handler: @escaping @Sendable (String) async throws -> [RecognizedArtist] = { _ in [] }) {
        self.handler = handler
    }

    func searchArtists(query: String) async throws -> [RecognizedArtist] {
        try await handler(query)
    }
}

extension ListeningCatalogSongPayload {
    static func stub(
        id: String,
        title: String,
        artistID: String,
        artistName: String,
        duration: TimeInterval = 180,
        previewURL: String? = nil
    ) -> Self {
        Self(
            songID: id,
            title: title,
            artistName: artistName,
            albumID: nil,
            albumTitle: nil,
            artworkURL: nil,
            duration: duration,
            performerArtistIDs: [artistID],
            performerArtistNames: [artistName],
            previewURL: previewURL
        )
    }
}

extension ListeningArtistCatalogPayload {
    static func stub(
        artistID: String,
        artistName: String,
        songs: [ListeningCatalogSongPayload],
        fetchedAt: Date
    ) -> Self {
        let ids = songs.map(\.songID)
        return Self(
            artistID: artistID,
            artistName: artistName,
            artworkURL: nil,
            editorialText: nil,
            genreNames: [],
            orderedSongIDs: ids,
            topSongIDs: ids,
            albumIDs: [],
            songs: songs,
            albums: [],
            fetchedAt: fetchedAt
        )
    }
}
