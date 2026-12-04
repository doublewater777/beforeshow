import SwiftUI

/// 购票平台快捷入口及「如何获取链接？」图文引导。
/// 首次进入默认展示 5 步滑动图文教程；之后直接展示平台列表（含与票务平台并列的原生「开场前演出库」），用户可随时主动点击查看教程。
struct AddShowLinkGuideView: View {
    var onPickCatalogDraft: ((ShowDraft) -> Void)? = nil
    var onManual: (() -> Void)? = nil

    @AppStorage("addShow.hasSeenLinkGuide") private var hasSeenLinkGuide = false
    @State private var showingTutorial: Bool
    @State private var showingApprovedCatalog = false
    @State private var browserPage: BSInAppBrowserPage?
    @Environment(\.dismiss) private var dismiss

    init(
        onPickCatalogDraft: ((ShowDraft) -> Void)? = nil,
        onManual: (() -> Void)? = nil
    ) {
        self.onPickCatalogDraft = onPickCatalogDraft
        self.onManual = onManual
        _showingTutorial = State(
            initialValue: !UserDefaults.standard.bool(forKey: "addShow.hasSeenLinkGuide")
        )
    }

    private var prefersChinese: Bool {
        Bundle.main.preferredLocalizations.first?.hasPrefix("zh") ?? false
    }

    private var domesticPlatforms: [ShowLinkGuidePlatform] {
        ShowLinkPlatformCatalog.guidePlatforms.filter(\.isDomestic)
    }

