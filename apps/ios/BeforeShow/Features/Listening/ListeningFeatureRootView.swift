import Combine
import SwiftUI
import SwiftData

@MainActor
enum ListeningChromeBootstrapper {
    static func prepareRoomForCurrentShow(_ room: ListeningRoomCoordinator, show: Show) {
        guard room.show?.id != show.id else { return }
        if room.show != nil {
            ListeningRoomSessionStore.shared.unpublishChrome()
            room.discardLoadedDiscState(publishWidget: false)
        }
        room.prepareForDisplay(show: show)
        room.stageDefaultTrackIfNeeded()
        ListeningRoomSessionStore.shared.adopt(room)
        room.syncWidgetListeningState()
        if room.hasLoadedDisc {
            ListeningRoomSessionStore.shared.publishChrome(room)
        }
    }

    static func prepare(
        show: Show?,
        context: ModelContext,
        catalogService: any ListeningMusicCatalogServicing = MusicKitListeningCatalogService(),
        artistSearchService: any ArtistSearchServicing = AppleMusicArtistSearchService(),
        playbackFactory: @escaping @MainActor (ListeningPlaybackSource) -> any ListeningPlaybackServicing = {
            $0 == .fullCatalog ? MusicKitListeningPlaybackService() : PreviewListeningPlaybackService()
        }
    ) async -> ListeningRoomCoordinator? {
        let session = ListeningRoomSessionStore.shared
        guard let show else {
            session.clear(stoppingTransport: true)
            return nil
        }

        // A loaded disc is scoped to the Current Show that hydrated it. If Current
        // changes while another tab is visible, do not let the old compact player or
        // transport leak into the new show. Clearing the persisted loaded-disc state
        // also prevents a newly-created coordinator from restoring that stale disc.
        if let cached = session.room,
           let cachedShowID = cached.show?.id,
           cachedShowID != show.id {
            cached.discardLoadedDiscState(publishWidget: false)
            session.clear(stoppingTransport: false)
            WidgetListeningStore.publishCurrentShow(showID: show.id, showName: show.name, generatedAt: Date())
        }

        let room: ListeningRoomCoordinator
        let createdCandidate: Bool
        if let cached = session.room {
            room = cached
            createdCandidate = false
        } else {
            room = ListeningRoomCoordinator(
                context: context,
                catalogService: catalogService,
                artistSearchService: artistSearchService,
                playbackFactory: playbackFactory
            )
            createdCandidate = true
        }

        // Root bootstrap exists only to restore chrome for a persisted disc. A fresh
        // coordinator with no restored disc must not trigger artist matching, Music
        // access, or catalog IO before the user actually enters Listen.
        guard room.hasLoadedDisc, room.track != nil else {
            session.unpublishChrome()
            return nil
        }

        // Publish a restored-disc candidate before suspension so Listen can adopt this
        // exact coordinator even if the user enters while hydration is still running.
        // Candidates without a restored disc never enter the session.
        if createdCandidate {
            session.adopt(room)
        }

        // A restored disc is visible immediately on the coordinator, but chrome is
        // not published until the current show and music access have been hydrated.
        // This keeps compact play/pause on the same transport that Listen later adopts
        // and prevents a cold-start tap from choosing preview/metadata capability from
        // the coordinator's initial `.notDetermined` access state.
        if room.shouldReloadCatalog(for: show) {
            await room.load(show: show)
        }
        guard !Task.isCancelled, room.show?.id == show.id else { return nil }

        session.publishChrome(room)
        return room
    }

    /// Prepare the shared room for an explicit home-screen listening request.
    /// Authorization is requested by the caller before this room loads its catalog.
    static func roomForHomePlayback(
        show: Show,
        context: ModelContext,
        catalogService: any ListeningMusicCatalogServicing,
        artistSearchService: any ArtistSearchServicing,
        playbackFactory: @escaping @MainActor (ListeningPlaybackSource) -> any ListeningPlaybackServicing
    ) -> ListeningRoomCoordinator {
        let session = ListeningRoomSessionStore.shared
        if let cached = session.room, cached.show?.id == show.id {
            return cached
        }
        if let previous = session.room {
            previous.discardLoadedDiscState(publishWidget: false)
            session.clear(stoppingTransport: false)
            WidgetListeningStore.publishCurrentShow(showID: show.id, showName: show.name, generatedAt: Date())
        }
        let room = ListeningRoomCoordinator(
            context: context,
            catalogService: catalogService,
            artistSearchService: artistSearchService,
            playbackFactory: playbackFactory
        )
        session.adopt(room)
        room.prepareForDisplay(show: show)
        return room
    }

