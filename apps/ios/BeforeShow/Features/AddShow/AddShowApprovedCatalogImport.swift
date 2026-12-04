import SwiftUI

struct AddShowApprovedCatalogImportCard: View {
    let onPick: (ShowDraft) -> Void

    @State private var isPickerPresented = false

    var body: some View {
        Button {
            isPickerPresented = true
        } label: {
            HStack(spacing: BSSpacing.compact) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(BSLocalization.text("从演出库选择"))
                        .font(BSFont.body.weight(.semibold))
                        .foregroundStyle(BSColor.Stage.foreground)
                    Text(BSLocalization.text("按艺人、城市或场馆找演出"))
                        .font(BSFont.caption)
                        .foregroundStyle(BSColor.Stage.muted)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.muted)
            }
            .padding(BSSpacing.md)
            .frame(minHeight: BSLayout.minTouchTarget)
            .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: BSRadius.lg))
            .overlay(RoundedRectangle(cornerRadius: BSRadius.lg).strokeBorder(BSColor.Stage.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addShow.openCatalog")
        .sheet(isPresented: $isPickerPresented) {
            AddShowApprovedCatalogPicker { selectedShow in
                ApprovedShowCatalogService.stage(selectedShow)
                isPickerPresented = false
                onPick(selectedShow.draft())
            }
        }
    }
}

struct AddShowApprovedCatalogPicker: View {
    let onSelect: (ApprovedCatalogShow) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var shows = ApprovedShowCatalogService.cachedOrBundledShows()
    @State private var selectedCity: String?
    @State private var onlyWithSetlist = false
    @State private var searchText = ""

