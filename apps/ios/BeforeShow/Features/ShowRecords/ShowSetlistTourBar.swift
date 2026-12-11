import SwiftUI

/// 歌单页顶部的「拉取近期巡演参考歌单」按钮（基于 Setlist.fm / 热门曲目边缘缓存）。
struct ShowSetlistTourImportButton: View {
    let artistName: String
    let onImport: ([ShowSetlistRecording.Song]) -> Void

    @State private var isLoading = false
    @State private var statusNote: String?
    @State private var didFail = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                Task { await fetchTourSetlist() }
            } label: {
                HStack(spacing: 8) {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(BSColor.Stage.foreground)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(BSColor.Stage.heroWarmGold)
                    }
                    Text(
                        isLoading
                            ? BSLocalization.text("正在拉取近期巡演歌单…")
                            : BSLocalization.format("拉取 %@ 巡演参考歌单", artistName)
                    )
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.foreground)
                    .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(BSColor.Stage.muted)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .accessibilityIdentifier("show.setlist.fetchTour")

            if let statusNote {
                Text(statusNote)
                    .font(.system(size: 11.5))
                    .foregroundStyle(didFail ? BSColor.Stage.live : BSColor.Stage.muted)
                    .padding(.horizontal, 4)
            }
        }
    }

    @MainActor
    private func fetchTourSetlist() async {
        guard !isLoading else { return }
        isLoading = true
        didFail = false
        statusNote = nil
        defer { isLoading = false }

        do {
            let result = try await TourSetlistService().fetchSetlist(for: artistName)
            guard !result.songs.isEmpty else {
                didFail = true
                statusNote = BSLocalization.text("暂时没找到这位艺人的近期巡演歌单")
                return
            }
            let mapped = result.songs.map { song in
                ShowSetlistRecording.Song(
                    catalogSongID: song.appleMusicSongID,
                    title: song.title,
                    artistName: artistName
                )
            }
            onImport(mapped)
            if result.source == "setlistfm", let tour = result.tourName, !tour.isEmpty {
                statusNote = BSLocalization.format("已载入「%@」常驻曲目（%lld 首）", tour, mapped.count)
            } else if result.source == "setlistfm" {
                statusNote = BSLocalization.format("已载入近期现场常驻曲目（%lld 首）", mapped.count)
            } else {
                statusNote = BSLocalization.format("已载入艺人热门代表曲目（%lld 首）", mapped.count)
            }
        } catch {
            didFail = true
            statusNote = BSLocalization.text("歌单暂时拉取失败，稍后再试")
        }
    }
}

/// 每首歌右侧的「★ 现场最爱」轻标星按钮，选中的曲目会自动印上散场卡。
struct ShowSetlistFavoriteStarButton: View {
    let showID: UUID
    let trackTitle: String

    @State private var extras = ShowExtrasStore.shared

    private var isStarred: Bool {
        extras.isFavoriteTrack(trackTitle, for: showID)
    }

    var body: some View {
        Button {
            _ = extras.toggleFavoriteTrack(trackTitle, for: showID)
        } label: {
            Image(systemName: isStarred ? "star.fill" : "star")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isStarred ? BSColor.Stage.heroWarmGold : BSColor.Stage.muted.opacity(0.65))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BSLocalization.text(isStarred ? "取消现场最爱" : "标为现场最爱"))
        .accessibilityIdentifier("show.setlist.favoriteStar")
    }
}
