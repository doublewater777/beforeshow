import SwiftUI
import UIKit

/// 导出到音乐 App: an Apple Music playlist, or screenshots and text ready for a music app's import.
struct PlaylistExportSheet: View {
    static let guideURL = URL(string: "https://beforeshow.doublewaterapps.com/playlist-guide/")!

    let name: String
    let songs: [PlaylistExport.Song]

    @Environment(\.dismiss) private var dismiss
    @AppStorage(ProEntitlementStorage.appStorageKey) private var entitlementRawValue = ""
    @State private var isShowingPaywall = false
    @State private var isSaving = false
    @State private var isAddingToAppleMusic = false
    @State private var toast: BSToastPayload?
    @State private var guidePage: BSInAppBrowserPage?

    private var isProActive: Bool { ProEntitlementStorage.decode(entitlementRawValue).isProActive }
    private var pages: [[PlaylistExport.Song]] { PlaylistExport.pages(songs) }
    private let isMainland = ListenerMarket.isMainland

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isMainland {
                        Button { guidePage = BSInAppBrowserPage(url: Self.guideURL) } label: {
                            HStack(spacing: 6) {
                                Text(BSLocalization.text("QQ 音乐和网易云音乐可用文字或截图导入，汽水音乐用歌单链接导入。"))
                                    .foregroundStyle(BSColor.Stage.muted)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 4)
                                Text(BSLocalization.text("图文教程"))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(BSColor.Stage.foreground)
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                            }
                            .font(.system(size: 13))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(BSLocalization.text("一键添加到 Apple Music，或复制文字导入其他音乐 App。"))
                            .font(.system(size: 13))
                            .foregroundStyle(BSColor.Stage.muted)
                    }
                    ForEach(Array(pages.enumerated()), id: \.offset) { _, page in
                        PlaylistExportPage(songs: page)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .safeAreaInset(edge: .bottom) { actions }
            .background(BSColor.Stage.background.ignoresSafeArea())
            .navigationTitle(BSLocalization.text("导出到音乐 App"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { BSChromeToolbarCloseButton { dismiss() } }
            .bsToastOverlay($toast, bottomPadding: 96)
        }
        .tint(BSColor.Stage.foreground)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isSaving || isAddingToAppleMusic)
        .sheet(isPresented: $isShowingPaywall) { ProPaywallView() }
        .sheet(item: $guidePage) { BSInAppBrowser(page: $0).ignoresSafeArea() }
    }

    private var actions: some View {
        VStack(spacing: 9) {
            if isMainland {
                HStack(spacing: 9) {
                    copyButton
                    Button { Task { await save() } } label: {
                        label(
                            pages.count > 1 ? BSLocalization.format("保存 %lld 张图片", pages.count) : BSLocalization.text("保存图片"),
                            isLoading: isSaving
                        )
                    }
                    .buttonStyle(BSPrimaryButtonStyle())
                }
                appleMusicButton.buttonStyle(BSSecondaryButtonStyle())
            } else {
                appleMusicButton.buttonStyle(BSPrimaryButtonStyle())
                copyButton
            }
        }
        .disabled(isSaving || isAddingToAppleMusic)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(BSColor.Stage.background)
    }

    private var copyButton: some View {
        Button(action: copy) {
            label(BSLocalization.text("复制文字"), isLoading: false)
        }
        .buttonStyle(BSSecondaryButtonStyle())
    }

    private var appleMusicButton: some View {
        Button { Task { await addToAppleMusic() } } label: {
            label(
                BSLocalization.text("添加到 Apple Music"),
                isLoading: isAddingToAppleMusic,
                spinnerTint: isMainland ? BSColor.Stage.foreground : BSColor.Stage.background
            )
        }
    }

    private func label(_ title: String, isLoading: Bool, spinnerTint: Color = BSColor.Stage.background) -> some View {
        HStack(spacing: BSSpacing.sm) {
            if !isProActive {
                Image(systemName: "lock.fill").font(.system(size: 12, weight: .bold))
            }
            if isLoading {
                ProgressView().controlSize(.small).tint(spinnerTint)
            }
            Text(title)
        }
        .frame(maxWidth: .infinity)
    }

    private func copy() {
        guard isProActive else { return isShowingPaywall = true }
        UIPasteboard.general.string = PlaylistExport.text(songs)
        toast = BSToastPayload(tone: .success, message: BSLocalization.format("已复制 %lld 首", songs.count))
    }

    @MainActor
    private func addToAppleMusic() async {
        guard isProActive else { return isShowingPaywall = true }
        guard !isAddingToAppleMusic else { return }
        isAddingToAppleMusic = true
        defer { isAddingToAppleMusic = false }
        do {
            let outcome = try await AppleMusicPlaylistCreator.create(name: name, songs: songs)
            toast = BSToastPayload(
                tone: .success,
                message: outcome.missing > 0
                    ? BSLocalization.format("已添加 %1$lld 首到 Apple Music，%2$lld 首没找到", outcome.added, outcome.missing)
                    : BSLocalization.format("已添加 %lld 首到 Apple Music", outcome.added)
            )
        } catch AppleMusicPlaylistCreator.Failure.notAuthorized {
            toast = BSToastPayload(tone: .failure, message: BSLocalization.text("请在设置中允许访问 Apple Music"))
        } catch AppleMusicPlaylistCreator.Failure.nothingMatched {
            toast = BSToastPayload(tone: .failure, message: BSLocalization.text("Apple Music 里没有找到这些歌"))
        } catch {
            toast = BSToastPayload(tone: .failure, message: BSLocalization.text("添加失败，请确认已开通 Apple Music 并打开「同步资料库」"))
        }
    }

    @MainActor
    private func save() async {
        guard isProActive else { return isShowingPaywall = true }
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        guard let images = PlaylistExport.images(songs) else {
            toast = BSToastPayload(tone: .failure, message: BSLocalization.text("分享图片生成失败，请重试"))
            return
        }
        do {
            for image in images { try await FootprintPhotoLibrary.save(image) }
            toast = BSToastPayload(tone: .success, message: BSLocalization.text("已保存到相册"))
        } catch {
            toast = BSToastPayload(tone: .failure, message: BSLocalization.text("保存失败，请检查相册权限"))
        }
    }
}

extension View {
    /// Presents the export sheet for whatever songs the caller has at the moment it opens.
    func playlistExport(isPresented: Binding<Bool>, name: String, songs: @escaping () -> [PlaylistExport.Song]) -> some View {
        sheet(isPresented: isPresented) { PlaylistExportSheet(name: name, songs: PlaylistExport.songs(songs())) }
    }
}
