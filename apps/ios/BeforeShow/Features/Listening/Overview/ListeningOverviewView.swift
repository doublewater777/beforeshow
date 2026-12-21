import SwiftUI

enum ListeningOverviewSheet: Identifiable {
    case artist(String)
    case editShow

    var id: String {
        switch self {
        case let .artist(id): "artist-\(id)"
        case .editShow: "edit-show"
        }
    }
}

struct ListeningOverviewView: View {
    @Bindable var room: ListeningRoomCoordinator
    let show: Show
    let onOpenSheet: (ListeningOverviewSheet) -> Void
    let onMatchArtist: (ListeningBrowseArtist) -> Void
    let onOpenPick: (ListeningDisc?) -> Void
    var onAddArtist: (() -> Void)? = nil
    /// Stays put across tab and Watch switches; changes when the user stops on another album in the feed.
    @Binding var pickPreview: ListeningDisc?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        GeometryReader { proxy in
            if BSWideLayout.isWide(width: proxy.size.width, sizeClass: horizontalSizeClass) {
                // iPad：左栏阵容海报，右栏挑唱片与歌单，各自滚动。
                HStack(alignment: .top, spacing: 0) {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            headerSpacer
                            ListeningLineupPoster(room: room, show: show, onArtist: openArtist)
                        }
                        .padding(.bottom, BSSpacing.xl)
                    }
                    .frame(width: BSWideLayout.leadingColumnWidth(for: proxy.size.width))
                    // 海报背景在栏边渐隐，避免一条硬边。
                    .mask(
                        LinearGradient(
                            stops: [.init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: BSSpacing.xl) {
                            headerSpacer
                            rackContent
                        }
                        .padding(.bottom, 96)
                    }
                }
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: BSSpacing.xl) {
                        headerSpacer
                        ListeningLineupPoster(room: room, show: show, onArtist: openArtist)
                        rackContent
                    }
                    .padding(.bottom, 96)
                }
            }
        }
        .onChange(of: room.pickCandidates().map(\.id), initial: true) { _, ids in
            if ListeningPickCardPolicy.needsNewDraw(current: pickPreview, candidateIDs: ids) { pickPreview = drawPreview() }
        }
        .onChange(of: room.pickCatalogProgress, initial: true) { room.loadNextPickCatalog() }
    }

    private var headerSpacer: some View {
        Color.clear.frame(height: BSLayout.minTouchTarget + BSLayout.pageHeaderTopPadding)
    }

    @ViewBuilder
    private var rackContent: some View {
        if room.showsRack {
            pickSection
            playlistSection
            ArtistRecommendationSectionView(show: show)
        } else {
            ListeningOverviewStatus(room: room, onMatchArtist: onMatchArtist, onAddArtist: onAddArtist)
                .padding(.horizontal, BSSpacing.roomy)
            ArtistRecommendationSectionView(show: show)
        }
    }

    private func openArtist(_ artist: ListeningBrowseArtist) {
        artist.isConnected ? onOpenSheet(.artist(artist.id)) : onMatchArtist(artist)
    }

    private func drawPreview() -> ListeningDisc? {
        ListeningDiscPickPolicy.pick(showID: show.id, scopeKey: ListeningDiscPickPolicy.showScopeKey,
                                     candidates: room.pickCandidates(),
                                     lineupNames: show.artistNames)
    }

    @ViewBuilder
    private var pickSection: some View {
        let count = room.pickCandidates().count
        let state = room.pickCardState
        if state != .hidden {
            VStack(alignment: .leading, spacing: BSSpacing.md) {
                sectionHeader(ListeningCopy.text("帮我挑一张"),
                              trailing: count > 0 ? ListeningCopy.format("%d 张唱片", count) : nil)
                Button { openPick(state) } label: {
                    ListeningPickEntryCard(
                        disc: state == .ready ? pickPreview : nil, show: show, state: state,
                        artistToConnect: state == .needsArtist ? room.pickArtistToConnect?.name : nil
                    )
                }
                .buttonStyle(.plain)
                .disabled(state == .loading)
                .accessibilityIdentifier("listening.overview.pick")
            }
            .padding(.horizontal, BSSpacing.roomy)
            // The shelf can fill in without the candidate list changing under this view; draw when the card shows empty.
            .onAppear {
                if pickPreview == nil { pickPreview = drawPreview() }
                if room.pickCandidates().isEmpty { room.loadNextPickCatalog() }
            }
            .onChange(of: count) { if pickPreview == nil { pickPreview = drawPreview() } }
        }
    }

    private func openPick(_ state: ListeningPickCardState) {
        switch state {
        case .failed: room.retryPickCatalogs()
        case .needsArtist: if let artist = room.pickArtistToConnect { onMatchArtist(artist) }
        case .ready, .loading, .hidden: onOpenPick(pickPreview)
        }
    }

    @ViewBuilder
    private var playlistSection: some View {
        if !room.compilationDiscs.isEmpty {
            VStack(alignment: .leading, spacing: BSSpacing.md) {
                sectionHeader(ListeningCopy.text("本场歌单"), trailing: nil)
                    .padding(.horizontal, BSSpacing.roomy)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: BSSpacing.sm) {
                        ForEach(room.compilationDiscs) { disc in
                            Button { room.browser.open(disc) } label: {
                                ListeningPlaylistTile(disc: disc, show: show, isCurrent: room.isOnDeckAndPlaying(disc))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("listening.overview.playlist.\(disc.id)")
                        }
                    }
                    .padding(.horizontal, BSSpacing.roomy)
                }
            }
        }
    }

    private func sectionHeader(_ title: String, trailing: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(ListeningOverviewStyle.sectionTitle)
            Spacer()
            if let trailing {
                Text(trailing).font(BSListeningTokens.caption).foregroundStyle(BSColor.Stage.muted)
            }
        }
    }
}

