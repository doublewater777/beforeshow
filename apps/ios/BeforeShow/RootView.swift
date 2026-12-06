import SwiftData
import SwiftUI
extension UUID: @retroactive Identifiable { public var id: UUID { self } }
struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var rootShows: [Show]
    @AppStorage(OnboardingCompletionStore.appStorageKey) private var hasCompletedOnboarding = false
    @State private var hasFinishedSplash = false
    @State private var hasResolvedOnboardingRoute = false
    @State private var isShowingOnboarding = false
    @State private var selectedTab: BeforeShowTab = .current
    @State private var proOfferRouter = ProOfferDeepLinkRouter.shared
    @State private var notificationRouter = NotificationDeepLinkRouter.shared

    init() {
        #if DEBUG
        let isShowcase = SocialVideoShowcaseController.shared.isActive
        #else
        let isShowcase = false
        #endif
        let isReturning = isShowcase || OnboardingCompletionStore.hasCompleted()
        _hasFinishedSplash = State(initialValue: isReturning)
        _hasResolvedOnboardingRoute = State(initialValue: isReturning)
        if isShowcase {
            _selectedTab = State(initialValue: .listen)
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if hasFinishedSplash, hasResolvedOnboardingRoute {
                if isShowingOnboarding {
                    OnboardingFlowView(onCompleted: completeOnboarding)
                    .transition(.opacity)
                } else {
                    RootTabView(selectedTab: $selectedTab)
                        .transition(.opacity)
                }
            }

            if !hasFinishedSplash {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        hasFinishedSplash = true
                    }
                }
            }

            LegacyCompanionInviteHost(
                isOnboardingActive: !hasFinishedSplash || !hasResolvedOnboardingRoute || isShowingOnboarding
            )
            SharedShowImportHost(
                isOnboardingActive: !hasFinishedSplash || !hasResolvedOnboardingRoute || isShowingOnboarding
            )
        }
        .modifier(ListeningNotificationTabRouting(selectedTab: $selectedTab))
        .preferredColorScheme(.dark)
        .statusBarHidden(!hasFinishedSplash)
        .sheet(isPresented: $proOfferRouter.shouldPresentProSheet) {
            ProPaywallSheetView(initiallyShowsWinback: proOfferRouter.shouldShowWinbackOffer)
        }
        .onChange(of: notificationRouter.featureRootDeepLink) { _, deepLink in
            routeNotificationTab(deepLink)
        }
        .onChange(of: rootShows.map(\.id)) { _, _ in
            if isShowingOnboarding, !rootShows.isEmpty {
                hasCompletedOnboarding = true
                isShowingOnboarding = false
            }
        }
        .task {
            resolveOnboardingRouteIfNeeded(hasShowsOverride: persistedShowExists())
            routeNotificationTab(notificationRouter.featureRootDeepLink)
        }
        #if DEBUG
        .task {
            if SocialVideoShowcaseController.shared.isActive {
                await SocialVideoShowcaseController.shared.runChoreography { tab in
                    selectedTab = tab
                }
                return
            }
            DebugSampleShowSeeder.seedIfRequested(in: modelContext)
            TimetableDebugSeeder.seedIfRequested(in: modelContext)
            FootprintDebugSeeder.seedIfRequested(in: modelContext)
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--open-listening") || args.contains("--listen-fixture") { selectedTab = .listen }
            if args.contains("--open-footprints") { selectedTab = .footprints }
            if args.contains("--open-pro-paywall") { ProOfferDeepLinkRouter.shared.routeToPro() }
            if args.contains("--open-pro-winback") { ProOfferDeepLinkRouter.shared.routeToPro(showWinbackOffer: true) }
        }
        #endif
    }
    private func routeNotificationTab(_ deepLink: NotificationDeepLink?) {
        guard let deepLink, deepLink.destination != .listen else { return }
        selectedTab = .current
    }
    private func persistedShowExists() -> Bool {
        var descriptor = FetchDescriptor<Show>()
        descriptor.fetchLimit = 1
        return ((try? modelContext.fetch(descriptor))?.isEmpty == false)
    }
    private func resolveOnboardingRouteIfNeeded(hasShowsOverride: Bool? = nil) {
        guard !hasResolvedOnboardingRoute else { return }

        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--open-onboarding") {
            isShowingOnboarding = true
            hasResolvedOnboardingRoute = true
            return
        }
        if arguments.contains(where: { argument in
            argument.hasPrefix("--seed-")
                || argument == "--open-footprints"
                || argument == "--open-listening"
                || argument == "--listen-fixture"
                || argument == "--open-pro-paywall"
                || argument == "--open-pro-winback"
        }) {
            isShowingOnboarding = false
            hasResolvedOnboardingRoute = true
            return
        }
        #endif

        let hasShows = hasShowsOverride ?? !rootShows.isEmpty
        if OnboardingRoutingPolicy.shouldMigrateExistingUser(
            hasCompleted: hasCompletedOnboarding,
            hasShows: hasShows
        ) {
            hasCompletedOnboarding = true
        }
        isShowingOnboarding = OnboardingRoutingPolicy.shouldPresent(
            hasCompleted: hasCompletedOnboarding,
            hasShows: hasShows
        )
        hasResolvedOnboardingRoute = true
    }
    private func completeOnboarding() {
        hasCompletedOnboarding = true
        if reduceMotion {
            isShowingOnboarding = false
        } else {
            withAnimation(.easeOut(duration: 0.28)) {
                isShowingOnboarding = false
            }
        }
    }
}
