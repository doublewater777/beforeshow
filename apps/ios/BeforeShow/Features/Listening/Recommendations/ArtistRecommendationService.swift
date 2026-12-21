import Foundation

protocol ArtistRecommendationCatalogGrounding: Sendable {
    func verifyAndLoadSample(artistName: String) async -> GroundedArtistSample?
}

/// 复用现有 `AppleMusicArtistSearchService` 与 iTunes 30 秒试听检索做实体校验，杜绝端侧推荐幻觉。
struct LiveArtistRecommendationCatalogGrounding: ArtistRecommendationCatalogGrounding {
    private let search: any ArtistSearchServicing
    private let session: URLSession

    init(
        search: any ArtistSearchServicing = AppleMusicArtistSearchService(limit: 4),
        session: URLSession = .shared
    ) {
        self.search = search
        self.session = session
    }

    func verifyAndLoadSample(artistName: String) async -> GroundedArtistSample? {
        let trimmed = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let candidates = (try? await search.searchArtists(query: trimmed, exactMatchRequired: true)) ?? []
        let targetKey = TimetableUserTasteSignals.normalize(trimmed)
        let matched = candidates.first {
            TimetableUserTasteSignals.normalize($0.canonicalName) == targetKey
        } ?? candidates.first

        guard let matched else { return nil }
        let sample = await fetchSamplePreview(artistName: matched.canonicalName, artistID: matched.id)
        return GroundedArtistSample(
            canonicalName: matched.canonicalName,
            appleMusicArtistID: matched.id,
            avatarURL: matched.avatarURL ?? sample?.artworkURL,
            sampleTrackTitle: sample?.title,
            samplePreviewURL: sample?.previewURL
        )
    }

    private func fetchSamplePreview(artistName: String, artistID: String?) async -> ListeningPlaybackItem? {
        let id = artistID.flatMap { $0.isEmpty ? nil : $0 }
        let country = await AppleMusicArtistSearchService.currentFallbackCountry(preferred: nil)
        var components = URLComponents(string: "https://itunes.apple.com/\(id == nil ? "search" : "lookup")")!
        components.queryItems = [
            URLQueryItem(name: id == nil ? "term" : "id", value: id ?? artistName),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "15"),
            URLQueryItem(name: "country", value: country)
        ]
        guard let url = components.url,
              let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(TimetablePreviewSearchResponse.self, from: data) else {
            return nil
        }
        return decoded.preview(artistName: artistName, artistID: id)
    }
}

/// 艺人推荐编排器：
/// - 场景 A（音乐节同场挖宝）：候选池严格锁死在当前音乐节真实阵容，零幻觉，全机型可用。
/// - 场景 B（跨场发现）：由端侧 Apple 智能结合足迹口味生成，并强制经真实曲库 + 可试听曲目过滤。
struct ArtistRecommendationService: Sendable {
    struct CachedCrossShowPayload: Codable {
        let fingerprint: String
        let createdAt: Date
        let items: [ArtistRecommendation]
    }

    static let crossShowCacheKey = "beforeShow.artistRecommendations.crossShow.v1"
    static let cacheTTL: TimeInterval = 7 * 24 * 60 * 60

    var discoveryEngine: any OnDeviceArtistDiscovering = LiveOnDeviceArtistDiscoveryEngine()
    var grounding: any ArtistRecommendationCatalogGrounding = LiveArtistRecommendationCatalogGrounding()

    /// 提取当前音乐节中用户尚未熟悉/未标记想看的封闭陌生候选池。
    /// 支持双语艺人名归一化匹配（如「落日飞车 Sunset Rollercoaster」命中「落日飞车」或「Sunset Rollercoaster」）。
    static func unfamiliarLineupCandidates(
        lineupNames: [String],
        familiarNames: [String]
    ) -> [String] {
        let familiarKeys = familiarNames
            .map(TimetableUserTasteSignals.normalize)
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        var result: [String] = []
        for name in lineupNames {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = TimetableUserTasteSignals.normalize(trimmed)
            guard !key.isEmpty,
                  !matchesAnyFamiliar(candidateKey: key, familiarKeys: familiarKeys),
                  seen.insert(key).inserted else {
                continue
            }
            result.append(trimmed)
        }
        return result
    }

    private static func matchesAnyFamiliar(candidateKey: String, familiarKeys: [String]) -> Bool {
        for familiar in familiarKeys {
            if candidateKey == familiar { return true }
            if familiar.count >= 2 && candidateKey.contains(familiar) { return true }
            if candidateKey.count >= 2 && familiar.contains(candidateKey) { return true }
        }
        return false
    }