    var body: some View {
        let results = ApprovedShowCatalogService.filter(shows, region: nil, city: selectedCity, query: searchText)
            .filter { !onlyWithSetlist || !$0.setlist.isEmpty }
        let portraits = ApprovedCatalogArtwork.portraits(in: shows)
        NavigationStack {
            VStack(spacing: 0) {
                filters
                if results.isEmpty {
                    ContentUnavailableView(
                        BSLocalization.text("没有找到匹配的演出"),
                        systemImage: "magnifyingglass"
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: BSSpacing.sm) {
                            ForEach(results) { item in
                                let artwork = ApprovedCatalogArtwork(item: item, portraits: portraits)
                                Button {
                                    var selection = item
                                    if selection.artistAvatarURL == nil {
                                        selection.artistAvatarURL = artwork.primaryPortrait
                                    }
                                    onSelect(selection)
                                } label: {
                                    ApprovedCatalogShowCard(item: item, artwork: artwork)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("addShow.catalog.\(item.id)")
                            }
                        }
                        .padding(.horizontal, BSSpacing.md)
                        .padding(.vertical, BSSpacing.sm)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .background(BSColor.Stage.background.ignoresSafeArea())
            .navigationTitle(BSLocalization.text("演出库"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { BSChromeToolbarCloseButton { dismiss() } }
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
            if !refreshed.isEmpty { shows = refreshed }
        }
    }

    private var filters: some View {
        HStack {
            Menu {
                Button(BSLocalization.text("全部城市")) { selectedCity = nil }
                ForEach(ApprovedShowCatalogService.regionOrder, id: \.self) { region in
                    let cities = Array(Set(shows.filter { $0.region == region }.map(\.city).filter { !$0.isEmpty }))
                        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                    if !cities.isEmpty {
                        Menu(region) {
                            ForEach(cities, id: \.self) { city in
                                Button(city) { selectedCity = city }
                            }
                        }
                    }
                }
            } label: {
                Label(selectedCity ?? BSLocalization.text("全部城市"), systemImage: "chevron.down")
            }
            Button {
                onlyWithSetlist.toggle()
            } label: {
                Label(BSLocalization.text("含歌单"), systemImage: onlyWithSetlist ? "checkmark" : "music.note.list")
            }
            .accessibilityAddTraits(onlyWithSetlist ? .isSelected : [])
            Spacer()
        }
        .font(BSFont.caption.weight(.semibold))
        .buttonStyle(BorderedButtonStyle())
        .tint(BSColor.Stage.foreground)
        .padding(.horizontal, BSSpacing.md)
        .padding(.vertical, BSSpacing.xs)
    }
}

struct ApprovedCatalogArtwork {
    enum Thumbnail: Equatable {
        case photo(String)
        case pair(String, String)
        case lineup([String])
        case event
    }

    let item: ApprovedCatalogShow
    let portraits: [String: String]

    static func portraits(in shows: [ApprovedCatalogShow]) -> [String: String] {
        let credits = shows.compactMap { show -> (String, String)? in
            guard let name = show.artists.first, let url = validURL(show.artistAvatarURL) else { return nil }
            let key = ArtistNameMatching.normalized(name)
            return key.isEmpty ? nil : (key, url)
        }
        return Dictionary(grouping: credits, by: { $0.0 }).compactMapValues { occurrences in
            let urls = Set(occurrences.map { $0.1 })
            return urls.count == 1 ? urls.first : nil
        }
    }

    private static func validURL(_ raw: String?) -> String? {
        guard let raw, let url = URL(string: raw), ["https", "http"].contains(url.scheme ?? "") else { return nil }
        return url.absoluteString
    }

    var names: [String] {
        var seen = Set<String>()
        return item.artists.filter { name in
            let key = ArtistNameMatching.normalized(name)
            return !key.isEmpty && seen.insert(key).inserted
        }
    }

    var primaryPortrait: String? {
        Self.validURL(item.artistAvatarURL) ?? names.first.flatMap { portraits[ArtistNameMatching.normalized($0)] }
    }

    @MainActor var thumbnail: Thumbnail {
        if ShowFlavor.inferred(name: item.name, venue: item.venueName) == .festival {
            return ShowArtworkPolicy.posterURL(item.coverImageURL).map { .photo($0.absoluteString) } ?? .event
        }
        let artists = names
        if artists.count < 2, ShowArtworkPolicy.isDoubleBill(item.name) { return .event }
        if artists.count == 1, let primaryPortrait { return .photo(primaryPortrait) }
        if artists.count == 2, let primaryPortrait,
           let second = portraits[ArtistNameMatching.normalized(artists[1])], primaryPortrait != second {
            return .pair(primaryPortrait, second)
        }
        return .lineup(artists)
    }
}

private struct ApprovedCatalogShowCard: View {
    let item: ApprovedCatalogShow
    let artwork: ApprovedCatalogArtwork

    private var place: String {
        [item.city, item.venueName ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        let thumbnailKind = artwork.thumbnail
        HStack(spacing: BSSpacing.compact) {
            thumbnail(thumbnailKind)
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: BSRadius.sm))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(BSFont.body.weight(.semibold))
                    .foregroundStyle(BSColor.Stage.foreground)
                    .lineLimit(2)
                if let credit = missingArtistCredit(for: thumbnailKind) {
                    Text(credit)
                        .font(BSFont.caption)
                        .foregroundStyle(BSColor.Stage.muted)
                        .lineLimit(2)
                }
                Text(item.dateSummary)
                    .font(BSFont.caption.weight(.medium))
                    .foregroundStyle(BSColor.Stage.foreground)
                if !place.isEmpty {
                    Text(place)
                        .font(BSFont.caption)
                        .foregroundStyle(BSColor.Stage.muted)
                        .lineLimit(2)
                }
                if !item.setlist.isEmpty {
                    Label(BSLocalization.text("含歌单"), systemImage: "music.note.list")
                        .font(BSFont.caption)
                        .foregroundStyle(BSColor.Stage.muted)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(BSColor.Stage.muted)
        }
        .padding(BSSpacing.compact)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: BSRadius.md))
        .contentShape(Rectangle())
    }

    private func missingArtistCredit(for kind: ApprovedCatalogArtwork.Thumbnail) -> String? {
        if case .event = kind { return nil }
        if ShowFlavor.inferred(name: item.name, venue: item.venueName) == .festival { return nil }
        let title = ArtistNameMatching.normalized(item.name)
        let names = artwork.names.filter { !title.contains(ArtistNameMatching.normalized($0)) }
        return names.isEmpty ? nil : names.prefix(2).joined(separator: " · ")
    }

    @ViewBuilder private func thumbnail(_ kind: ApprovedCatalogArtwork.Thumbnail) -> some View {
        switch kind {
        case let .photo(url):
            photo(url, width: 60)
        case let .pair(first, second):
            HStack(spacing: 1) {
                photo(first, width: 29.5)
                photo(second, width: 29.5)
            }
        case .event:
            ShowCoverPlaceholderView(reason: .noCover)
        case let .lineup(names):
            Image(systemName: names.count > 1 ? "person.2.fill" : "music.mic")
                .font(.title3.weight(.medium))
                .foregroundStyle(BSColor.Stage.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(BSColor.Stage.surfaceRaised)
        }
    }

    private func photo(_ url: String, width: CGFloat) -> some View {
        ShowCoverImageView(urlString: url, aspectRatio: 1, contentMode: .fill,
                           alignment: .top, enforcesAspectRatio: false, cornerRadius: 0)
            .frame(width: width, height: 60)
            .clipped()
    }
}
