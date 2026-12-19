import SwiftUI
import UIKit

/// 分享这一年: the year poster, its looks, and saving or sharing it.
struct FootprintYearShareSheet: View {
    let recap: FootprintBookRecap
    let covers: [UUID: FootprintCover]

    @Environment(\.dismiss) private var dismiss
    @AppStorage(ProEntitlementStorage.appStorageKey) private var entitlementRawValue = ""
    @State private var style: FootprintYearPosterStyle = .film
    @State private var artwork: [UUID: UIImage] = [:]
    @State private var isShowingPaywall = false
    @State private var isSaving = false
    @State private var isSharing = false
    @State private var toast: BSToastPayload?

    private var isBusy: Bool { isSaving || isSharing }
    private var isProActive: Bool { ProEntitlementStorage.decode(entitlementRawValue).isProActive }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                FootprintYearPoster(recap: recap, style: style, artwork: artwork)
                    .scaleEffect(previewScale, anchor: .center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        GeometryReader { proxy in
                            Color.clear.onAppear { availableSize = proxy.size }
                                .onChange(of: proxy.size) { _, size in availableSize = size }
                        }
                    }
                BSSharePosterStylePicker(selection: $style, isProActive: isProActive) {
                    isShowingPaywall = true
                }
                .padding(.top, 12)
                BSShareExportActionBar(
                    isSaving: isSaving,
                    isSharing: isSharing,
                    onSave: { Task { await save() } },
                    onShare: { Task { await share() } }
                )
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 12)
            }
            .background(BSColor.Stage.background.ignoresSafeArea())
            .navigationTitle(BSLocalization.text("分享这一年"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { BSChromeToolbarCloseButton { dismiss() } }
            .bsToastOverlay($toast, bottomPadding: 24)
        }
        .tint(BSColor.Stage.foreground)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isBusy)
        .sheet(isPresented: $isShowingPaywall) { ProPaywallView() }
        .task { artwork = await FootprintYearPosterArtwork.load(shows: recap.shows, covers: covers) }
    }

    @State private var availableSize: CGSize = .zero

    /// The poster fitted into the space above the controls, with a margin.
    private var previewScale: CGFloat {
        guard availableSize.width > 0, availableSize.height > 0 else { return 0.8 }
        let size = FootprintYearPosterLayout.size
        return min((availableSize.width - 44) / size.width, (availableSize.height - 16) / size.height)
    }

    @MainActor
    private func render() -> UIImage? {
        FootprintShareImageExport.render(
            FootprintYearPoster(recap: recap, style: style, artwork: artwork),
            size: FootprintYearPosterLayout.size,
            scale: FootprintYearPosterLayout.scale
        )
    }

    @MainActor
    private func save() async {
        guard !isBusy else { return }
        isSaving = true
        defer { isSaving = false }
        toast = await BSShareImageExporter.saveToPhotos(render: { render() }) {
            ProductAnalytics.capture(.yearPosterShared(
                year: recap.year, showCount: recap.shows.count, style: style.rawValue, action: .save
            ))
        }
    }

    @MainActor
    private func share() async {
        guard !isBusy else { return }
        isSharing = true
        defer { isSharing = false }
        let failure = await BSShareImageExporter.sharePNG(
            filePrefix: "BeforeShow-\(recap.year)",
            render: { render() }
        ) {
            ProductAnalytics.capture(.yearPosterShared(
                year: recap.year, showCount: recap.shows.count, style: style.rawValue, action: .share
            ))
        }
        if let failure {
            toast = failure
        }
    }
}
