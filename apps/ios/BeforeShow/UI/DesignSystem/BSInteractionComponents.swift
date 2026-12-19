import SafariServices
import UIKit
import SwiftUI

struct BSInAppBrowserPage: Identifiable {
    let id = UUID()
    let url: URL
}

struct BSInAppBrowser: UIViewControllerRepresentable {
    let page: BSInAppBrowserPage

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: page.url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

struct BSInputFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(BSFont.body)
            .foregroundStyle(BSColor.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.045))
            .clipShape(RoundedRectangle(cornerRadius: BSRadius.md))
            .overlay(
                RoundedRectangle(cornerRadius: BSRadius.md)
                    .stroke(BSColor.border, lineWidth: 1)
            )
    }
}

extension View {
    func bsInputField() -> some View {
        modifier(BSInputFieldStyle())
    }
}

struct BSPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(BSFont.caption)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(Color.white.opacity(configuration.isPressed ? 0.78 : 1))
            .clipShape(RoundedRectangle(cornerRadius: BSRadius.md))
            // Press-scale springs to 0.96 instead of easing to 0.98: the slight
            // overshoot on release makes the press read as one physical beat.
            // Supersedes DESIGN.md "PrimaryStageAction — 120ms press scale to 0.98".
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.4), trigger: configuration.isPressed)
    }
}

struct BSSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(BSFont.caption)
            .foregroundStyle(BSColor.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(Color.white.opacity(configuration.isPressed ? 0.10 : 0.055))
            .clipShape(RoundedRectangle(cornerRadius: BSRadius.md))
            .overlay(
                RoundedRectangle(cornerRadius: BSRadius.md)
                    .stroke(BSColor.borderProminent, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.4), trigger: configuration.isPressed)
    }
}

// MARK: - State Surfaces

enum BSToastTone: Equatable {
    case success
    case failure
    case neutral

    var iconName: String {
        switch self {
        case .success: return "checkmark"
        case .failure: return "xmark"
        case .neutral: return "exclamationmark"
        }
    }

    var tint: Color {
        switch self {
        case .success: return BSColor.Accent.prepare
        case .failure: return BSColor.Accent.danger
        case .neutral: return BSColor.Accent.warm
        }
    }
}

struct BSToastPayload: Identifiable, Equatable {
    let id = UUID()
    let tone: BSToastTone
    let message: String
}

struct BSToast: View {
    let payload: BSToastPayload

    var body: some View {
        HStack(spacing: BSSpacing.sm) {
            Image(systemName: payload.tone.iconName)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(payload.tone.tint)
                .frame(width: 22, height: 22)
                .background(payload.tone.tint.opacity(0.14))
                .clipShape(Circle())

            Text(payload.message)
                .font(BSFont.caption)
                .foregroundStyle(BSColor.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.black.opacity(0.72))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(BSColor.borderProminent, lineWidth: 1))
        .shadow(color: .black.opacity(0.32), radius: 18, x: 0, y: 8)
    }
}

extension View {
    func bsToastOverlay(_ payload: BSToastPayload?, bottomPadding: CGFloat = 94) -> some View {
        overlay(alignment: .bottom) {
            if let payload {
                BSToast(payload: payload)
                    .padding(.horizontal, BSSpacing.md)
                    .padding(.bottom, bottomPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: payload?.id)
    }

    func bsToastOverlay(_ toast: Binding<BSToastPayload?>, bottomPadding: CGFloat = 94) -> some View {
        bsToastOverlay(toast.wrappedValue, bottomPadding: bottomPadding)
            .task(id: toast.wrappedValue?.id) {
                guard let id = toast.wrappedValue?.id else { return }
                try? await Task.sleep(for: .milliseconds(2200))
                if toast.wrappedValue?.id == id {
                    toast.wrappedValue = nil
                }
            }
    }
}

struct BSShareExportActionBar: View {
    let isSaving: Bool
    let isSharing: Bool
    let onSave: () -> Void
    let onShare: () -> Void

    private var isBusy: Bool { isSaving || isSharing }

    var body: some View {
        HStack(spacing: 9) {
            button(BSLocalization.text("保存图片"), isLoading: isSaving, isPrimary: false, action: onSave)
            button(BSLocalization.text("分享"), isLoading: isSharing, isPrimary: true, action: onShare)
        }
        .disabled(isBusy)
    }

    @ViewBuilder
    private func button(_ title: String, isLoading: Bool, isPrimary: Bool, action: @escaping () -> Void) -> some View {
        let label = HStack(spacing: BSSpacing.sm) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .tint(isPrimary ? BSColor.Stage.background : BSColor.Stage.foreground)
            }
            Text(title)
        }
        .frame(maxWidth: .infinity)
        if isPrimary {
            Button(action: action) { label }.buttonStyle(BSPrimaryButtonStyle())
        } else {
            Button(action: action) { label }.buttonStyle(BSSecondaryButtonStyle())
        }
    }
}

@MainActor
enum BSShareImageExporter {
    static func saveToPhotos(
        render: () async -> UIImage?,
        onSaved: () -> Void = {}
    ) async -> BSToastPayload {
        guard let image = await render() else {
            return BSToastPayload(tone: .failure, message: BSLocalization.text("分享图片生成失败，请重试"))
        }
        do {
            try await FootprintPhotoLibrary.save(image)
            onSaved()
            return BSToastPayload(tone: .success, message: BSLocalization.text("已保存到相册"))
        } catch {
            return BSToastPayload(tone: .failure, message: BSLocalization.text("保存失败，请检查相册权限"))
        }
    }

    static func sharePNG(
        filePrefix: String,
        extraItems: [Any] = [],
        render: () async -> UIImage?,
        onPresented: () -> Void = {}
    ) async -> BSToastPayload? {
        guard let data = await render()?.pngData() else {
            return BSToastPayload(tone: .failure, message: BSLocalization.text("分享图片生成失败，请重试"))
        }
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(filePrefix)-\(UUID().uuidString).png")
        do {
            try data.write(to: file, options: .atomic)
        } catch {
            return BSToastPayload(tone: .failure, message: BSLocalization.text("分享图片生成失败，请重试"))
        }
        guard SystemPNGSharePresenter.present(items: [file] + extraItems, cleanup: file) else {
            try? FileManager.default.removeItem(at: file)
            return BSToastPayload(tone: .failure, message: BSLocalization.text("系统分享面板暂时无法打开"))
        }
        onPresented()
        return nil
    }
}


// MARK: - Swipe Reveal
