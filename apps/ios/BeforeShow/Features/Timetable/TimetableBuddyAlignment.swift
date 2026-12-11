import SwiftUI
import UIKit

/// 音乐节搭子排期对齐编解码与对比逻辑：无需账号，复制一段短口令即可把两人的「想看」对齐。
enum TimetableBuddyAlignment {
    static let prefix = "BEFORESHOW-PICKS|"

    enum MatchKind: Equatable {
        case together
        case buddyOnly
        case mineOnly
        case none
    }

    struct Summary {
        let together: [TimetablePerformance]
        let mineOnly: [TimetablePerformance]
        let buddyOnly: [TimetablePerformance]
    }

    static func slotKey(artistName: String, startTime: Date) -> String {
        let normalizedArtist = artistName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "|", with: " ")
            .replacingOccurrences(of: ",", with: " ")
        let minuteStamp = Int(startTime.timeIntervalSince1970 / 60)
        return "\(normalizedArtist)@\(minuteStamp)"
    }

    static func slotKey(for performance: TimetablePerformance) -> String {
        slotKey(artistName: performance.artistName, startTime: performance.startsAt)
    }

    static func encode(buddyName: String, performances: [TimetablePerformance]) -> String {
        let cleanName = buddyName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "|", with: " ")
        let label = cleanName.isEmpty ? BSLocalization.text("搭子") : cleanName
        let keys = performances
            .filter(\.isInterested)
            .map(slotKey(for:))
        return "\(prefix)\(label)|\(keys.joined(separator: ","))"
    }

    static func decode(_ raw: String) -> BuddyTimetableSelection? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = trimmed.range(of: prefix) else { return nil }
        let payload = String(trimmed[range.upperBound...])
        let parts = payload.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let name = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
        let keys = String(parts[1])
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !keys.isEmpty else { return nil }
        return BuddyTimetableSelection(
            buddyName: name.isEmpty ? BSLocalization.text("搭子") : name,
            slotKeys: Array(Set(keys)).sorted()
        )
    }

    static func summarize(
        performances: [TimetablePerformance],
        buddy: BuddyTimetableSelection
    ) -> Summary {
        let buddySet = Set(buddy.slotKeys)
        let sorted = performances.sorted(by: TimetablePerformance.chronologicalOrder)
        var together: [TimetablePerformance] = []
        var mineOnly: [TimetablePerformance] = []
        var buddyOnly: [TimetablePerformance] = []

        for perf in sorted {
            let inBuddy = buddySet.contains(slotKey(for: perf))
            switch (perf.isInterested, inBuddy) {
            case (true, true): together.append(perf)
            case (true, false): mineOnly.append(perf)
            case (false, true): buddyOnly.append(perf)
            case (false, false): break
            }
        }
        return Summary(together: together, mineOnly: mineOnly, buddyOnly: buddyOnly)
    }
}

/// 时刻表顶部的搭子排期对齐摘要条：已导入搭子排期时展示「一起看 X 场 · 分开 Y 场」。
struct TimetableBuddyTopBanner: View {
    let buddy: BuddyTimetableSelection
    let summary: TimetableBuddyAlignment.Summary
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(TimetableStyle.mine)
                Text(BSLocalization.format("与 %@ 对齐", buddy.buddyName))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(TimetableStyle.foreground)
                Text(
                    BSLocalization.format(
                        "一起看 %1$lld 场 · 分开 %2$lld 场",
                        summary.together.count,
                        summary.mineOnly.count + summary.buddyOnly.count
                    )
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(TimetableStyle.muted)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(TimetableStyle.muted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.08), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("timetable.buddyBanner")
    }
}

/// 搭子排期对齐抽屉：复制我的排期口令 / 导入搭子口令，一眼看清汇合与拆夥时段。
struct TimetableBuddySheet: View {
    let showID: UUID
    let timetable: Timetable
    let timeZone: TimeZone

    @Environment(\.dismiss) private var dismiss
    @State private var extras = ShowExtrasStore.shared
    @State private var myName = ""
    @State private var pasteCode = ""
    @State private var copiedHint = false
    @State private var importError: String?

    private var allPerformances: [TimetablePerformance] {
        timetable.orderedDays.flatMap(\.performances)
    }