    /// Widget play when no seated session is in memory. Unlike `prepare`, this may
    /// load the current show: the user asked to hear its 「今天这张」.
    static func roomForWidgetPlayback(
        show: Show,
        context: ModelContext,
        catalogService: any ListeningMusicCatalogServicing,
        artistSearchService: any ArtistSearchServicing,
        playbackFactory: @escaping @MainActor (ListeningPlaybackSource) -> any ListeningPlaybackServicing
    ) async -> ListeningRoomCoordinator {
        let session = ListeningRoomSessionStore.shared
        if let cached = session.room, cached.show?.id == show.id {
            if !cached.accessResolved || cached.todayDisc() == nil {
                await cached.load(show: show)
            }
            return cached
        }
        if session.room != nil {
            session.room?.discardLoadedDiscState(publishWidget: false)
            session.clear(stoppingTransport: false)
        }
        let room = ListeningRoomCoordinator(
            context: context,
            catalogService: catalogService,
            artistSearchService: artistSearchService,
            playbackFactory: playbackFactory
        )
        session.adopt(room)
        await room.load(show: show)
        return room
    }
}

extension EnvironmentValues {
    @Entry var rootTabSelection: Binding<BeforeShowTab>?
    @Entry var isRootTabActive = true
}

/// Root pages own the bottom chrome so a push slides it away with the page
/// and an interactive pop brings it back in step with the gesture.
struct RootBottomChromeModifier: ViewModifier {
    @Environment(\.rootTabSelection) private var selection

    func body(content: Content) -> some View {
        if let selection {
            content
                .bsBottomBar {
                    ListeningPolishedBottomChrome(selectedTab: selection)
                        .padding(.bottom, BSSpacing.xs)
                }
        } else {
            content
        }
    }
}

extension View {
    func bsRootBottomChrome() -> some View {
        modifier(RootBottomChromeModifier())
    }
}

struct ListeningRootChromeModifier: ViewModifier {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query private var shows: [Show]
    @Query private var selections: [CurrentShowSelection]
    @Bindable private var videoDock = ListeningVideoDock.shared

    private var currentShow: Show? {
        CurrentShowSession().selectCurrentShow(
            from: shows.filter(\.isAttached),
            manualSelection: CurrentShowSelectionStore.canonical(in: selections)
        )
    }

    private var currentShowID: UUID? { currentShow?.id }

    func body(content: Content) -> some View {
        content
            // Matched artists from before this rule take their cached Apple Music names.
            .task { try? ArtistAppleMusicName.sync(in: modelContext) }
            .task(id: currentShowID) {
                _ = await ListeningChromeBootstrapper.prepare(
                    show: currentShow,
                    context: modelContext
                )
            }
            .sheet(isPresented: $videoDock.isExpanded) {
                ListeningVideoPlayerView(dock: videoDock)
            }
            .onChange(of: scenePhase) { _, phase in
                guard let room = ListeningRoomSessionStore.shared.room else { return }
                let isForeground = phase == .active
                room.setForeground(isForeground)
                if isForeground {
                    Task { await room.refreshMusicAccessAfterForeground() }
                    room.refreshWidgetForDay()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
                ListeningRoomSessionStore.shared.room?.refreshWidgetForDay()
            }
    }
}

struct ListeningFeatureRootView: View {
    let isActive: Bool
    #if DEBUG
    @State private var fixture: ListeningDebugFixtures? = ListeningFixtureScenario.requested.flatMap { try? ListeningDebugFixtures(scenario: $0) }
    #endif

    var body: some View {
        room
            .bsRootBottomChrome()
    }

    @ViewBuilder
    private var room: some View {
        #if DEBUG
        if SocialVideoShowcaseController.shared.isActive {
            ListenRootView(
                isActive: isActive,
                catalogService: SocialVideoShowcaseController.shared.makeCatalogService(),
                artistSearchService: SocialVideoShowcaseController.shared.makeArtistSearchService(),
                playbackFactory: { ListeningFixturePlayer(source: $0) }
            )
        } else if let fixture {
            ListenRootView(
                isActive: isActive,
                catalogService: ListeningFixtureCatalog(scenario: fixture.scenario),
                artistSearchService: ListeningFixtureArtistSearch(fails: fixture.scenario == .artistSearchFailure),
                playbackFactory: { ListeningFixturePlayer(source: $0) }
            )
            .modelContainer(fixture.container)
            .task(id: fixture.seededDisc?.id ?? fixture.mosaicSeededDisc?.id) {
                let disc = fixture.seededDisc ?? fixture.mosaicSeededDisc
                guard let disc else { return }
                while !Task.isCancelled {
                    if let room = ListeningRoomSessionStore.shared.room, room.show != nil {
                        room.seedDisc(disc)
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
            // `--listen-open-detail` opens a shelf disc (with artwork when there is one) for simulator captures.
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--listen-open-detail") else { return }
                while !Task.isCancelled {
                    if let room = ListeningRoomSessionStore.shared.room, let disc = room.discs.first(where: { $0.artworkURL != nil }) ?? room.discs.first {
                        room.browser.detail = disc
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
            // `--listen-open-pick` reveals the cabinet pick sheet for simulator design review.
            .task {
                guard ProcessInfo.processInfo.arguments.contains("--listen-open-pick") else { return }
                while !Task.isCancelled {
                    if let room = ListeningRoomSessionStore.shared.room, room.show != nil, !room.discs.isEmpty {
                        NotificationCenter.default.post(name: .listeningOpenPickDisc, object: nil)
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        } else {
            ListenRootView(isActive: isActive)
        }
        #else
        ListenRootView(isActive: isActive)
        #endif
    }
}
