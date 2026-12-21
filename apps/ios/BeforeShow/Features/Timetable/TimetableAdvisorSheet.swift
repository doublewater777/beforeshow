import SwiftData
import SwiftUI

/// 音乐节撞档排期建议页（全量免费，单层呈现，应用后一次返回时刻表）。
struct TimetableAdvisorSheet: View {
    let festivalName: String
    let day: TimetableDay
    let timeZone: TimeZone
    let excludingShowID: UUID?
    let onApply: ([UUID: Bool]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query private var allShows: [Show]

    @State private var recommendations: [TimetableClashRecommendation] = []
    @State private var isLoading = true

    private let advisor = TimetableAdvisorService()

    var body: some View {
        NavigationStack {
            ZStack {
                TimetableStyle.background.ignoresSafeArea()

                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(BSColor.Stage.foreground)
                        Text(BSLocalization.text("正在整理撞档排期…"))
                            .font(.system(size: 13))
                            .foregroundStyle(TimetableStyle.muted)
                    }
                } else if recommendations.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(TimetableStyle.muted)
                        Text(BSLocalization.text("当天暂无跨舞台撞档"))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(TimetableStyle.foreground)
                    }
                } else {
                    VStack(spacing: 0) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                headerRow
                                ForEach($recommendations) { $rec in
                                    clashCard(recommendation: $rec)
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.top, 12)
                            .padding(.bottom, 24)
                        }
                        .scrollIndicators(.hidden)

                        applyBar
                    }
                }
            }
            .navigationTitle(BSLocalization.text("撞档排期建议"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                BSChromeToolbarCloseButton { dismiss() }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            let snapshots = TimetableAdvisorService.snapshots(from: day)
            let signals = TimetableUserTasteSignals.build(
                from: allShows,
                excludingShowID: excludingShowID
            )
            recommendations = await advisor.advise(
                festivalName: festivalName,
                dayDate: day.date,
                timeZone: timeZone,
                performances: snapshots,
                signals: signals
            )
            isLoading = false
        }
    }

    private var headerRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(BSColor.Stage.accent)
            Text(BSLocalization.format("共发现 %lld 组撞档，点击可微调优先场次", recommendations.count))
                .font(.system(size: 12.5))
                .foregroundStyle(TimetableStyle.muted)
        }
        .padding(.horizontal, 2)
    }

    private func clashCard(recommendation: Binding<TimetableClashRecommendation>) -> some View {
        let rec = recommendation.wrappedValue
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(timeRangeText(start: rec.group.earliestStart, end: rec.group.latestEnd))
                    .font(TimetableStyle.mono(12, weight: .semibold))
                    .foregroundStyle(TimetableStyle.muted)
                Spacer()
                Text(BSLocalization.format("%lld 组撞档", rec.group.performances.count))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BSColor.Stage.accent)
            }

            VStack(spacing: 8) {
                ForEach(rec.group.performances) { perf in
                    let isChosen = perf.id == rec.chosenPerformanceID
                    Button {
                        withAnimation(.easeOut(duration: BSMotion.interface)) {
                            recommendation.wrappedValue.chosenPerformanceID = perf.id
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 16))
                                .foregroundStyle(isChosen ? BSColor.Stage.accent : TimetableStyle.muted.opacity(0.6))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(perf.artistName)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(TimetableStyle.foreground)
                                    .lineLimit(1)
                                Text("\(perf.stageName) · \(timeRangeText(start: perf.startsAt, end: perf.endsAt))")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(TimetableStyle.muted)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            isChosen
                                ? BSColor.Stage.accent.opacity(0.11)
                                : Color.white.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(
                                    isChosen ? BSColor.Stage.accent.opacity(0.45) : BSColor.Stage.border,
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(rec.reason)
                    .font(.system(size: 12))
                    .foregroundStyle(BSColor.Stage.foreground.opacity(0.85))
                if let tip = rec.splitTip {
                    Text(tip)
                        .font(.system(size: 11.5))
                        .foregroundStyle(TimetableStyle.muted)
                }
            }
            .padding(.top, 2)
        }
        .padding(14)
        .background(BSColor.Stage.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(BSColor.Stage.border, lineWidth: 1)
        )
    }

    private var applyBar: some View {
        Button {
            var updates: [UUID: Bool] = [:]
            for rec in recommendations {
                for perf in rec.group.performances {
                    updates[perf.id] = (perf.id == rec.chosenPerformanceID)
                }
            }
            onApply(updates)
            dismiss()
        } label: {
            Text(BSLocalization.text("应用到我的排期"))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(BSPrimaryButtonStyle())
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    private func timeRangeText(start: Date, end: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return "\(formatter.string(from: start))–\(formatter.string(from: end))"
    }
}

/// 时刻表顶部轻量撞档提示条（与 `TimetableBuddyTopBanner` 保持一致的胶囊视觉，避免底部 dock 拥挤）。
struct TimetableClashTopBanner: View {
    let clashCount: Int
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(BSColor.Stage.accent)
                Text(BSLocalization.format("%lld 组跨舞台撞档", clashCount))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(TimetableStyle.foreground)
                Text(BSLocalization.text("查看排期建议"))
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
            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .accessibilityIdentifier("timetable.topBanner.advisor")
    }
}