private struct ListeningPickEntryCard: View {
    let disc: ListeningDisc?
    let show: Show
    let state: ListeningPickCardState
    /// Shown instead of an album while no lineup artist is matched.
    let artistToConnect: String?

    var body: some View {
        HStack(spacing: BSSpacing.md) {
            Group {
                if let disc { ListeningDiscCover(disc: disc, show: show) } else { BSColor.Stage.surfaceRaised }
            }
            .frame(width: ListeningOverviewStyle.pickCover, height: ListeningOverviewStyle.pickCover)
            .overlay {
                if state == .loading {
                    ProgressView().tint(BSColor.Stage.muted)
                } else if artistToConnect != nil {
                    Image(systemName: "link.badge.plus")
                        .font(ListeningOverviewStyle.headerTitle)
                        .foregroundStyle(BSColor.Stage.muted)
                }
            }
            VStack(alignment: .leading, spacing: BSSpacing.xs) {
                if let artistToConnect {
                    Text(artistToConnect)
                        .font(ListeningOverviewStyle.caps(12)).tracking(2).textCase(.uppercase)
                        .foregroundStyle(BSColor.Stage.accent)
                        .lineLimit(1)
                    Text(BSLocalization.text("连接艺人")).font(ListeningOverviewStyle.serif(26)).lineLimit(1)
                    Text(BSLocalization.text("尚未匹配 Apple Music 艺人"))
                        .font(BSListeningTokens.caption).foregroundStyle(BSColor.Stage.muted)
                } else if let disc {
                    Text(disc.displayArtistName(for: show))
                        .font(ListeningOverviewStyle.caps(12)).tracking(2).textCase(.uppercase)
                        .foregroundStyle(BSColor.Stage.accent)
                    Text(disc.title).font(ListeningOverviewStyle.serif(26)).lineLimit(1)
                    Text(ListeningCopy.format("%d 首", disc.tracks.count))
                        .font(BSListeningTokens.caption).foregroundStyle(BSColor.Stage.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: state == .failed ? "arrow.clockwise" : artistToConnect != nil ? "link" : "chevron.up")
                .font(ListeningOverviewStyle.headerTitle)
                .opacity(state == .loading ? 0.4 : 1)
                .frame(width: BSLayout.minTouchTarget, height: BSLayout.minTouchTarget)
                .background(Circle().fill(ListeningOverviewStyle.buttonFill))
        }
        .padding(BSSpacing.md)
        .background(RoundedRectangle(cornerRadius: BSRadius.lg, style: .continuous).fill(ListeningOverviewStyle.cardFill))
        .contentShape(Rectangle())
    }
}

private struct ListeningPlaylistTile: View {
    let disc: ListeningDisc
    let show: Show
    let isCurrent: Bool

    var body: some View {
        let size = ListeningOverviewStyle.playlistTile.width
        VStack(alignment: .leading, spacing: BSSpacing.xs) {
            ListeningDiscCover(disc: disc, show: show)
                .frame(width: size, height: size)
                .overlay(alignment: .topTrailing) {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .font(ListeningOverviewStyle.badgeGlyph)
                            .symbolEffect(.variableColor.iterative)
                            .foregroundStyle(BSColor.Stage.background)
                            .frame(width: ListeningOverviewStyle.badge, height: ListeningOverviewStyle.badge)
                            .background(Circle().fill(BSColor.Stage.foreground))
                            .padding(BSSpacing.xs)
                    }
                }
            Text(ListeningCopy.format("%d 首", disc.tracks.count))
                .font(BSListeningTokens.caption)
                .foregroundStyle(BSColor.Stage.muted)
        }
        .frame(width: size, alignment: .leading)
    }
}
