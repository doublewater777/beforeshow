import SwiftUI
import UserNotifications

enum ShowOnSaleCountdownFormatter {
    struct Display: Equatable {
        let value: String
        let unit: String
        let detail: String
        let isImminent: Bool
    }

    nonisolated static func display(
        onSaleAt: Date,
        now: Date,
        calendar: Calendar = .current
    ) -> Display? {
        let total = Int(onSaleAt.timeIntervalSince(now))
        guard total > 0 else { return nil }

        let dateLine = HomeCountdownLockup.startLine(onSaleAt, calendar: calendar)
        let detail = BSLocalization.format("开票 · %@", dateLine)

        let days = total / 86_400
        if days >= 1 {
            return Display(
                value: String(format: "%02d", days),
                unit: BSLocalization.text("天后开票"),
                detail: detail,
                isImminent: false
            )
        }
        if total >= 3_600 {
            let hours = total / 3_600
            let minutes = (total % 3_600) / 60
            return Display(
                value: "\(hours)",
                unit: BSLocalization.format("小时 %lld 分后开票", minutes),
                detail: detail,
                isImminent: hours < 2
            )
        }
        let minutes = max(1, Int((Double(total) / 60).rounded(.up)))
        return Display(
            value: "\(minutes)",
            unit: BSLocalization.text("分钟后开票"),
            detail: detail,
            isImminent: true
        )
    }

    static func notificationIdentifier(for showID: UUID) -> String {
        "beforeshow.onsale.\(showID.uuidString)"
    }

    /// 仅在已获得通知权限时静默安排「开票前 15 分钟」提醒，不主动弹权限框。
    static func syncReminderIfAuthorized(showID: UUID, showName: String, onSaleAt: Date?) {
        let center = UNUserNotificationCenter.current()
        let identifier = notificationIdentifier(for: showID)
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard let onSaleAt else { return }

        let fireDate = onSaleAt.addingTimeInterval(-15 * 60)
        guard fireDate > Date() else { return }

        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional else {
                return
            }
            let content = UNMutableNotificationContent()
            content.title = BSLocalization.text("还有 15 分钟开票")
            content.body = showName
            content.sound = .default
            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: fireDate
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            center.add(request)
        }
    }
}

/// 首页处于「待开票」状态时的操作区：直跳原购票平台 + 一键转为已抢到（待开场）。
struct HomeOnSaleActionsRow: View {
    let show: Show
    let onSecured: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var securedFeedback = 0

    private var ticketURL: URL? {
        guard let raw = show.sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return URL(string: ShowLinkDraftParser.normalizedLink(raw))
    }

    var body: some View {
        HStack(spacing: 10) {
            if let ticketURL {
                Button {
                    openURL(ticketURL)
                } label: {
                    Label(BSLocalization.text("前往购票"), systemImage: "arrow.up.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BSColor.Stage.background)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(BSColor.Stage.heroWarmGold))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.onSale.openTicket")
            }

            Button {
                securedFeedback += 1
                onSecured()
            } label: {
                Label(BSLocalization.text("已抢到 · 转待开场"), systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.foreground)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Color.white.opacity(0.10), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.onSale.markSecured")
        }
        .padding(.top, 18)
        .sensoryFeedback(.success, trigger: securedFeedback)
    }
}

/// 现场详情页内的「待开票倒计时」轻量开关卡，仅对未开演场次展示。
struct ShowOnSaleSettingCard: View {
    let show: Show

    @State private var extras = ShowExtrasStore.shared
    @State private var isEnabled = false
    @State private var onSaleDate = Date().addingTimeInterval(3_600 * 24)
    @State private var didLoad = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $isEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(BSLocalization.text("待开票倒计时"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BSColor.Stage.foreground)
                    Text(BSLocalization.text("还没抢票？先倒数开票时间，抢到后一键转入开场倒数"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(BSColor.Stage.muted)
                }
            }
            .tint(BSColor.Stage.heroWarmGold)
            .accessibilityIdentifier("showDetail.onSaleToggle")

            if isEnabled {
                DatePicker(
                    BSLocalization.text("开票时间"),
                    selection: $onSaleDate,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(BSColor.Stage.foreground)
                .tint(BSColor.Stage.heroWarmGold)
                .accessibilityIdentifier("showDetail.onSalePicker")
            }
        }
        .padding(16)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(BSColor.Stage.border, lineWidth: 1)
        )
        .onAppear {
            guard !didLoad else { return }
            if let existing = extras.onSaleAt(for: show.id) {
                isEnabled = true
                onSaleDate = existing
            } else {
                let fallback = min(
                    Date().addingTimeInterval(3_600 * 24),
                    show.startTime.addingTimeInterval(-3_600)
                )
                onSaleDate = fallback > Date() ? fallback : Date().addingTimeInterval(3_600 * 2)
                isEnabled = false
            }
            didLoad = true
        }
        .onChange(of: isEnabled) { _, enabled in
            guard didLoad else { return }
            let value = enabled ? onSaleDate : nil
            extras.setOnSaleAt(value, for: show.id)
            ShowOnSaleCountdownFormatter.syncReminderIfAuthorized(
                showID: show.id,
                showName: show.name,
                onSaleAt: value
            )
        }
        .onChange(of: onSaleDate) { _, newDate in
            guard didLoad, isEnabled else { return }
            extras.setOnSaleAt(newDate, for: show.id)
            ShowOnSaleCountdownFormatter.syncReminderIfAuthorized(
                showID: show.id,
                showName: show.name,
                onSaleAt: newDate
            )
        }
    }
}
