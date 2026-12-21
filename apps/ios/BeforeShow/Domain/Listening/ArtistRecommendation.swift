import Foundation

enum ArtistRecommendationSource: String, Codable, Equatable, Sendable {
    /// 场景 A：当前音乐节真实阵容中的陌生宝藏乐队。
    case festivalLineup
    /// 场景 B：基于足迹口味推荐、且已通过真实曲库校验可试听的跨场艺人。
    case crossShow
}

struct ArtistRecommendation: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let artistName: String
    let reason: String
    let source: ArtistRecommendationSource
    let appleMusicArtistID: String?
    let avatarURL: URL?
    let sampleTrackTitle: String?
    let samplePreviewURL: URL?
    let usedAppleIntelligence: Bool

    init(
        id: UUID = UUID(),
        artistName: String,
        reason: String,
        source: ArtistRecommendationSource,
        appleMusicArtistID: String? = nil,
        avatarURL: URL? = nil,
        sampleTrackTitle: String? = nil,
        samplePreviewURL: URL? = nil,
        usedAppleIntelligence: Bool = false
    ) {
        self.id = id
        self.artistName = artistName
        self.reason = reason
        self.source = source
        self.appleMusicArtistID = appleMusicArtistID
        self.avatarURL = avatarURL
        self.sampleTrackTitle = sampleTrackTitle
        self.samplePreviewURL = samplePreviewURL
        self.usedAppleIntelligence = usedAppleIntelligence
    }
}

/// 艺人实体与 30 秒试听校验结果（用于跨场推荐防幻觉过滤与头像补全）。
struct GroundedArtistSample: Equatable, Sendable {
    let canonicalName: String
    let appleMusicArtistID: String?
    let avatarURL: URL?
    let sampleTrackTitle: String?
    let samplePreviewURL: URL?

    var hasPlayableSample: Bool {
        samplePreviewURL != nil
    }
}
