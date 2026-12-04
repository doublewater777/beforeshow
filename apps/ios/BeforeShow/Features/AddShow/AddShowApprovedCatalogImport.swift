import Observation
import SwiftUI
import UIKit

// MARK: - Unified Add Show Catalog State & Inline Feed

@MainActor
@Observable
final class AddShowCatalogController {
    private(set) var shows: [ApprovedCatalogShow]
    private(set) var basePortraits: [String: String]
    var selectedCity: String?
    var onlyWithSetlist = false

    let location = UserCityLocationController()
    let avatarStore: CatalogArtistAvatarStore

    @ObservationIgnored private var hasLoadedRemote = false

    init(
        shows: [ApprovedCatalogShow] = ApprovedShowCatalogService.cachedOrBundledShows(),
        avatarStore: CatalogArtistAvatarStore = CatalogArtistAvatarStore()
    ) {
        self.shows = shows
        self.basePortraits = ApprovedCatalogArtwork.portraits(in: shows)
        self.avatarStore = avatarStore
    }

    var locationMatch: ApprovedShowCatalogLocationMatcher.MatchResult? {
        guard let place = location.locatedPlace else { return nil }
        return ApprovedShowCatalogLocationMatcher.match(place, in: shows)
    }

    var mergedPortraits: [String: String] {
        avatarStore.mergedPortraits(with: basePortraits)
    }

    func loadIfNeeded() async {
        location.refreshIfAuthorized()
        guard !hasLoadedRemote else { return }
        hasLoadedRemote = true
        let refreshed = await ApprovedShowCatalogService.live.loadShows()
        guard !refreshed.isEmpty else { return }
        shows = refreshed
        basePortraits = ApprovedCatalogArtwork.portraits(in: refreshed)
    }

    func makeSelectionDraft(for item: ApprovedCatalogShow, artwork: ApprovedCatalogArtwork) -> ShowDraft {
        var selection = item
        if selection.artistAvatarURL == nil {
            selection.artistAvatarURL = artwork.primaryPortrait
        }
        var avatars = selection.artistAvatars ?? [:]
        for artistName in artwork.names {
            if avatars[artistName] == nil, let url = artwork.portrait(for: artistName) {
                avatars[artistName] = url
            }
        }
        if !avatars.isEmpty {
            selection.artistAvatars = avatars
        }
        ApprovedShowCatalogService.stage(selection)
        var draft = selection.draft()
        avatarStore.applyResolvedIdentities(to: &draft)
        return draft
    }
}

struct AddShowCatalogSectionView: View {
    @Bindable var catalog: AddShowCatalogController
    let searchQuery: String
    let isDisabled: Bool
    let onSelectDraft: (ShowDraft) -> Void
    let onManual: () -> Void
    let onOpenGuide: () -> Void

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredShows: [ApprovedCatalogShow] {
        ApprovedShowCatalogService.filter(
            catalog.shows,
            region: nil,
            city: catalog.selectedCity,
            query: trimmedQuery
        )
        .filter { !catalog.onlyWithSetlist || !$0.setlist.isEmpty }
    }

    private var shouldShowNearbySplit: Bool {
        catalog.selectedCity == nil && trimmedQuery.isEmpty
    }

    var body: some View {
        let results = filteredShows
        let portraits = catalog.mergedPortraits
        let match = catalog.locationMatch
        let sectioned = shouldShowNearbySplit
            ? ApprovedShowCatalogLocationMatcher.section(results, near: match)
            : ApprovedShowCatalogLocationMatcher.SectionedCatalog(
                nearbyTitle: nil,
                nearbyShows: [],
                otherShows: results
            )

        VStack(alignment: .leading, spacing: BSSpacing.compact) {
            filterRow(locationMatch: match)

            if results.isEmpty {
                emptyStateCard
            } else if !sectioned.nearbyShows.isEmpty, let nearbyTitle = sectioned.nearbyTitle {
                LazyVStack(alignment: .leading, spacing: BSSpacing.sm) {
                    sectionHeader(
                        title: nearbyHeaderTitle(for: nearbyTitle, match: match),
                        systemImage: "location.fill",
                        count: sectioned.nearbyShows.count
                    )
                    ForEach(sectioned.nearbyShows) { item in
                        showRow(item, portraits: portraits)
                    }

                    if !sectioned.otherShows.isEmpty {
                        sectionHeader(
                            title: BSLocalization.text("更多城市"),
                            systemImage: nil,
                            count: nil
                        )
                        .padding(.top, BSSpacing.sm)
                        ForEach(sectioned.otherShows) { item in
                            showRow(item, portraits: portraits)
                        }
                    }
                }
            } else {
                LazyVStack(alignment: .leading, spacing: BSSpacing.sm) {
                    ForEach(results) { item in
                        showRow(item, portraits: portraits)
                    }
                }
            }
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.55 : 1)
        .task {
            await catalog.loadIfNeeded()
        }
    }

