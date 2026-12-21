import SwiftData
import SwiftUI

/// 「听」页底部的紧凑艺人推荐区：
/// - 音乐节多艺人阵容展示「阵容挖宝」（封闭阵容，全机型可用）
/// - 有 ≥ 2 场足迹且支持 Apple 智能时展示「也许下一场会去看」（已校验可当场试听）
struct ArtistRecommendationSectionView: View {
    let show: Show

    @Environment(\.isRootTabActive) private var isRootTabActive
    @Query private var allShows: [Show]

    @State private var festivalGems: [ArtistRecommendation] = []
    @State private var crossShowPicks: [ArtistRecommendation] = []
    @State private var isRefreshingCrossShow = false
    @State private var previewPlayer = TimetablePreviewPlayer.shared

    private let service = ArtistRecommendationService()

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.xl) {
            if !festivalGems.isEmpty {
                sectionBlock(
                    title: BSLocalization.text("阵容挖宝"),
                    subtitle: BSLocalization.text("同场里值得先听听的陌生乐队"),
                    items: festivalGems,
                    showsRefresh: false
                )
            }

            if !crossShowPicks.isEmpty {
                sectionBlock(
                    title: BSLocalization.text("也许下一场会去看"),
                    subtitle: BSLocalization.text("结合你的足迹口味挑选，点一下直接试听"),
                    items: crossShowPicks,
                    showsRefresh: true
                )
            }
        }
        .task(id: taskSignature) {
            await loadRecommendations(forceRefreshCrossShow: false)
        }
        .onDisappear {
            previewPlayer.stop()
        }
        .onChange(of: isRootTabActive) { _, isActive in
            if !isActive {
                previewPlayer.stop()
            }
        }
    }

    private var taskSignature: String {
        "\(show.id.uuidString)-\(allShows.count)-\(lineupArtistNames.count)"
    }

    private var lineupArtistNames: [String] {
        let timetableArtists = show.timetable?.orderedDays
            .flatMap(\.performances)
            .map(\.artistName) ?? []
        return timetableArtists.isEmpty ? show.artistNames : timetableArtists
    }

    private var familiarArtistNames: [String] {
        let interested = show.timetable?.orderedDays
            .flatMap(\.performances)
            .filter(\.isInterested)
            .map(\.artistName) ?? []
        let headliners = show.timetable != nil ? show.artistNames : []
        let history = allShows
            .filter { $0.id != show.id }
            .flatMap(\.artistNames)
        return interested + headliners + history
    }

    private func sectionBlock(
        title: String,
        subtitle: String,
        items: [ArtistRecommendation],
        showsRefresh: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: BSSpacing.md) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(ListeningOverviewStyle.sectionTitle)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(BSColor.Stage.muted)
                }
                Spacer()
                if showsRefresh {
                    Button {
                        Task { await loadRecommendations(forceRefreshCrossShow: true) }
                    } label: {
                        HStack(spacing: 4) {
                            if isRefreshingCrossShow {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(BSColor.Stage.muted)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            Text(BSLocalization.text("换一批"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(BSColor.Stage.muted)
                    }
                    .buttonStyle(.plain)
                    .disabled(isRefreshingCrossShow)
                }
            }
            .padding(.horizontal, BSSpacing.roomy)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(items) { item in
                        recommendationCard(item)
                    }
                }
                .padding(.horizontal, BSSpacing.roomy)
            }
        }
    }

    private func recommendationCard(_ item: ArtistRecommendation) -> some View {
        let isPlaying = previewPlayer.isPlaying(performanceID: item.id)
        let isLoading = previewPlayer.isLoading(performanceID: item.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                avatarView(url: item.avatarURL, name: item.artistName)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.artistName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BSColor.Stage.foreground)
                        .lineLimit(1)

                    if let track = item.sampleTrackTitle, !track.isEmpty {
                        Text(track)
                            .font(.system(size: 11))
                            .foregroundStyle(BSColor.Stage.muted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    previewPlayer.toggle(
                        performanceID: item.id,
                        artistName: item.artistName,
                        artistID: item.appleMusicArtistID
                    )
                } label: {
                    Group {
                        if isLoading {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(BSColor.Stage.accent)
                        } else {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(isPlaying ? BSColor.Stage.background : BSColor.Stage.foreground)
                        }
                    }
                    .frame(width: 30, height: 30)
                    .background(
                        isPlaying ? BSColor.Stage.accent : Color.white.opacity(0.08),
                        in: Circle()
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? BSLocalization.text("暂停试听") : BSLocalization.text("试听代表作"))
            }

            Text(item.reason)
                .font(.system(size: 11.5))
                .foregroundStyle(BSColor.Stage.muted)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 228, alignment: .leading)
        .background(BSColor.Stage.surface.opacity(0.75), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isPlaying ? BSColor.Stage.accent.opacity(0.45) : BSColor.Stage.border, lineWidth: 1)
        )
    }

    private func avatarView(url: URL?, name: String) -> some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        avatarPlaceholder(name: name)
                    }
                }
            } else {
                avatarPlaceholder(name: name)
            }
        }
        .frame(width: 38, height: 38)
        .clipShape(Circle())
    }

    private func avatarPlaceholder(name: String) -> some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.08))
            Text(String(name.prefix(1)))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(BSColor.Stage.muted)
        }
    }

    @MainActor
    private func loadRecommendations(forceRefreshCrossShow: Bool) async {
        let signals = TimetableUserTasteSignals.build(from: allShows)
        let allKnownArtists = Array(Set(allShows.flatMap(\.artistNames)))

        if !forceRefreshCrossShow {
            festivalGems = await service.festivalLineupGems(
                festivalName: show.name,
                lineupNames: lineupArtistNames,
                familiarNames: familiarArtistNames,
                tasteArtists: signals.preferredArtistNames
            )
        }

        if forceRefreshCrossShow { isRefreshingCrossShow = true }
        defer { isRefreshingCrossShow = false }

        let refreshed = await service.crossShowRecommendations(
            tasteArtists: signals.preferredArtistNames,
            excludedArtists: allKnownArtists,
            forceRefresh: forceRefreshCrossShow
        )
        if !forceRefreshCrossShow || !refreshed.isEmpty {
            crossShowPicks = refreshed
        }
    }
}
