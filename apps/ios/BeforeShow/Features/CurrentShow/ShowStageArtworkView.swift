import SwiftUI

/// 决定舞台 LED 墙与舞台灯光采样的视觉策略：
/// - 用户上传的自选海报 / 票务真实海报：100% 保持原海报；
/// - 过审自动封面或无封面：在 App 暗色舞台上优先用主唱的 Apple Music 艺人写真渲染电影级暗色舞台海报，
///   同时让舞台灯光从艺人写真采样配色；无艺人写真时平滑兜底到新版暗色舞台过审封面。
@MainActor
enum ShowStageArtworkPolicy {
    static func primaryArtistAvatarURL(
        for show: Show,
        resolver: ArtistAvatarResolver = .shared
    ) -> URL? {
        for slot in show.artists {
            if let url = resolver.displayURL(for: slot) {
                return url
            }
        }
        return nil
    }

    static func usesGeneratedApprovalCover(_ show: Show) -> Bool {
        ApprovedShowCatalogService.isGeneratedApprovalCoverURL(show.coverImageURL)
    }

    static func hasCustomPoster(_ show: Show) -> Bool {
        guard let raw = show.coverImageURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return false
        }
        return !usesGeneratedApprovalCover(show)
    }

    /// 舞台灯光采样源：自定义海报优先；过审封面/无封面时优先用 Apple Music 艺人写真取色。
    static func lightSourceURL(
        for show: Show,
        resolver: ArtistAvatarResolver = .shared
    ) -> URL? {
        if hasCustomPoster(show) {
            return ShowCoverReference.url(show.coverImageURL)
        }
        return primaryArtistAvatarURL(for: show, resolver: resolver)
            ?? ShowCoverReference.url(show.coverImageURL)
    }
}

/// 首页「当前」Tab 与「现场详情」共用的舞台 LED 墙视图：
/// 当没有用户自选海报（或仅带默认过审封面）且有主唱 Apple Music 头像时，
/// 用原生暗色剧场写真卡片呈现，避免信息过密的文档图破坏暗色舞台质感。
struct ShowStageArtworkView: View {
    let show: Show
    var alignment: Alignment = .center
    var cornerRadius: CGFloat = 2
    var restoresPersistedImageOnFirstFrame = false

    private var resolver: ArtistAvatarResolver { .shared }

    private var usesNativeArtistPoster: Bool {
        !ShowStageArtworkPolicy.hasCustomPoster(show) && artistPortraitURL != nil
    }

    private var artistPortraitURL: URL? {
        _ = resolver.revision
        return ShowStageArtworkPolicy.primaryArtistAvatarURL(for: show, resolver: resolver)
    }

    private var headlineText: String {
        if let firstArtist = show.artistNames.first, !firstArtist.isEmpty {
            return firstArtist
        }
        return show.name
    }

    private var metaLine: String {
        let formatter = DateFormatter()
        formatter.calendar = show.timingCalendar()
        formatter.timeZone = show.timingCalendar().timeZone
        formatter.dateFormat = "MM.dd"
        let datePart = formatter.string(from: show.effectiveDate)
        return [show.city, datePart].compactMap {
            let trimmed = $0?.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed?.isEmpty == false ? trimmed : nil
        }.joined(separator: " · ")
    }

    var body: some View {
        if usesNativeArtistPoster, let portraitURL = artistPortraitURL {
            GeometryReader { proxy in
                let width = proxy.size.width
                let isApproval = ShowStageArtworkPolicy.usesGeneratedApprovalCover(show)
                ZStack(alignment: .bottomLeading) {
                    ShowCoverImageView(
                        urlString: portraitURL.absoluteString,
                        aspectRatio: 3.0 / 4.0,
                        contentMode: .fill,
                        alignment: .top,
                        enforcesAspectRatio: false,
                        cornerRadius: cornerRadius,
                        restoresPersistedImageOnFirstFrame: restoresPersistedImageOnFirstFrame
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)

                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.32), location: 0),
                            .init(color: .clear, location: 0.28),
                            .init(color: .black.opacity(0.45), location: 0.62),
                            .init(color: .black.opacity(0.92), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    VStack(alignment: .leading, spacing: max(3, width * 0.02)) {
                        if isApproval {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(BSColor.Stage.accent)
                                    .frame(width: 5, height: 5)
                                Text(BSLocalization.text("官方过审"))
                                    .font(.system(size: max(9, width * 0.06), weight: .bold))
                                    .foregroundStyle(BSColor.Stage.foreground.opacity(0.92))
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.5))
                        }

                        Spacer(minLength: 4)

                        Text(headlineText)
                            .font(.system(size: max(15, width * 0.125), weight: .heavy))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.72)
                            .shadow(color: .black.opacity(0.55), radius: 6, y: 2)

                        if !metaLine.isEmpty {
                            Text(metaLine)
                                .font(.system(size: max(10, width * 0.068), weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.76))
                                .lineLimit(1)
                        }
                    }
                    .padding(max(10, width * 0.075))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            }
        } else {
            ShowCoverImageView(
                urlString: show.coverImageURL,
                aspectRatio: 3.0 / 4.0,
                contentMode: .fill,
                alignment: alignment,
                enforcesAspectRatio: false,
                cornerRadius: cornerRadius,
                restoresPersistedImageOnFirstFrame: restoresPersistedImageOnFirstFrame
            )
        }
    }
}