    private func showRow(_ item: ApprovedCatalogShow, portraits: [String: String]) -> some View {
        let artwork = ApprovedCatalogArtwork(item: item, portraits: portraits)
        return Button {
            dismissKeyboard()
            onSelectDraft(catalog.makeSelectionDraft(for: item, artwork: artwork))
        } label: {
            ApprovedCatalogShowCard(item: item, artwork: artwork)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addShow.catalog.\(item.id)")
        .onAppear {
            catalog.avatarStore.resolveIfNeeded(for: item, knownPortraits: catalog.basePortraits)
        }
    }

    private func nearbyHeaderTitle(
        for nearbyTitle: String,
        match: ApprovedShowCatalogLocationMatcher.MatchResult?
    ) -> String {
        if case .region = match {
            return BSLocalization.format("%@附近", nearbyTitle)
        }
        return nearbyTitle
    }

    private func sectionHeader(title: String, systemImage: String?, count: Int?) -> some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.accent)
            }
            Text(title)
                .font(BSFont.caption.weight(.semibold))
                .foregroundStyle(BSColor.Stage.muted)
            Spacer(minLength: 8)
            if let count {
                Text(BSLocalization.format("%lld 场", count))
                    .font(BSFont.caption)
                    .foregroundStyle(BSColor.Stage.dim)
            }
        }
        .padding(.top, 2)
    }

    private func filterRow(locationMatch: ApprovedShowCatalogLocationMatcher.MatchResult?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BSSpacing.xs) {
                locationChip(locationMatch: locationMatch)
                cityMenuChip(locationMatch: locationMatch)
                setlistChip
            }
        }
    }

    @ViewBuilder
    private func locationChip(locationMatch: ApprovedShowCatalogLocationMatcher.MatchResult?) -> some View {
        let isCityFilterActive = locationMatch?.matchedCity != nil && catalog.selectedCity == locationMatch?.matchedCity
        Button {
            handleLocationChipTap(locationMatch: locationMatch)
        } label: {
            HStack(spacing: 5) {
                if catalog.location.isLocating {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(BSColor.Stage.foreground)
                    Text(BSLocalization.text("定位中"))
                } else {
                    Image(systemName: locationChipIcon(locationMatch: locationMatch))
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(locationChipTitle(locationMatch: locationMatch))
                }
            }
            .modifier(CatalogFilterChipChrome(isActive: isCityFilterActive))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addShow.catalog.location")
    }

    private func locationChipIcon(locationMatch: ApprovedShowCatalogLocationMatcher.MatchResult?) -> String {
        switch catalog.location.status {
        case .denied:
            return "location.slash"
        case .located:
            return locationMatch?.matchedCity != nil || locationMatch?.matchedRegion != nil ? "location.fill" : "location"
        case .idle, .locating, .unavailable:
            return "location"
        }
    }

    private func locationChipTitle(locationMatch: ApprovedShowCatalogLocationMatcher.MatchResult?) -> String {
        switch catalog.location.status {
        case .denied:
            return BSLocalization.text("开启定位")
        case .located:
            return locationMatch?.displayLabel ?? BSLocalization.text("定位")
        case .unavailable:
            return BSLocalization.text("重新定位")
        case .idle, .locating:
            return BSLocalization.text("定位")
        }
    }

    private func handleLocationChipTap(locationMatch: ApprovedShowCatalogLocationMatcher.MatchResult?) {
        switch catalog.location.status {
        case .denied:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .located:
            if let matchedCity = locationMatch?.matchedCity {
                catalog.selectedCity = (catalog.selectedCity == matchedCity) ? nil : matchedCity
            } else {
                catalog.selectedCity = nil
                catalog.location.requestAndLocate()
            }
        case .idle, .unavailable:
            catalog.location.requestAndLocate()
        case .locating:
            break
        }
    }

    private func cityMenuChip(locationMatch: ApprovedShowCatalogLocationMatcher.MatchResult?) -> some View {
        let isActive = catalog.selectedCity != nil
        return Menu {
            Button(BSLocalization.text("全部城市")) {
                catalog.selectedCity = nil
            }
            if let matchedCity = locationMatch?.matchedCity {
                Button {
                    catalog.selectedCity = matchedCity
                } label: {
                    Label(matchedCity, systemImage: "location.fill")
                }
            }
            Divider()
            ForEach(ApprovedShowCatalogService.regionOrder, id: \.self) { region in
                let cities = Array(Set(catalog.shows.filter { $0.region == region }.map(\.city).filter { !$0.isEmpty }))
                    .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                if !cities.isEmpty {
                    Menu(region) {
                        ForEach(cities, id: \.self) { city in
                            Button(city) { catalog.selectedCity = city }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(catalog.selectedCity ?? BSLocalization.text("全部城市"))
                Image(systemName: "chevron.down")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .modifier(CatalogFilterChipChrome(isActive: isActive))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addShow.catalog.cityMenu")
    }

    private var setlistChip: some View {
        Button {
            catalog.onlyWithSetlist.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: catalog.onlyWithSetlist ? "checkmark" : "music.note.list")
                    .font(.system(size: 11.5, weight: .semibold))
                Text(BSLocalization.text("含歌单"))
            }
            .modifier(CatalogFilterChipChrome(isActive: catalog.onlyWithSetlist))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(catalog.onlyWithSetlist ? .isSelected : [])
        .accessibilityIdentifier("addShow.catalog.setlistFilter")
    }

    private var emptyStateCard: some View {
        VStack(spacing: BSSpacing.compact) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(BSColor.Stage.muted)
            Text(BSLocalization.text("没有找到匹配的演出"))
                .font(BSFont.body.weight(.medium))
                .foregroundStyle(BSColor.Stage.foreground)
            HStack(spacing: BSSpacing.compact) {
                Button(action: onManual) {
                    Text(BSLocalization.text("手动填写"))
                        .modifier(CatalogFilterChipChrome(isActive: true))
                }
                .buttonStyle(.plain)
                Button(action: onOpenGuide) {
                    Text(BSLocalization.text("去购票平台找"))
                        .modifier(CatalogFilterChipChrome(isActive: false))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, BSSpacing.md)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: BSRadius.lg))
        .overlay(RoundedRectangle(cornerRadius: BSRadius.lg).strokeBorder(BSColor.Stage.border, lineWidth: 1))
    }
}

private struct CatalogFilterChipChrome: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .font(BSFont.caption.weight(.semibold))
            .foregroundStyle(isActive ? BSColor.Stage.background : BSColor.Stage.foreground)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                isActive ? BSColor.Stage.foreground : BSColor.Stage.surface,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(isActive ? Color.clear : BSColor.Stage.border, lineWidth: 1)
            )
            .contentShape(Capsule())
    }
}

