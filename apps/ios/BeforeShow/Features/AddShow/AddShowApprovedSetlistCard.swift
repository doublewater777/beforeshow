import SwiftUI

/// 添加过审现场确认页里的「官方报批歌单 / 批文核验」卡片：
/// 无论来自官网链接（beforeshow://s/<token>）还是 App 内过审演出库，保存前就能直接核对整场报批曲目。
struct AddShowApprovedSetlistCard: View {
    let approvalID: String

    @State private var catalogShow: ApprovedCatalogShow?
    @State private var isExpanded = false
    @State private var isLoading = false

    private static let collapsedLimit = 6

    init(approvalID: String) {
        self.approvalID = approvalID
        _catalogShow = State(initialValue: ApprovedShowCatalogService.cachedOrBundledShow(id: approvalID))
    }

    private var sortedSongs: [ApprovedCatalogShow.SetlistSong] {
        (catalogShow?.setlist ?? []).sorted {
            ($0.order ?? .max) < ($1.order ?? .max)
        }
    }

    private var visibleSongs: [ApprovedCatalogShow.SetlistSong] {
        isExpanded ? sortedSongs : Array(sortedSongs.prefix(Self.collapsedLimit))
    }

    var body: some View {
        Group {
            if !sortedSongs.isEmpty {
                setlistCard
            } else if let show = catalogShow {
                permitOnlyCard(show)
            } else if isLoading {
                loadingCard
            }
        }
        .task(id: approvalID) {
            await refreshIfNeeded()
        }
    }

    private var setlistCard: some View {
        EditShowFormCard(
            title: BSLocalization.text("官方报批歌单"),
            icon: "music.note.list",
            tint: BSColor.Stage.accent,
            pillText: BSLocalization.format("共 %lld 首", sortedSongs.count),
            pillTint: BSColor.Accent.prepare
        ) {
            if let summary = catalogShow?.amendmentSummary, !summary.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                    Text(summary)
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(BSColor.Stage.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(BSColor.Stage.accent.opacity(0.12), in: Capsule())
            }

            VStack(spacing: 0) {
                ForEach(Array(visibleSongs.enumerated()), id: \.offset) { idx, song in
                    if idx > 0 {
                        Divider()
                            .overlay(Color.white.opacity(0.08))
                            .padding(.leading, 32)
                    }
                    HStack(spacing: 10) {
                        Text(String(format: "%02d", song.order ?? (idx + 1)))
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(BSColor.Stage.dim)
                            .frame(width: 24, alignment: .leading)

                        Text(song.title)
                            .font(.system(size: 14, weight: song.isNewlyAdded == true ? .semibold : .regular))
                            .foregroundStyle(BSColor.Stage.foreground)
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        if song.isNewlyAdded == true {
                            Text(BSLocalization.text("+新增"))
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(BSColor.Stage.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(BSColor.Stage.accent.opacity(0.14), in: Capsule())
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(.horizontal, 12)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(BSColor.Stage.border, lineWidth: 0.75)
            )

            if sortedSongs.count > Self.collapsedLimit {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(
                            isExpanded
                                ? BSLocalization.text("收起曲目单")
                                : BSLocalization.format("展开全部 %lld 首报批曲目", sortedSongs.count)
                        )
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }

            Text(BSLocalization.text("保存后自动写入本场歌单，可在首页直接查看并在「听」里预习。"))
                .font(BSFont.caption)
                .foregroundStyle(BSColor.Stage.muted)
        }
    }

    private func permitOnlyCard(_ show: ApprovedCatalogShow) -> some View {
        EditShowFormCard(
            title: BSLocalization.text("官方过审批文"),
            icon: "checkmark.seal.fill",
            tint: BSColor.Accent.prepare,
            pillText: BSLocalization.text("文旅核验"),
            pillTint: BSColor.Accent.prepare
        ) {
            let permitLine = [show.approvalSourcePlatform, show.approvalNo]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            if !permitLine.isEmpty {
                Text(permitLine)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.foreground)
            }
            Text(BSLocalization.text("本批次政府双公示原件未附曲目单；保存后可在歌单页手动添加或截图识别。"))
                .font(BSFont.caption)
                .foregroundStyle(BSColor.Stage.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var loadingCard: some View {
        EditShowFormCard(
            title: BSLocalization.text("官方报批歌单"),
            icon: "music.note.list",
            tint: BSColor.Stage.accent
        ) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(BSColor.Stage.accent)
                Text(BSLocalization.text("正在同步官方过审批文与曲目单…"))
                    .font(BSFont.caption)
                    .foregroundStyle(BSColor.Stage.muted)
            }
        }
    }

    @MainActor
    private func refreshIfNeeded() async {
        let local = ApprovedShowCatalogService.cachedOrBundledShow(id: approvalID)
        if let local {
            catalogShow = local
            if !local.setlist.isEmpty { return }
        }
        isLoading = true
        defer { isLoading = false }
        if let loaded = await ApprovedShowCatalogService.live.loadShow(id: approvalID) {
            catalogShow = loaded
        }
    }
}
