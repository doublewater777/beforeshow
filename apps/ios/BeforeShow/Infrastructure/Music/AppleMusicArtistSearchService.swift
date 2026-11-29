import Foundation
import MusicKit
import OSLog

/// Internal source signal: public artist search does not require MusicKit access.
enum ArtistCatalogSearchError: Error {
    case accessUnavailable
}

enum ArtistSearchError: Error, Equatable, Sendable {
    case authorizationRequired(ListeningMusicAuthorizationStatus)
    case network
    case catalogUnavailable
    case rateLimited
    case server(statusCode: Int)
    case invalidResponse(statusCode: Int?)
    case decoding
}

/// Boundary so the form / picker never has to know about the search backend directly.
/// Empty results mean a completed search. Failures retain the reason needed to recover.
protocol ArtistSearchServicing: Sendable {
    func searchArtists(query: String) async throws -> [RecognizedArtist]
    func searchArtists(query: String, exactMatchRequired: Bool) async throws -> [RecognizedArtist]
    func searchInteractiveArtists(query: String) async throws -> [RecognizedArtist]
}

extension ArtistSearchServicing {
    func searchInteractiveArtists(query: String) async throws -> [RecognizedArtist] {
        try await searchArtists(query: query)
    }

    func searchArtists(query: String, exactMatchRequired: Bool) async throws -> [RecognizedArtist] {
        try await searchArtists(query: query)
    }
}

typealias ArtistSearchOperation = @Sendable (_ query: String, _ limit: Int, _ exactMatchRequired: Bool) async throws -> [RecognizedArtist]
typealias ArtistMarketSearchOperation = @Sendable (_ query: String, _ limit: Int, _ exactMatchRequired: Bool, _ country: String) async throws -> [RecognizedArtist]