    private var overseasPlatforms: [ShowLinkGuidePlatform] {
        ShowLinkPlatformCatalog.guidePlatforms.filter { !$0.isDomestic }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                BSColor.background.ignoresSafeArea()

                if showingTutorial {
                    tutorialContent
                        .transition(.opacity)
                } else {
                    pickerContent
                        .transition(.opacity)
                }
            }
            .navigationTitle(showingTutorial ? BSLocalization.text("如何获取链接？") : BSLocalization.text("购票平台"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(BSColor.textTertiary)
                    }
                    .accessibilityLabel(BSLocalization.text("关闭"))
                }
            }
            .navigationDestination(isPresented: $showingApprovedCatalog) {
                AddShowApprovedCatalogBrowserView(
                    onSelectDraft: { draft in
                        onPickCatalogDraft?(draft)
                        dismiss()
                    },
                    onManual: {
                        onManual?()
                        dismiss()
                    },
                    onBackToPlatforms: {
                        showingApprovedCatalog = false
                    },
                    onClose: {
                        dismiss()
                    }
                )
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .sheet(item: $browserPage, onDismiss: {
            dismiss()
        }) { page in
            BSInAppBrowser(page: page)
        }
    }

    // MARK: - 教程视图

    private var tutorialContent: some View {
        AddShowLinkGuideStepsView(
            completionTitle: hasSeenLinkGuide ? BSLocalization.text("返回平台列表") : BSLocalization.text("前往购票平台")
        ) {
            hasSeenLinkGuide = true
            withAnimation(.easeInOut(duration: 0.2)) {
                showingTutorial = false
            }
        }
    }

    // MARK: - 平台选择

    private var pickerContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BSSpacing.md) {
                // 主动查看教程入口
                tutorialBanner

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())],
                    spacing: 10
                ) {
                    if prefersChinese {
                        approvedCatalogPlatformCard
                        ForEach(domesticPlatforms) { platform in
                            platformCard(platform)
                        }
                        ForEach(overseasPlatforms) { platform in
                            platformCard(platform)
                        }
                    } else {
                        ForEach(overseasPlatforms) { platform in
                            platformCard(platform)
                        }
                        approvedCatalogPlatformCard
                        ForEach(domesticPlatforms) { platform in
                            platformCard(platform)
                        }
                    }
                }
            }
            .padding(BSSpacing.lg)
        }
    }

    private var approvedCatalogPlatformCard: some View {
        Button {
            if onPickCatalogDraft != nil {
                showingApprovedCatalog = true
            } else {
                var components = URLComponents()
                components.scheme = "https"
                components.host = ShowShareLink.host
                components.path = "/approvals/"
                if let url = components.url {
                    browserPage = BSInAppBrowserPage(url: url)
                }
            }
        } label: {
            platformCardBody(
                title: BSLocalization.text("开场前演出库"),
                subtitle: BSLocalization.text("官方报批 · 含歌单"),
                trailingIcon: "chevron.right"
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BSLocalization.text("开场前演出库"))
        .accessibilityIdentifier("addShow.guide.approvedCatalog")
    }

    private func platformCard(_ platform: ShowLinkGuidePlatform) -> some View {
        Button {
            guard let url = platform.url else { return }
            browserPage = BSInAppBrowserPage(url: url)
        } label: {
            platformCardBody(
                title: platform.displayName,
                subtitle: URL(string: platform.overviewURL)?.host() ?? platform.overviewURL,
                trailingIcon: "arrow.up.right"
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(platform.displayName)
    }

    private func platformCardBody(title: String, subtitle: String, trailingIcon: String) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(BSColor.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(BSColor.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: trailingIcon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(BSColor.textTertiary.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(Color.white.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: BSRadius.md))
        .overlay(
            RoundedRectangle(cornerRadius: BSRadius.md)
                .stroke(BSColor.border, lineWidth: 1)
        )
    }

    private var tutorialBanner: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                showingTutorial = true
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "questionmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(BSColor.Stage.foreground)

                VStack(alignment: .leading, spacing: 2) {
                    Text(BSLocalization.text("如何获取链接？"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BSColor.textPrimary)
                    Text(BSLocalization.text("查看秀动示例教程（搜索、分享与拷贝）"))
                        .font(.system(size: 11))
                        .foregroundStyle(BSColor.textTertiary)
                }

                Spacer(minLength: 4)

                HStack(spacing: 3) {
                    Text(BSLocalization.text("查看教程"))
                        .font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(BSColor.Stage.foreground)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(BSColor.Stage.foreground.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: BSRadius.md))
            .overlay(
                RoundedRectangle(cornerRadius: BSRadius.md)
                    .stroke(BSColor.Stage.foreground.opacity(0.22), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BSLocalization.text("查看如何获取链接教程"))
    }
}

/// 原生自建演出库浏览页：挂在「购票平台」导航栈下，支持城市定位、搜索、筛选与 Apple Music 艺人头像。
private struct AddShowApprovedCatalogBrowserView: View {
    let onSelectDraft: (ShowDraft) -> Void
    let onManual: () -> Void
    let onBackToPlatforms: () -> Void
    let onClose: () -> Void

    @State private var catalog = AddShowCatalogController()
    @State private var searchQuery = ""

    private var hasQuery: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            BSColor.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: BSSpacing.md) {
                    searchBar

                    AddShowCatalogSectionView(
                        catalog: catalog,
                        searchQuery: searchQuery,
                        isDisabled: false,
                        onSelectDraft: onSelectDraft,
                        onManual: onManual,
                        onOpenGuide: onBackToPlatforms
                    )
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle(BSLocalization.text("开场前演出库"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BSColor.textTertiary)
                }
                .accessibilityLabel(BSLocalization.text("关闭"))
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: BSSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(BSColor.Stage.muted)

            TextField(
                BSLocalization.text("搜索演出、艺人或场馆"),
                text: $searchQuery
            )
            .font(BSFont.body)
            .foregroundStyle(BSColor.Stage.foreground)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .accessibilityIdentifier("addShow.catalog.search")

            if hasQuery {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(BSColor.Stage.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BSLocalization.text("清除"))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: BSRadius.md))
        .overlay(
            RoundedRectangle(cornerRadius: BSRadius.md)
                .strokeBorder(BSColor.Stage.border, lineWidth: 1)
        )
    }
}
