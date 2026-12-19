import Foundation

struct ListeningArtistPresentation: Identifiable {
    let id: String
    let name: String
    let artworkURL: URL?
    let editorialText: String?
    let genres: [String]
    let top: [ListeningDiscTrack]
    let all: [ListeningDiscTrack]
    let albums: [ListeningDisc]
}