/// Production artist search.
///
/// MusicKit owns artist search whenever music access is available. Its empty
/// results and request failures never trigger an iTunes search. The public iTunes
/// artist search is used only when MusicKit access is unavailable.
actor AppleMusicArtistSearchService: ArtistSearchServicing {
    private static let logger = Logger(subsystem: "com.doublewaterapps.beforeshow", category: "ArtistSearch")
    let limit: Int
    let country: String?
    let session: URLSession

    private let catalogSearch: ArtistSearchOperation
    private let fallbackSearch: ArtistMarketSearchOperation
    private let countryResolver: @Sendable () async -> String
    private let authorizationStatus: @Sendable () -> ListeningMusicAuthorizationStatus
    private var cachedAuthorization: ListeningMusicAuthorizationStatus?
    private var cache: [String: (expiresAt: ContinuousClock.Instant, candidates: [RecognizedArtist], isComplete: Bool)] = [:]

    init(limit: Int = 8, country: String? = nil, session: URLSession = .shared) {
        self.limit = limit
        self.country = country
        self.session = session
        self.authorizationStatus = { MusicKitListeningCatalogService().currentAuthorizationStatus() }
        self.catalogSearch = Self.searchMusicKitCatalog
        self.countryResolver = {
            // Native MusicKit uses the account storefront; an explicit market only
            // applies to the no-permission iTunes path.
            let preferred = MusicAuthorization.currentStatus == .authorized ? nil : country
            return await Self.currentFallbackCountry(preferred: preferred)
        }
        self.fallbackSearch = { query, limit, _, region in
            try await Self.searchITunesArtists(
                query: query,
                limit: limit,
                country: region,
                session: session
            )
        }
    }

    /// Test seam for the source-selection policy without live Apple services.
    init(
        limit: Int = 8,
        catalogSearch: @escaping ArtistSearchOperation,
        fallbackSearch: @escaping ArtistSearchOperation,
        countryResolver: @escaping @Sendable () async -> String = { "US" },
        authorizationStatus: @escaping @Sendable () -> ListeningMusicAuthorizationStatus = {
            MusicKitListeningCatalogService().currentAuthorizationStatus()
        }
    ) {
        self.limit = limit
        self.country = nil
        self.session = .shared
        self.catalogSearch = catalogSearch
        self.countryResolver = countryResolver
        self.authorizationStatus = authorizationStatus
        self.fallbackSearch = { query, limit, exactMatchRequired, _ in
            try await fallbackSearch(query, limit, exactMatchRequired)
        }
    }

    /// Regional test seam: exercise the same country argument that the production
    /// iTunes request receives, without requiring a live Apple Music account.
    init(
        limit: Int = 8,
        catalogSearch: @escaping ArtistSearchOperation,
        regionalFallbackSearch: @escaping ArtistMarketSearchOperation,
        countryResolver: @escaping @Sendable () async -> String
    ) {
        self.limit = limit
        self.country = nil
        self.session = .shared
        self.catalogSearch = catalogSearch
        self.countryResolver = countryResolver
        self.authorizationStatus = { MusicKitListeningCatalogService().currentAuthorizationStatus() }
        self.fallbackSearch = regionalFallbackSearch
    }

    func searchArtists(query: String) async throws -> [RecognizedArtist] {
        try await searchArtists(query: query, exactMatchRequired: false)
    }

    func searchArtists(query: String, exactMatchRequired: Bool) async throws -> [RecognizedArtist] {
        try await searchArtists(query: query, exactMatchRequired: exactMatchRequired, allowsPublicFallback: true)
    }

    func searchInteractiveArtists(query: String) async throws -> [RecognizedArtist] {
        try await searchArtists(query: query, exactMatchRequired: false, allowsPublicFallback: false)
    }

    private func searchArtists(query: String, exactMatchRequired: Bool, allowsPublicFallback: Bool) async throws -> [RecognizedArtist] {
        try Task.checkCancellation()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let authorization = authorizationStatus()
        if !allowsPublicFallback, authorization != .authorized {
            throw ArtistSearchError.authorizationRequired(authorization)
        }
        if cachedAuthorization != authorization {
            cache.removeAll()
            cachedAuthorization = authorization
        }
        // Keep script variants distinct: simplified and traditional queries can
        // return different catalog results even though they compare as the same name.
        let queryKey = ArtistNameMatching.searchKey(trimmed)
        // Resolve the market before looking up cached results. Apple Music's storefront
        // can change while the device region and Music authorization remain unchanged.
        let resolvedCountry = await countryResolver()
        try Task.checkCancellation()
        let resolvedAuthorization = authorizationStatus()
        if !allowsPublicFallback, resolvedAuthorization != .authorized {
            throw ArtistSearchError.authorizationRequired(resolvedAuthorization)
        }
        let key = queryKey + "|" + resolvedCountry + "|" + authorization.rawValue
            + (allowsPublicFallback ? "|fallback" : "|catalog")
        if let cached = cache[key], cached.expiresAt > .now, !exactMatchRequired || cached.isComplete {
            return cached.candidates
        }
        let results = try await searchUncachedArtists(
            query: trimmed, exactMatchRequired: exactMatchRequired, country: resolvedCountry,
            allowsPublicFallback: allowsPublicFallback
        )
        try Task.checkCancellation()
        let completedAuthorization = authorizationStatus()
        if !allowsPublicFallback, completedAuthorization != .authorized {
            throw ArtistSearchError.authorizationRequired(completedAuthorization)
        }
        let officialPhotos = results.filter(\.isOfficialArtistPhoto)
        if !officialPhotos.isEmpty {
            await MainActor.run { officialPhotos.forEach(ArtistAvatarResolver.shared.record) }
        }
        if !results.isEmpty, authorizationStatus() == authorization {
            let now = ContinuousClock.now
            cache = cache.filter { $0.value.expiresAt > now }
            if cache.count >= 32, let oldest = cache.min(by: { $0.value.expiresAt < $1.value.expiresAt })?.key {
                cache.removeValue(forKey: oldest)
            }
            cache[key] = (now.advanced(by: .seconds(60)), results,
                          exactMatchRequired || Self.containsExactMatch(results, query: trimmed))
        }
        return results
    }

    private static func validCountry(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              value.count == 2,
              value.unicodeScalars.allSatisfy({ (65...90).contains($0.value) }) else { return nil }
        return value
    }

    static func fallbackCountry(preferred: String?, musicStorefront: String?, deviceRegion: String?) -> String {
        validCountry(preferred) ?? validCountry(musicStorefront) ?? validCountry(deviceRegion) ?? "US"
    }

    static func currentFallbackCountry(preferred: String?) async -> String {
        if let valid = validCountry(preferred) { return valid }
        // Prefer the account storefront, without asking for Music authorization.
        let storefront: String?
        if MusicAuthorization.currentStatus == .authorized {
            storefront = try? await MusicDataRequest.currentCountryCode
        } else {
            storefront = nil
        }
        return fallbackCountry(preferred: preferred, musicStorefront: storefront,
                               deviceRegion: Locale.autoupdatingCurrent.region?.identifier)
    }

    private func searchUncachedArtists(
        query: String, exactMatchRequired: Bool, country: String, allowsPublicFallback: Bool
    ) async throws -> [RecognizedArtist] {
        do {
            let candidates = ArtistNameMatching.searchCandidates(try await catalogSearch(query, limit, exactMatchRequired))
            try Task.checkCancellation()
            return Array(candidates.prefix(limit))
        } catch is CancellationError {
            throw CancellationError()
        } catch ArtistCatalogSearchError.accessUnavailable {
            // No permission: keep matching available without prompting here.
            try Task.checkCancellation()
            let status = authorizationStatus()
            if !allowsPublicFallback {
                if status == .authorized { throw ArtistSearchError.catalogUnavailable }
                throw ArtistSearchError.authorizationRequired(status)
            }
        } catch {
            try Task.checkCancellation()
            if (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw error as? ArtistSearchError ?? (error is URLError ? .network : .catalogUnavailable)
        }

        let candidates = ArtistNameMatching.searchCandidates(try await fallbackSearch(query, limit, exactMatchRequired, country))
        try Task.checkCancellation()
        return Self.orderedITunesCandidates(candidates, query: query, limit: limit)
    }

    private static func searchMusicKitCatalog(query: String, limit: Int, exactMatchRequired: Bool) async throws -> [RecognizedArtist] {
        guard MusicAuthorization.currentStatus == .authorized else {
            throw ArtistCatalogSearchError.accessUnavailable
        }
        var candidates: [RecognizedArtist] = []
        do {
            var request = MusicCatalogSearchRequest(term: query, types: [Artist.self, Song.self])
            request.limit = limit
            let response = try await request.response()
            try Task.checkCancellation()
            candidates = ArtistNameMatching.searchCandidates(response.artists.map(toRecognized))
            if !candidates.isEmpty && (!exactMatchRequired || containsExactMatch(candidates, query: query)) {
                return candidates
            }

            // An artist can exist in the catalog while missing from its artist search index.
            // Resolve the songs' artist relationships rather than treating song IDs as artist IDs.
            let songs = response.songs
            if songs.isEmpty { return candidates }
            var artistRelationships = MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: songs.map(\.id))
            artistRelationships.properties = [.artists]
            let resolvedSongs = try await artistRelationships.response().items
            try Task.checkCancellation()
            // A resource request by ID need not return songs in search order.
            let songsByID = Dictionary(grouping: resolvedSongs, by: \.id)
            let relatedArtists = songs.flatMap { songsByID[$0.id]?.first?.artists?.map(toRecognized) ?? [] }
            candidates.append(contentsOf: relatedArtists)
            return Array(ArtistNameMatching.searchCandidates(candidates).prefix(limit))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            let failure = error as NSError
            logger.error("Artist catalog search failed: \(failure.domain, privacy: .public) (\(failure.code))")
            if !candidates.isEmpty {
                return Array(ArtistNameMatching.searchCandidates(candidates).prefix(limit))
            }
            if MusicAuthorization.currentStatus != .authorized {
                throw ArtistCatalogSearchError.accessUnavailable
            }
            throw error
        }
    }

    private static func toRecognized(_ artist: Artist) -> RecognizedArtist {
        RecognizedArtist(
            id: artist.id.rawValue,
            canonicalName: artist.name,
            avatarURL: artist.artwork?.url(width: 240, height: 240),
            appleMusicURL: artist.url,
            isOfficialArtistPhoto: artist.artwork != nil
        )
    }

    private static func searchITunesArtists(
        query: String,
        limit: Int,
        country: String,
        session: URLSession
    ) async throws -> [RecognizedArtist] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "entity", value: "musicArtist"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "country", value: country)
        ]
        guard let url = components.url else { throw ArtistSearchError.invalidResponse(statusCode: nil) }
        let decoded: ITunesSearchResponse = try await decodeITunesResponse(from: url, session: session)
        return await withTaskGroup(of: (Int, RecognizedArtist).self) { group in
            for (index, result) in decoded.results.enumerated() {
                group.addTask { (index, await resolveITunesArtist(result, session: session)) }
            }
            var candidates = Array<RecognizedArtist?>(repeating: nil, count: decoded.results.count)
            for await (index, artist) in group { candidates[index] = artist }
            return candidates.compactMap { $0 }
        }
    }

    private static func decodeITunesResponse<Response: Decodable>(
        from url: URL,
        session: URLSession
    ) async throws -> Response {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
            try Task.checkCancellation()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            if (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw ArtistSearchError.network
        }

        guard let http = response as? HTTPURLResponse else {
            throw ArtistSearchError.invalidResponse(statusCode: nil)
        }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 429 { throw ArtistSearchError.rateLimited }
            if (500..<600).contains(http.statusCode) {
                throw ArtistSearchError.server(statusCode: http.statusCode)
            }
            throw ArtistSearchError.invalidResponse(statusCode: http.statusCode)
        }

        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw ArtistSearchError.decoding
        }
    }

    private static func resolveITunesArtist(_ result: ITunesArtist, session: URLSession) async -> RecognizedArtist {
        let id = String(result.artistId)
        let link = result.artistLinkUrl.flatMap(URL.init(string:))
        let directPhoto = upgradedArtworkURL(result.artworkUrl100, size: 240)
        // A public iTunes artist response usually supplies an identity and link only.
        let publicPhoto: URL?
        if directPhoto == nil, let link {
            publicPhoto = await publicArtistPortrait(at: link, artistID: id, session: session)
        } else {
            publicPhoto = nil
        }
        return RecognizedArtist(
            id: id,
            canonicalName: result.artistName,
            avatarURL: directPhoto ?? publicPhoto,
            appleMusicURL: link,
            isOfficialArtistPhoto: publicPhoto != nil
        )
    }

    private static func publicArtistPortrait(at link: URL, artistID: String, session: URLSession) async -> URL? {
        guard AppleMusicArtistIdentity.artistID(from: link.absoluteString) == artistID,
              let (data, response) = try? await session.data(for: URLRequest(url: link, timeoutInterval: 5)),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              AppleMusicArtistIdentity.artistID(from: http.url?.absoluteString) == artistID,
              let html = String(data: data, encoding: .utf8) else { return nil }

        let range = NSRange(html.startIndex..., in: html)
        for match in publicArtistMetadata.matches(in: html, range: range) {
            guard let metadataRange = Range(match.range(at: 1), in: html),
                  let metadata = try? JSONDecoder().decode(
                      PublicArtistMetadata.self, from: Data(html[metadataRange].utf8)
                  ),
                  metadata.type == "MusicGroup",
                  AppleMusicArtistIdentity.artistID(from: metadata.url) == artistID,
                  let image = URL(string: metadata.image),
                  image.scheme == "https",
                  let host = image.host, host.hasSuffix(".mzstatic.com"),
                  image.path.hasPrefix("/image/thumb/") else { continue }
            return image
        }
        return nil
    }

    private static let publicArtistMetadata = try! NSRegularExpression(
        pattern: #"<script\b[^>]*\stype\s*=\s*["']application/ld\+json["'][^>]*>(.*?)</script\s*>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )

    private struct PublicArtistMetadata: Decodable {
        let type: String
        let url: String
        let image: String

        enum CodingKeys: String, CodingKey {
            case type = "@type"
            case url, image
        }
    }

    private static func containsExactMatch(_ candidates: [RecognizedArtist], query: String) -> Bool {
        let normalizedQuery = ArtistNameMatching.normalized(query)
        return candidates.contains { ArtistNameMatching.normalized($0.canonicalName) == normalizedQuery }
    }

    private static func orderedITunesCandidates(
        _ candidates: [RecognizedArtist],
        query: String,
        limit: Int
    ) -> [RecognizedArtist] {
        let normalizedQuery = ArtistNameMatching.normalized(query)
        let relevant = candidates.filter { ArtistNameMatching.contains($0.canonicalName, query: query) }
        let combined = relevant.isEmpty ? candidates : relevant
        let ordered = combined.filter { ArtistNameMatching.normalized($0.canonicalName) == normalizedQuery }
            + combined.filter { ArtistNameMatching.normalized($0.canonicalName) != normalizedQuery }

        return Array(ordered.prefix(limit))
    }

    private static func upgradedArtworkURL(_ rawValue: String?, size: Int) -> URL? {
        guard let rawValue, !rawValue.isEmpty else { return nil }
        let upgradedValue = rawValue.replacingOccurrences(
            of: "100x100",
            with: "\(size)x\(size)"
        )
        return URL(string: upgradedValue)
    }
}

