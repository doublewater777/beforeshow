import Foundation

struct TourSetlistSong: Decodable, Equatable, Sendable {
    let title: String
    let playCount: Int
    let appleMusicSongID: String?
}

struct TourSetlistResult: Equatable, Sendable {
    let source: String
    let tourName: String?
    let sampleShowCount: Int
    let songs: [TourSetlistSong]
}

/// 通过 Cloudflare Pages 边缘代理拉取 Setlist.fm 近期巡演常驻歌单（未配置 Key 时自动回退 Apple 热门曲目）。
struct TourSetlistService: Sendable {
    static let endpoint = URL(string: "https://beforeshow.doublewaterapps.com/api/artist-setlist")!

    var session: any URLSessionProtocol = URLSession.shared

    func fetchSetlist(for artist: String, countryCode: String? = nil) async throws -> TourSetlistResult {
        let trimmed = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw URLError(.badURL)
        }
        var components = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
        var query = [URLQueryItem(name: "artist", value: trimmed)]
        let region = countryCode ?? Locale.current.region?.identifier ?? "US"
        if !region.isEmpty {
            query.append(URLQueryItem(name: "country", value: region))
        }
        components.queryItems = query

        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 15
        if let (data, response) = try? await session.data(for: request),
           let http = response as? HTTPURLResponse,
           (200..<300).contains(http.statusCode),
           let decoded = try? Self.decode(from: data),
           !decoded.songs.isEmpty {
            return decoded
        }

        return try await fetchDirectItunesFallback(artist: trimmed, countryCode: region)
    }

    private func fetchDirectItunesFallback(artist: String, countryCode: String) async throws -> TourSetlistResult {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: artist),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "attribute", value: "artistTerm"),
            URLQueryItem(name: "limit", value: "25"),
            URLQueryItem(name: "country", value: countryCode)
        ]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        struct ITunesPayload: Decodable {
            struct Item: Decodable {
                let trackId: Int?
                let trackName: String?
                let artistName: String?
            }
            let results: [Item]
        }
        let decoded = try JSONDecoder().decode(ITunesPayload.self, from: data)
        let wanted = artist.lowercased()
        let exactFiltered = decoded.results.filter { item in
            guard let itemArtist = item.artistName?.lowercased() else { return false }
            return itemArtist.contains(wanted) || wanted.contains(itemArtist)
        }
        // Apple's artistTerm search maps localized names (e.g. 王若琳 → Joanna Wang);
        // fall back to Apple's ranked artistTerm hits when the script differs.
        let candidates = exactFiltered.isEmpty ? decoded.results : exactFiltered
        var seen = Set<String>()
        var songs: [TourSetlistSong] = []
        for item in candidates {
            guard let rawTitle = item.trackName?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawTitle.isEmpty else { continue }
            let key = rawTitle.lowercased()
            guard seen.insert(key).inserted else { continue }
            songs.append(
                TourSetlistSong(
                    title: rawTitle,
                    playCount: 1,
                    appleMusicSongID: item.trackId.map(String.init)
                )
            )
            if songs.count >= 16 { break }
        }
        return TourSetlistResult(source: "itunes_top", tourName: nil, sampleShowCount: 0, songs: songs)
    }

    static func decode(from data: Data) throws -> TourSetlistResult {
        struct Payload: Decodable {
            let ok: Bool
            let source: String?
            let tourName: String?
            let sampleShowCount: Int?
            let songs: [TourSetlistSong]?
        }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard payload.ok else {
            throw URLError(.cannotParseResponse)
        }
        return TourSetlistResult(
            source: payload.source ?? "setlistfm",
            tourName: payload.tourName,
            sampleShowCount: payload.sampleShowCount ?? 0,
            songs: payload.songs ?? []
        )
    }
}
