import Foundation

/// YouTube results through our Cloudflare proxy, which holds the API key and caches each artist for a day.
/// YouTube allows no stream extraction, so these videos open in the YouTube app instead of the dock.
struct YouTubeVideoSearchService: ArtistVideoSearching {
    static let endpoint = URL(string: "https://beforeshow.doublewaterapps.com/api/artist-videos")!

    var session: any URLSessionProtocol = URLSession.shared

    func videos(for artist: String) async throws -> [ArtistVideo] {
        var components = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "q", value: artist)]
        let (data, response) = try await session.data(for: URLRequest(url: components.url!))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try Self.videos(from: data)
    }

    func stream(for videoID: String) async throws -> ArtistVideoStream {
        throw URLError(.unsupportedURL)
    }

    static func videos(from data: Data) throws -> [ArtistVideo] {
        struct Payload: Decodable {
            struct Video: Decodable {
                let id: String
                let title: String
                let author: String
                let playCount: Int
                let duration: String
                let coverURL: URL?
            }
            let videos: [Video]
        }
        return try JSONDecoder().decode(Payload.self, from: data).videos.map {
            ArtistVideo(
                bvid: $0.id, title: $0.title, author: $0.author, playCount: $0.playCount,
                duration: $0.duration, coverURL: $0.coverURL, source: .youtube
            )
        }
    }
}