private struct ITunesSearchResponse: Decodable {
    let resultCount: Int
    let results: [ITunesArtist]
}

private struct ITunesArtist: Decodable, Sendable {
    let artistId: Int
    let artistName: String
    let artistLinkUrl: String?
    let artworkUrl100: String?
}

/// Resolve a representative album for a confirmed artist identity, or one unique exact match.
actor ArtistAlbumArtworkResolver {
    static let shared = ArtistAlbumArtworkResolver()

    private let session: any URLSessionProtocol
    private let search: any ArtistSearchServicing
    /// The listener's Apple Music market; a China-only lookup misses artists outside that catalog.
    private let country: @Sendable () async -> String
    private var cache: [String: URL?] = [:]

    init(
        session: any URLSessionProtocol = URLSession.shared,
        country: @escaping @Sendable () async -> String = {
            await AppleMusicArtistSearchService.currentFallbackCountry(preferred: nil)
        },
        search: (any ArtistSearchServicing)? = nil
    ) {
        self.session = session
        self.country = country
        self.search = search ?? AppleMusicArtistSearchService()
    }

    func artworkURL(forArtistName name: String, artistID: String? = nil) async -> URL? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let country = await country()
        let key = "\(country)|\(artistID.map { "id:\($0)" } ?? "name:\(ArtistNameMatching.normalized(trimmed))")"
        if cache.keys.contains(key) { return cache[key] ?? nil }
        do {
            let resolvedID: String?
            if let artistID {
                resolvedID = artistID
            } else {
                let candidates = try await search.searchArtists(query: trimmed, exactMatchRequired: true)
                resolvedID = ArtistNameMatching.uniqueExactMatch(for: trimmed, among: candidates)?.id
            }
            let resolved: URL?
            if let resolvedID, let numericID = Int(resolvedID) {
                resolved = try await latestAlbumArtworkURL(artistID: numericID, country: country)
            } else {
                resolved = nil
            }
            try Task.checkCancellation()
            cache.updateValue(resolved, forKey: key)
            return resolved
        } catch {
            // A transient service failure must remain retryable in this launch.
            return nil
        }
    }

    private func latestAlbumArtworkURL(artistID: Int, country: String) async throws -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")!
        components.queryItems = [
            URLQueryItem(name: "id", value: String(artistID)),
            URLQueryItem(name: "entity", value: "album"),
            URLQueryItem(name: "limit", value: "25"),
            URLQueryItem(name: "country", value: country)
        ]
        guard let url = components.url else { throw ArtistSearchError.invalidResponse(statusCode: nil) }
        let data = try await fetch(url)
        let decoded = try JSONDecoder().decode(ITunesLookupResponse.self, from: data)
        return Self.bestArtworkURL(from: decoded.results, artistID: artistID)
    }

    /// Only artwork belonging to this artist may be persisted onto their lineup slots.
    static func bestArtworkURL(from collections: [ITunesCollection], artistID: Int) -> URL? {
        let usable = collections.filter { $0.wrapperType == "collection" && $0.artworkUrl100 != nil }
        let own = usable.filter { $0.artistId == artistID }
        let artwork = own
            .sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
            .first?
            .artworkUrl100?
            .replacingOccurrences(of: "100x100", with: "600x600")
        return artwork.flatMap { URL(string: $0) }
    }

    private func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(for: URLRequest(url: url))
        guard let http = response as? HTTPURLResponse else { throw ArtistSearchError.invalidResponse(statusCode: nil) }
        guard (200..<300).contains(http.statusCode) else { throw ArtistSearchError.server(statusCode: http.statusCode) }
        return data
    }
}

struct ITunesCollection: Decodable, Equatable {
    let wrapperType: String
    let artistId: Int?
    let releaseDate: String?
    let artworkUrl100: String?
}

private struct ITunesLookupResponse: Decodable {
    let results: [ITunesCollection]
}
