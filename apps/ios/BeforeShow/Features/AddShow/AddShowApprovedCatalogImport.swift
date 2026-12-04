import SwiftUI

/// 开场前自有数据平台入口卡片：无需去购票 App 找链接，直接从全国文旅过审演出库选择场次并同步整场报批歌单。
struct AddShowApprovedCatalogImportCard: View {
    let onPick: (ShowDraft) -> Void

    @State private var isPickerPresented = false
    @State private var initialRegion: String? = nil

    private var summary: ApprovedShowCatalogService.Summary {
        ApprovedShowCatalogService.bundledSummary()
    }

    var body: some View {
        EditShowFormCard(
            title: BSLocalization.text("开场前 · 全国过审演出库"),
            icon: "checkmark.seal.fill",
            tint: BSColor.Stage.accent,
            pillText: summary.cityCount > 0
                ? BSLocalization.format("%lld 城 · 官方批文库", summary.cityCount)
                : BSLocalization.text("官方渠道"),
            pillTint: BSColor.Stage.accent
        ) {
            Text(BSLocalization.text("直连全国七大区域政府文旅官网行政许可公示，免复制链接，一键带入排期场馆与官方报批歌单。"))
                .font(BSFont.caption)
                .foregroundStyle(BSColor.Stage.muted)
                .fixedSize(horizontal: false, vertical: true)

            if !summary.regionNames.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(summary.regionNames, id: \.self) { region in
                            Button {
                                initialRegion = region
                                isPickerPresented = true
                            } label: {
                                Text(region)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(BSColor.Stage.foreground)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(BSColor.Stage.surfaceRaised, in: Capsule())
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(BSColor.Stage.border, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Button {
                initialRegion = nil
                isPickerPresented = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 13, weight: .semibold))
                    Text(BSLocalization.text("从全国过审演出库选择"))
                        .font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 4)
                    if summary.showCount > 0 {
                        Text(BSLocalization.format("%lld 场", summary.showCount))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(BSColor.Stage.accent.opacity(0.88))
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(BSColor.Stage.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: BSLayout.minTouchTarget)
                .background(
                    BSColor.Stage.accent.opacity(0.11),
                    in: RoundedRectangle(cornerRadius: BSRadius.md)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BSRadius.md)
                        .strokeBorder(BSColor.Stage.accent.opacity(0.32), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(BSLocalization.text("从开场前全国过审演出库选择"))
        }
        .sheet(isPresented: $isPickerPresented) {
            AddShowApprovedCatalogPicker(initialRegion: initialRegion) { selectedShow in
                ApprovedShowCatalogService.stage(selectedShow)
                isPickerPresented = false
                onPick(selectedShow.draft())
            }
        }
    }
}

struct AddShowApprovedCatalogPicker: View {
    var initialRegion: String? = nil
    let onSelect: (ApprovedCatalogShow) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var shows: [ApprovedCatalogShow] = ApprovedShowCatalogService.bundledShows()
    @State private var selectedRegion: String?
    @State private var selectedCity: String? = nil
    @State private var onlyWithSetlist = false
    @State private var searchText = ""

    init(
        initialRegion: String? = nil,
        onSelect: @escaping (ApprovedCatalogShow) -> Void
    ) {
        self.initialRegion = initialRegion
        self.onSelect = onSelect
        _selectedRegion = State(initialValue: initialRegion)
    }

    private var availableRegions: [String] {
        let present = Set(shows.map(\.region))
        return ApprovedShowCatalogService.regionOrder.filter { present.contains($0) }
    }

    private var availableCities: [String] {
        let scoped = shows.filter { selectedRegion == nil || $0.region == selectedRegion }
        var seen = Set<String>()
        var ordered: [String] = []
        for item in scoped where !item.city.isEmpty && !seen.contains(item.city) {
            seen.insert(item.city)
            ordered.append(item.city)
        }
        return ordered
    }

    private var setlistShowCount: Int {
        shows.filter { !$0.setlist.isEmpty }.count
    }

    private var filteredShows: [ApprovedCatalogShow] {
        let base = ApprovedShowCatalogService.filter(
            shows,
            region: selectedRegion,
            city: selectedCity,
            query: searchText
        )
        return onlyWithSetlist ? base.filter { !$0.setlist.isEmpty } : base
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterHeader

                if filteredShows.isEmpty {
                    emptyView
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredShows) { item in
                                Button {
                                    onSelect(item)
                                } label: {
                                    ApprovedCatalogShowCard(item: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 28)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .background(BSColor.Stage.background.ignoresSafeArea())
            .navigationTitle(BSLocalization.text("全国过审演出库"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                BSChromeToolbarCloseButton { dismiss() }
            }
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: BSLocalization.text("搜歌手、城市、场馆或歌名")
            )
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .task {
            let refreshed = await ApprovedShowCatalogService.live.loadShows()
            if !refreshed.isEmpty {
                shows = refreshed
            }
        }
    }

    private var filterHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if setlistShowCount > 0 {
                        cityChip(
                            title: BSLocalization.format("含报批歌单 %lld", setlistShowCount),
                            isSelected: onlyWithSetlist
                        ) {
                            onlyWithSetlist.toggle()
                        }
                    }

                    filterPill(
                        title: BSLocalization.format("全国 %lld", shows.count),
                        isSelected: selectedRegion == nil
                    ) {
                        selectedRegion = nil
                        selectedCity = nil
                    }

                    ForEach(availableRegions, id: \.self) { region in
                        let count = shows.filter { $0.region == region }.count
                        filterPill(
                            title: "\(region) \(count)",
                            isSelected: selectedRegion == region
                        ) {
                            selectedRegion = region
                            selectedCity = nil
                        }
                    }
                }
                .padding(.horizontal, 16)
            }

            if availableCities.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        cityChip(
                            title: BSLocalization.text("全部城市"),
                            isSelected: selectedCity == nil
                        ) {
                            selectedCity = nil
                        }

                        ForEach(availableCities, id: \.self) { city in
                            cityChip(
                                title: city,
                                isSelected: selectedCity == city
                            ) {
                                selectedCity = city
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .padding(.vertical, 8)
        .background(BSColor.Stage.background)
    }

    private func filterPill(
        title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isSelected ? BSColor.Stage.background : BSColor.Stage.foreground)
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(
                    isSelected ? BSColor.Stage.foreground : BSColor.Stage.surfaceRaised,
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(BSColor.Stage.border, lineWidth: isSelected ? 0 : 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func cityChip(
        title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isSelected ? BSColor.Stage.accent : BSColor.Stage.muted)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    isSelected ? BSColor.Stage.accent.opacity(0.14) : Color.white.opacity(0.04),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isSelected ? BSColor.Stage.accent.opacity(0.38) : BSColor.Stage.border,
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
    }

    private var emptyView: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(BSColor.Stage.dim)
            Text(BSLocalization.text("没有找到匹配的过审演出"))
                .font(.subheadline)
                .foregroundStyle(BSColor.Stage.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(BSSpacing.xl)
    }
}

private struct ApprovedCatalogShowCard: View {
    let item: ApprovedCatalogShow

    private var dateSummary: String {
        let startPart: String
        if let startTime = item.startTime, !startTime.isEmpty {
            startPart = "\(item.date) \(startTime)"
        } else {
            startPart = item.date
        }
        if let endDate = item.endDate, !endDate.isEmpty, endDate != item.date {
            return "\(startPart) – \(endDate)"
        }
        return startPart
    }

    private var previewSongs: [ApprovedCatalogShow.SetlistSong] {
        let added = item.setlist.filter { $0.isNewlyAdded == true }
        let regular = item.setlist.filter { $0.isNewlyAdded != true }
        return Array((added + regular).prefix(4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(item.isAmendment ? (item.amendmentSummary ?? BSLocalization.text("批文变更")) : BSLocalization.text("准予许可"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(item.isAmendment ? BSColor.Stage.accent : BSColor.Accent.prepare)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        (item.isAmendment ? BSColor.Stage.accent : BSColor.Accent.prepare).opacity(0.13),
                        in: Capsule()
                    )

                Spacer(minLength: 4)

                if !item.setlist.isEmpty {
                    Text(BSLocalization.format("共 %lld 首报批歌单", item.setlist.count))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(BSColor.Stage.muted)
                } else {
                    Text(BSLocalization.text("政务许可公示"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(BSColor.Stage.dim)
                }
            }

            HStack(alignment: .top, spacing: 12) {
                ShowCoverImageView(
                    urlString: item.resolvedCoverImageURL,
                    aspectRatio: 3.0 / 4.0,
                    contentMode: .fill,
                    cornerRadius: 8
                )
                .frame(width: 54, height: 72)

                VStack(alignment: .leading, spacing: 5) {
                    Text(item.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(BSColor.Stage.foreground)
                        .multilineTextAlignment(.leading)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(dateSummary)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BSColor.Stage.foreground.opacity(0.88))
                        Text([item.region, item.city, item.venueName].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.system(size: 12))
                            .foregroundStyle(BSColor.Stage.muted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !previewSongs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(previewSongs.enumerated()), id: \.offset) { _, song in
                            let isNew = song.isNewlyAdded == true
                            Text("《\(song.title)》\(isNew ? " +" : "")")
                                .font(.system(size: 11.5, weight: isNew ? .semibold : .regular))
                                .foregroundStyle(isNew ? BSColor.Stage.accent : BSColor.Stage.muted)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    isNew ? BSColor.Stage.accent.opacity(0.12) : Color.white.opacity(0.045),
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                        }
                    }
                }
            }

            HStack {
                Text([item.approvalSourcePlatform, item.approvalNo].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(BSColor.Stage.dim)
                    .lineLimit(1)
                Spacer(minLength: 8)
                HStack(spacing: 3) {
                    Text(BSLocalization.text("导入现场"))
                    Image(systemName: "plus.circle.fill")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(BSColor.Stage.accent)
            }
        }
        .padding(15)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(BSColor.Stage.border, lineWidth: 1)
        )
    }
}
