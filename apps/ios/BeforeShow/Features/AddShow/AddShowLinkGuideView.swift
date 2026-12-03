import SwiftUI

/// 购票平台快捷入口及「如何获取链接？」图文引导。
/// 首次进入默认展示 5 步滑动图文教程；之后直接展示平台列表，用户可随时主动点击查看教程。
struct AddShowLinkGuideView: View {
    @AppStorage("addShow.hasSeenLinkGuide") private var hasSeenLinkGuide = false
    @State private var showingTutorial: Bool
    @State private var browserPage: BSInAppBrowserPage?
    @Environment(\.dismiss) private var dismiss

    init() {
        _showingTutorial = State(
            initialValue: !UserDefaults.standard.bool(forKey: "addShow.hasSeenLinkGuide")
        )
    }

    private var prefersChinese: Bool {
        Bundle.main.preferredLocalizations.first?.hasPrefix("zh") ?? false
    }

    private var platforms: [ShowLinkGuidePlatform] {
        ShowLinkPlatformCatalog.guidePlatformsSorted(chineseFirst: prefersChinese)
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
                // 自有数据平台入口（免找票务链接，直接看全国过审歌单与一键导入）
                officialApprovalsBanner

                // 主动查看教程入口
                tutorialBanner

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())],
                    spacing: 10
                ) {
                    ForEach(platforms) { platform in
                        Button {
                            guard let url = platform.url else { return }
                            browserPage = BSInAppBrowserPage(url: url)
                        } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(platform.displayName)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(BSColor.textPrimary)
                                    Text(URL(string: platform.overviewURL)?.host() ?? platform.overviewURL)
                                        .font(.system(size: 11))
                                        .foregroundStyle(BSColor.textTertiary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "arrow.up.right")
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
                        .buttonStyle(.plain)
                        .accessibilityLabel(platform.displayName)
                    }
                }
            }
            .padding(BSSpacing.lg)
        }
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

    private var officialApprovalsBanner: some View {
        Button {
            var components = URLComponents()
            components.scheme = "https"
            components.host = ShowShareLink.host
            components.path = "/approvals/"
            guard let url = components.url else { return }
            browserPage = BSInAppBrowserPage(url: url)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(BSColor.Stage.accent)

                VStack(alignment: .leading, spacing: 2) {
                    Text(BSLocalization.text("开场前 · 全国演出过审快报"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BSColor.textPrimary)
                    Text(BSLocalization.text("官方数据平台 · 查全国获批歌单并一键加进开场前"))
                        .font(.system(size: 11))
                        .foregroundStyle(BSColor.textTertiary)
                }

                Spacer(minLength: 4)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(BSColor.Stage.accent.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: BSRadius.md))
            .overlay(
                RoundedRectangle(cornerRadius: BSRadius.md)
                    .stroke(BSColor.Stage.accent.opacity(0.30), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BSLocalization.text("打开开场前全国演出过审快报平台"))
    }
}