    private var buddy: BuddyTimetableSelection? {
        extras.buddyTimetable(for: showID)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let buddy {
                        let summary = TimetableBuddyAlignment.summarize(performances: allPerformances, buddy: buddy)
                        alignmentResultCard(buddy: buddy, summary: summary)
                    }
                    shareMyPicksCard
                    importBuddyCard
                }
                .padding(20)
            }
            .background(BSColor.Stage.background.ignoresSafeArea())
            .navigationTitle(BSLocalization.text("搭子排期对齐"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                BSChromeToolbarCloseButton(accessibilityLabel: "关闭") { dismiss() }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    private func alignmentResultCard(buddy: BuddyTimetableSelection, summary: TimetableBuddyAlignment.Summary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(BSLocalization.format("与 %@ 的排期对照", buddy.buddyName), systemImage: "person.2.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.foreground)
                Spacer()
                Button(BSLocalization.text("清除")) {
                    extras.setBuddyTimetable(nil, for: showID)
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(BSColor.Stage.muted)
            }

            HStack(spacing: 10) {
                statChip(title: BSLocalization.text("一起看"), count: summary.together.count, tint: TimetableStyle.mine)
                statChip(title: BSLocalization.text("我单独冲"), count: summary.mineOnly.count, tint: BSColor.Stage.foreground)
                statChip(title: BSLocalization.text("搭子想看"), count: summary.buddyOnly.count, tint: BSColor.Stage.heroWarmGold)
            }

            if !summary.together.isEmpty {
                slotGroup(title: BSLocalization.text("一起看 · 汇合场次"), items: summary.together, accent: TimetableStyle.mine)
            }
            if !summary.buddyOnly.isEmpty {
                slotGroup(title: BSLocalization.text("搭子想看 · 可拆夥"), items: summary.buddyOnly, accent: BSColor.Stage.heroWarmGold)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private func statChip(title: String, count: Int, tint: Color) -> some View {
        VStack(spacing: 3) {
            Text("\(count)")
                .font(.system(size: 20, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(BSColor.Stage.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    private func slotGroup(title: String, items: [TimetablePerformance], accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(accent)
            ForEach(items) { perf in
                HStack(spacing: 8) {
                    Text(BSDateFormat.clock(perf.startsAt, timeZone: timeZone))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(BSColor.Stage.muted)
                        .frame(width: 44, alignment: .leading)
                    Text(perf.artistName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(BSColor.Stage.foreground)
                        .lineLimit(1)
                    Spacer()
                    if let stageName = perf.stage?.name {
                        Text(stageName)
                            .font(.system(size: 11.5))
                            .foregroundStyle(BSColor.Stage.muted)
                            .lineLimit(1)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var shareMyPicksCard: some View {
        let interested = allPerformances.filter(\.isInterested)
        return VStack(alignment: .leading, spacing: 10) {
            Text(BSLocalization.text("发给搭子我的想看"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(BSColor.Stage.foreground)

            TextField(BSLocalization.text("你的昵称（可选）"), text: $myName)
                .font(.system(size: 14))
                .foregroundStyle(BSColor.Stage.foreground)
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))

            Button {
                let code = TimetableBuddyAlignment.encode(buddyName: myName, performances: allPerformances)
                UIPasteboard.general.string = code
                copiedHint = true
            } label: {
                Label(
                    copiedHint
                        ? BSLocalization.text("已复制排期口令，发给搭子粘贴即可")
                        : BSLocalization.format("复制我的排期口令（%lld 场想看）", interested.count),
                    systemImage: copiedHint ? "checkmark" : "doc.on.doc"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(BSPrimaryButtonStyle())
            .disabled(interested.isEmpty)
            .accessibilityIdentifier("timetable.buddy.copyCode")
        }
        .padding(16)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(BSColor.Stage.border, lineWidth: 1))
    }

    private var importBuddyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(BSLocalization.text("导入搭子的排期口令"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(BSColor.Stage.foreground)

            TextField(BSLocalization.text("粘贴 BEFORESHOW-PICKS|… 口令"), text: $pasteCode, axis: .vertical)
                .font(.system(size: 13))
                .foregroundStyle(BSColor.Stage.foreground)
                .lineLimit(2...4)
                .padding(12)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("timetable.buddy.pasteInput")

            if let importError {
                Text(importError)
                    .font(.system(size: 12))
                    .foregroundStyle(BSColor.Stage.live)
            }

            HStack(spacing: 10) {
                Button {
                    if let pasted = UIPasteboard.general.string {
                        pasteCode = pasted
                        importFromPaste()
                    }
                } label: {
                    Text(BSLocalization.text("粘贴并对齐"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(BSSecondaryButtonStyle())

                Button {
                    importFromPaste()
                } label: {
                    Text(BSLocalization.text("开始对照"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(BSPrimaryButtonStyle())
                .disabled(pasteCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("timetable.buddy.applyCode")
            }
        }
        .padding(16)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(BSColor.Stage.border, lineWidth: 1))
    }

    private func importFromPaste() {
        guard let decoded = TimetableBuddyAlignment.decode(pasteCode) else {
            importError = BSLocalization.text("没有识别到有效的搭子排期口令")
            return
        }
        importError = nil
        extras.setBuddyTimetable(decoded, for: showID)
        pasteCode = ""
    }
}