    /// 场景 A：从当前音乐节陌生阵容中挑出最多 `limit` 组宝藏艺人。
    func festivalLineupGems(
        festivalName: String,
        lineupNames: [String],
        familiarNames: [String],
        tasteArtists: [String],
        limit: Int = 3,
        languageCode: String = Locale.preferredLanguages.first ?? "zh-Hans"
    ) async -> [ArtistRecommendation] {
        guard lineupNames.count >= 4, limit > 0 else { return [] }
        let candidates = Self.unfamiliarLineupCandidates(
            lineupNames: lineupNames,
            familiarNames: familiarNames
        )
        guard !candidates.isEmpty else { return [] }

        let candidateByKey = Dictionary(
            candidates.map { (TimetableUserTasteSignals.normalize($0), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var chosen: [(name: String, reason: String, usedAI: Bool)] = []
        var pickedKeys = Set<String>()

        if let suggestions = await discoveryEngine.pickFestivalGems(
            festivalName: festivalName,
            tasteArtists: tasteArtists,
            unfamiliarLineupCandidates: candidates,
            limit: limit,
            languageCode: languageCode
        ) {
            for item in suggestions {
                let key = TimetableUserTasteSignals.normalize(item.artistName)
                guard let exactCandidate = candidateByKey[key],
                      pickedKeys.insert(key).inserted else {
                    continue
                }
                let reason = item.reason.isEmpty
                    ? BSLocalization.text("同场阵容里值得提前听听的乐队")
                    : item.reason
                chosen.append((exactCandidate, reason, true))
                if chosen.count >= limit { break }
            }
        }

        // 规则兜底补足（或未开启 Apple 智能时全走规则）
        if chosen.count < limit {
            for candidate in candidates {
                let key = TimetableUserTasteSignals.normalize(candidate)
                guard pickedKeys.insert(key).inserted else { continue }
                chosen.append((
                    candidate,
                    BSLocalization.text("同场阵容 · 先听 30 秒决定去不去"),
                    false
                ))
                if chosen.count >= limit { break }
            }
        }

        let indexedSamples = await withTaskGroup(of: (Int, GroundedArtistSample?).self) { group in
            for (index, entry) in chosen.enumerated() {
                group.addTask {
                    let sample = await grounding.verifyAndLoadSample(artistName: entry.name)
                    return (index, sample)
                }
            }
            var result: [Int: GroundedArtistSample?] = [:]
            for await (index, sample) in group {
                result[index] = sample
            }
            return result
        }

        return chosen.enumerated().map { index, entry in
            let sample = indexedSamples[index] ?? nil
            return ArtistRecommendation(
                artistName: entry.name,
                reason: entry.reason,
                source: .festivalLineup,
                appleMusicArtistID: sample?.appleMusicArtistID,
                avatarURL: sample?.avatarURL,
                sampleTrackTitle: sample?.sampleTrackTitle,
                samplePreviewURL: sample?.samplePreviewURL,
                usedAppleIntelligence: entry.usedAI
            )
        }
    }

    /// 场景 B：基于用户历史观演口味推荐跨场艺人，并强制校验真实艺人 + 可试听曲目。
    func crossShowRecommendations(
        tasteArtists: [String],
        excludedArtists: [String],
        limit: Int = 4,
        forceRefresh: Bool = false,
        now: Date = Date(),
        defaults: UserDefaults? = .standard,
        languageCode: String = Locale.preferredLanguages.first ?? "zh-Hans"
    ) async -> [ArtistRecommendation] {
        guard tasteArtists.count >= 2, limit > 0 else { return [] }

        let fingerprint = Self.tasteFingerprint(tasteArtists: tasteArtists, languageCode: languageCode)
        if !forceRefresh,
           let cached = loadCache(fingerprint: fingerprint, now: now, defaults: defaults),
           !cached.isEmpty {
            return Array(cached.prefix(limit))
        }

        guard let rawSuggestions = await discoveryEngine.suggestCrossShowArtists(
            tasteArtists: tasteArtists,
            excludedArtists: excludedArtists,
            limit: max(limit + 3, 6),
            languageCode: languageCode
        ), !rawSuggestions.isEmpty else {
            return []
        }

        let excludedKeys = Set(excludedArtists.map(TimetableUserTasteSignals.normalize))
        var seen = Set<String>()
        var verified: [ArtistRecommendation] = []

        for suggestion in rawSuggestions {
            let key = TimetableUserTasteSignals.normalize(suggestion.artistName)
            guard !key.isEmpty,
                  !excludedKeys.contains(key),
                  seen.insert(key).inserted else {
                continue
            }
            guard let sample = await grounding.verifyAndLoadSample(artistName: suggestion.artistName),
                  sample.hasPlayableSample else {
                continue
            }
            let canonicalKey = TimetableUserTasteSignals.normalize(sample.canonicalName)
            guard !excludedKeys.contains(canonicalKey) else { continue }
            verified.append(ArtistRecommendation(
                artistName: sample.canonicalName,
                reason: suggestion.reason.isEmpty
                    ? BSLocalization.text("和你的观演口味很接近")
                    : suggestion.reason,
                source: .crossShow,
                appleMusicArtistID: sample.appleMusicArtistID,
                avatarURL: sample.avatarURL,
                sampleTrackTitle: sample.sampleTrackTitle,
                samplePreviewURL: sample.samplePreviewURL,
                usedAppleIntelligence: true
            ))
            if verified.count >= limit { break }
        }

        if !verified.isEmpty {
            saveCache(
                CachedCrossShowPayload(fingerprint: fingerprint, createdAt: now, items: verified),
                defaults: defaults
            )
        }
        return verified
    }

    static func tasteFingerprint(tasteArtists: [String], languageCode: String) -> String {
        let normalized = tasteArtists.prefix(12)
            .map(TimetableUserTasteSignals.normalize)
            .sorted()
            .joined(separator: "|")
        return "\(languageCode.prefix(5)):\(normalized)"
    }

    private func loadCache(
        fingerprint: String,
        now: Date,
        defaults: UserDefaults?
    ) -> [ArtistRecommendation]? {
        guard let defaults,
              let data = defaults.data(forKey: Self.crossShowCacheKey),
              let payload = try? JSONDecoder().decode(CachedCrossShowPayload.self, from: data),
              payload.fingerprint == fingerprint,
              now.timeIntervalSince(payload.createdAt) < Self.cacheTTL else {
            return nil
        }
        return payload.items
    }

    private func saveCache(_ payload: CachedCrossShowPayload, defaults: UserDefaults?) {
        guard let defaults, let data = try? JSONEncoder().encode(payload) else { return }
        defaults.set(data, forKey: Self.crossShowCacheKey)
    }
}
