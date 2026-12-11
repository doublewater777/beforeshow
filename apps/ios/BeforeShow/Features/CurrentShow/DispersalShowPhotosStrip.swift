import Photos
import SwiftUI

/// 散场仪式内的「今晚的镜头」自动相册胶片条：
/// 仅在已授权时静默拉取演出当晚时间窗内的照片；未授权时以轻量入口按需请求，不主动弹权限框。
struct DispersalShowPhotosStrip: View {
    let show: Show

    @State private var extras = ShowExtrasStore.shared
    @State private var authStatus = ShowWindowPhotoFinder.authorizationStatus
    @State private var photos: [MatchedShowPhoto] = []
    @State private var isLoading = false

    private var selectedIDs: [String] {
        extras.dispersalPhotoAssetIDs(for: show.id)
    }

    var body: some View {
        Group {
            if authStatus == .notDetermined {
                promptRow
            } else if !photos.isEmpty {
                filmstripSection
            }
        }
        .task(id: show.id) {
            authStatus = ShowWindowPhotoFinder.authorizationStatus
            if authStatus == .authorized || authStatus == .limited {
                await loadWindowPhotos()
            }
        }
    }

    private var promptRow: some View {
        Button {
            Task {
                let granted = await ShowWindowPhotoFinder.requestReadAccess()
                authStatus = granted
                if granted == .authorized || granted == .limited {
                    await loadWindowPhotos()
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "photo.stack")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(BSLocalization.text("从相册找出这晚的现场照"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BSColor.Stage.foreground)
                    Text(BSLocalization.text("仅按演出时段本地匹配，点选即可印进散场卡"))
                        .font(.system(size: 11))
                        .foregroundStyle(BSColor.Stage.muted)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.muted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(BSColor.Stage.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dispersal.findNightPhotos")
    }

    private var filmstripSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(BSLocalization.text("今晚镜头"))
                    .font(BSFont.V3.caption)
                    .tracking(BSFont.Editorial.kickerTracking)
                    .foregroundStyle(BSColor.Stage.muted)
                Rectangle()
                    .fill(BSColor.Stage.border)
                    .frame(height: 1)
                Text(
                    selectedIDs.isEmpty
                        ? BSLocalization.format("找到 %lld 张", photos.count)
                        : BSLocalization.format("已选 %lld / 3", selectedIDs.count)
                )
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(selectedIDs.isEmpty ? BSColor.Stage.muted : BSColor.Stage.accent)
                .fixedSize()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(photos) { photo in
                        photoTile(photo)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .accessibilityIdentifier("dispersal.nightPhotosStrip")
    }

    private func photoTile(_ photo: MatchedShowPhoto) -> some View {
        let selectedIndex = selectedIDs.firstIndex(of: photo.id)
        return Button {
            toggleSelection(photo.id)
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(uiImage: photo.thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 76, height: 98)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(
                                selectedIndex != nil ? BSColor.Stage.accent : Color.white.opacity(0.14),
                                lineWidth: selectedIndex != nil ? 2 : 1
                            )
                    )

                if let selectedIndex {
                    Text(selectedIndex == 0 ? BSLocalization.text("主图") : "\(selectedIndex + 1)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(BSColor.Stage.background)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(BSColor.Stage.accent))
                        .padding(5)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func toggleSelection(_ id: String) {
        var next = selectedIDs
        if let index = next.firstIndex(of: id) {
            next.remove(at: index)
        } else if next.count < 3 {
            next.append(id)
        } else {
            next.removeFirst()
            next.append(id)
        }
        extras.setDispersalPhotoAssetIDs(next, for: show.id)
    }

    private func loadWindowPhotos() async {
        guard !isLoading else { return }
        isLoading = true
        let window = ShowWindowPhotoFinder.timeWindow(for: show)
        photos = await ShowWindowPhotoFinder.fetchThumbnails(in: window)
        isLoading = false
    }
}

/// 散场卡上的精选亮点条：展示「★ 现场最爱曲目」与「WITH 同行名字」（双人票根）。
struct DispersalCardHighlightsStrip: View {
    let favoriteTrack: String?
    let companionName: String?
    let ink: Color
    let accent: Color

    var body: some View {
        if favoriteTrack != nil || companionName != nil {
            VStack(alignment: .leading, spacing: 4) {
                if let favoriteTrack {
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(accent)
                        Text(favoriteTrack)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                    }
                }
                if let companionName {
                    Text(verbatim: "WITH \(companionName)")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.1)
                        .foregroundStyle(ink.opacity(0.75))
                        .lineLimit(1)
                }
            }
            .padding(.top, 4)
        }
    }
}

/// 散场卡主图渲染：优先使用用户挑选的演出当晚现场照，否则回退到演出封面。
struct DispersalCardHeroPhoto: View {
    let customImage: UIImage?
    let coverURL: String?
    let cornerRadius: CGFloat

    var body: some View {
        if let customImage {
            Image(uiImage: customImage)
                .resizable()
                .scaledToFill()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            ShowCoverImageView(
                urlString: coverURL,
                aspectRatio: 3.0 / 4.0,
                contentMode: .fill,
                cornerRadius: cornerRadius,
                restoresPersistedImageOnFirstFrame: true
            )
        }
    }
}
