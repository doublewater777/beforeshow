import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 端侧艺人推荐生成结果（后续必须再经过真实候选池或 iTunes/MusicKit 实体校验）。
struct OnDeviceArtistSuggestion: Equatable, Sendable {
    let artistName: String
    let reason: String
}

protocol OnDeviceArtistDiscovering: Sendable {
    /// 场景 A：从封闭的音乐节真实阵容候选池中挑出最多 `limit` 组陌生宝藏艺人。
    func pickFestivalGems(
        festivalName: String,
        tasteArtists: [String],
        unfamiliarLineupCandidates: [String],
        limit: Int,
        languageCode: String
    ) async -> [OnDeviceArtistSuggestion]?

    /// 场景 B：基于用户历史口味生成跨场候选艺人（调用方负责通过真实曲库校验过滤）。
    func suggestCrossShowArtists(
        tasteArtists: [String],
        excludedArtists: [String],
        limit: Int,
        languageCode: String
    ) async -> [OnDeviceArtistSuggestion]?
}

struct LiveOnDeviceArtistDiscoveryEngine: OnDeviceArtistDiscovering {
    let availability: any OnDeviceIntelligenceAvailabilityProviding

    init(availability: any OnDeviceIntelligenceAvailabilityProviding = LiveAppleIntelligenceAvailability()) {
        self.availability = availability
    }

    func pickFestivalGems(
        festivalName: String,
        tasteArtists: [String],
        unfamiliarLineupCandidates: [String],
        limit: Int,
        languageCode: String
    ) async -> [OnDeviceArtistSuggestion]? {
        guard !unfamiliarLineupCandidates.isEmpty, limit > 0, availability.isAvailable else {
            return nil
        }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return try? await OnDeviceIntelligenceRunner.runWithTimeout(seconds: 7.5) {
                try await Self.generateFestivalGems(
                    festivalName: festivalName,
                    tasteArtists: tasteArtists,
                    candidates: unfamiliarLineupCandidates,
                    limit: limit,
                    languageCode: languageCode
                )
            }
        }
        #endif
        return nil
    }

    func suggestCrossShowArtists(
        tasteArtists: [String],
        excludedArtists: [String],
        limit: Int,
        languageCode: String
    ) async -> [OnDeviceArtistSuggestion]? {
        guard tasteArtists.count >= 2, limit > 0, availability.isAvailable else {
            return nil
        }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return try? await OnDeviceIntelligenceRunner.runWithTimeout(seconds: 7.5) {
                try await Self.generateCrossShowSuggestions(
                    tasteArtists: tasteArtists,
                    excludedArtists: excludedArtists,
                    limit: limit,
                    languageCode: languageCode
                )
            }
        }
        #endif
        return nil
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func generateFestivalGems(
        festivalName: String,
        tasteArtists: [String],
        candidates: [String],
        limit: Int,
        languageCode: String
    ) async throws -> [OnDeviceArtistSuggestion] {
        let replyLanguage = languageCode.hasPrefix("en") ? "English" : "Simplified Chinese"
        let instructions = """
        You help live-music fans discover hidden-gem acts on a festival lineup.
        Rules:
        - Output strictly in \(replyLanguage).
        - Every artistName MUST copy an entry verbatim from the provided Candidates list. Never invent names.
        - Pick up to \(limit) distinct acts that best bridge the user's known taste.
        - Keep each reason under 24 Chinese characters or 14 English words, understated and concrete.
        """
        let prompt = """
        Festival: \(festivalName)
        User's taste profile artists: \(tasteArtists.prefix(15).joined(separator: ", "))
        Candidates (choose ONLY from this exact list):
        \(candidates.prefix(40).map { "- \($0)" }.joined(separator: "\n"))
        """
        let session = LanguageModelSession(model: .default, instructions: instructions)
        let response = try await session.respond(to: prompt, generating: GeneratedArtistPickList.self)
        return response.content.picks.map {
            OnDeviceArtistSuggestion(
                artistName: $0.artistName.trimmingCharacters(in: .whitespacesAndNewlines),
                reason: $0.reason.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    @available(iOS 26.0, *)
    private static func generateCrossShowSuggestions(
        tasteArtists: [String],
        excludedArtists: [String],
        limit: Int,
        languageCode: String
    ) async throws -> [OnDeviceArtistSuggestion] {
        let replyLanguage = languageCode.hasPrefix("en") ? "English" : "Simplified Chinese"
        let instructions = """
        You recommend real, touring live-music artists/bands similar to a listener's concert history.
        Rules:
        - Output strictly in \(replyLanguage).
        - Only recommend well-known, real bands or musicians with published studio albums. Never invent artist names.
        - Never include any artist from the Excluded list.
        - Prefer artists known for great live performances in the same regional/genre ecosystem as the user's taste.
        - Keep each reason under 24 Chinese characters or 14 English words, understated and non-hype.
        """
        let prompt = """
        User's concert history & high-rated artists: \(tasteArtists.prefix(15).joined(separator: ", "))
        Excluded (do not suggest): \(excludedArtists.prefix(30).joined(separator: ", "))
        Suggest \(limit) distinct real artists to listen to before their next tour.
        """
        let session = LanguageModelSession(model: .default, instructions: instructions)
        let response = try await session.respond(to: prompt, generating: GeneratedArtistPickList.self)
        return response.content.picks.map {
            OnDeviceArtistSuggestion(
                artistName: $0.artistName.trimmingCharacters(in: .whitespacesAndNewlines),
                reason: $0.reason.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }
    #endif
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable(description: "One recommended live-music artist with a brief taste-matched reason.")
private struct GeneratedArtistPick {
    @Guide(description: "Exact artist or band name.")
    var artistName: String

    @Guide(description: "One understated, specific live-music reason under 24 Chinese characters or 14 English words.")
    var reason: String
}

@available(iOS 26.0, *)
@Generable(description: "A short curated list of recommended artists.")
private struct GeneratedArtistPickList {
    var picks: [GeneratedArtistPick]
}
#endif