// MARK: - Catalog Thumbnail Artwork Policy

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
        var credits: [(String, String)] = []
        for show in shows {
            if let avatars = show.artistAvatars {
                for (name, rawURL) in avatars {
                    guard let url = validURL(rawURL) else { continue }
                    let key = ArtistNameMatching.normalized(name)
                    if !key.isEmpty { credits.append((key, url)) }
                }
            }
            if let name = show.artists.first, let url = validURL(show.artistAvatarURL) {
                let key = ArtistNameMatching.normalized(name)
                if !key.isEmpty { credits.append((key, url)) }
            }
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

    func portrait(for artistName: String) -> String? {
        Self.validURL(item.avatarURL(forArtist: artistName))
            ?? portraits[ArtistNameMatching.normalized(artistName)]
    }

    var primaryPortrait: String? {
        Self.validURL(item.artistAvatarURL) ?? names.first.flatMap { portrait(for: $0) }
    }

    @MainActor var thumbnail: Thumbnail {
        if ShowFlavor.inferred(name: item.name, venue: item.venueName) == .festival {
            return ShowArtworkPolicy.posterURL(item.coverImageURL).map { .photo($0.absoluteString) } ?? .event
        }
        let artists = names
        if artists.count < 2, ShowArtworkPolicy.isDoubleBill(item.name) { return .event }
        if artists.count == 1, let primaryPortrait { return .photo(primaryPortrait) }
        if artists.count == 2,
           let first = portrait(for: artists[0]) ?? primaryPortrait,
           let second = portrait(for: artists[1]),
           first != second {
            return .pair(first, second)
        }
        return .lineup(artists)
    }
}

private struct ApprovedCatalogShowCard: View {
    let item: ApprovedCatalogShow
    let artwork: ApprovedCatalogArtwork

    private var place: String {
        [item.city, item.venueName].filter { !$0.isEmpty }.joined(separator: " · ")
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
                        .lineLimit(1)
                }
                Text(item.dateSummary)
                    .font(BSFont.caption.weight(.medium))
                    .foregroundStyle(BSColor.Stage.foreground)
                if !place.isEmpty {
                    Text(place)
                        .font(BSFont.caption)
                        .foregroundStyle(BSColor.Stage.muted)
                        .lineLimit(1)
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
        .overlay(
            RoundedRectangle(cornerRadius: BSRadius.md)
                .strokeBorder(BSColor.Stage.border.opacity(0.6), lineWidth: 0.75)
        )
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
        ShowCoverImageView(
            urlString: url,
            aspectRatio: 1,
            contentMode: .fill,
            alignment: .top,
            enforcesAspectRatio: false,
            cornerRadius: 0
        )
        .frame(width: width, height: 60)
        .clipped()
    }
}
