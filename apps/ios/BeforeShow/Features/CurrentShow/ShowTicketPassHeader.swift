import SwiftUI
import UIKit

/// 查看票根/亮票码时自动拉满屏幕亮度，离开或退后台时平滑恢复。
private struct ShowTicketBrightnessBoostModifier: ViewModifier {
    let enabled: Bool

    @Environment(\.scenePhase) private var scenePhase
    @State private var previousBrightness: CGFloat?

    func body(content: Content) -> some View {
        content
            .onAppear { boostIfNeeded() }
            .onDisappear { restoreBrightness() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    boostIfNeeded()
                } else {
                    restoreBrightness()
                }
            }
    }

    private func boostIfNeeded() {
        guard enabled else { return }
        if previousBrightness == nil {
            previousBrightness = UIScreen.main.brightness
        }
        UIScreen.main.brightness = 1.0
    }

    private func restoreBrightness() {
        guard let previousBrightness else { return }
        UIScreen.main.brightness = previousBrightness
        self.previousBrightness = nil
    }
}

extension View {
    func showTicketBrightnessBoost(enabled: Bool) -> some View {
        modifier(ShowTicketBrightnessBoostModifier(enabled: enabled))
    }
}

/// 票根查看页顶部的「亮票码 + 座位大字卡」：
/// 方便检票口一秒亮码核对座位/检票口，并可原地编辑座位与直达散场路线。
struct ShowTicketSeatBanner: View {
    let showID: UUID
    var onOpenRoute: (() -> Void)? = nil

    @State private var extras = ShowExtrasStore.shared
    @State private var isEditing = false
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    private var seatNote: String? {
        extras.seatNote(for: showID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(BSLocalization.text("已拉满亮度 · 方便检票"), systemImage: "sun.max.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.heroWarmGold)
                Spacer(minLength: 6)
                if let onOpenRoute {
                    Button(action: onOpenRoute) {
                        Label(BSLocalization.text("散场路线"), systemImage: "map")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(BSColor.Stage.foreground)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ticketPass.route")
                }
            }

            if isEditing {
                HStack(spacing: 8) {
                    TextField(
                        BSLocalization.text("例：内场 A区 3排 8座 · 西检票口"),
                        text: $draft
                    )
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.foreground)
                    .focused($isFocused)
                    .submitLabel(.done)
                    .onSubmit { commit() }
                    .accessibilityIdentifier("ticketPass.seatInput")

                    Button(action: commit) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(BSColor.Stage.background)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(BSColor.Stage.foreground))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(BSLocalization.text("完成"))
                }
            } else if let seatNote {
                Button {
                    draft = seatNote
                    isEditing = true
                    isFocused = true
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(seatNote)
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(BSColor.Stage.heroIvory)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "pencil")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(BSColor.Stage.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ticketPass.seatBanner")
            } else {
                Button {
                    draft = ""
                    isEditing = true
                    isFocused = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "ticket")
                            .font(.system(size: 12, weight: .semibold))
                        Text(BSLocalization.text("添上座位 / 检票口，入场大字显示"))
                            .font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(BSColor.Stage.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ticketPass.addSeat")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func commit() {
        extras.setSeatNote(draft, for: showID)
        isEditing = false
        isFocused = false
    }
}

/// 首页演前亮票码快捷入口：演出当天或已保存座位/票根时浮出，一秒拉满亮度亮码。
struct HomeTicketPassQuickPill: View {
    let seatNote: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "qrcode")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.heroWarmGold)
                Text(BSLocalization.text("亮票码"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.foreground)
                if let seatNote, !seatNote.isEmpty {
                    Text("·")
                        .foregroundStyle(BSColor.Stage.muted)
                    Text(seatNote)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(BSColor.Stage.muted)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Color.white.opacity(0.08), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.ticketPassQuickPill")
    }
}
