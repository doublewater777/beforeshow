import SwiftUI

/// User-facing copy for timetable validation failures.
enum TimetableReviewIssues {
    static func message(for error: TimetableValidationError) -> String {
        switch error {
        case .emptyArtistName: "请输入艺人名称"
        case .invalidPerformanceInterval: "结束时间需要晚于开始时间"
        case .emptyStageName: "请输入舞台名称"
        case .invalidDayDate: "演出开始日期与当天不一致"
        case .overlappingDays: "结束时间与下一天的演出重叠"
        case .emptyTimetable, .emptyDay, .emptyStage: "请至少保留一场演出"
        case .invalidTimeZone, .duplicateIdentity, .alreadyOwned: "时刻表数据无效，请重新导入"
        }
    }
}

struct TimetableDateField: View {
    let title: String
    @Binding var selection: Date
    let timeZone: TimeZone

    var body: some View {
        DatePicker(title, selection: $selection, displayedComponents: .date)
            .datePickerStyle(.compact)
            .font(BSFont.body)
            .foregroundStyle(TimetableStyle.foreground)
            .tint(TimetableStyle.mine)
            .environment(\.timeZone, timeZone)
            .environment(\.calendar, calendar)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// The artist at the top of a set card: avatar and name open the shared artist page.
struct TimetableInspectorArtistHeader: View {
    let performance: TimetablePerformance
    let avatarURL: URL?
    let activeTrackTitle: String?

    private var reference: ArtistReference {
        ArtistReference(name: performance.artistName, appleMusicArtistID: performance.appleMusicArtistID, avatarURL: avatarURL)
    }

    var body: some View {
        NavigationLink {
            ArtistProfileView(reference: reference)
        } label: {
            HStack(spacing: 14) {
                TimetableArtistAvatar(name: performance.artistName, url: avatarURL, size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(performance.artistName)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(TimetableStyle.foreground)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(TimetableStyle.dim)
                    }
                    if let trackTitle = activeTrackTitle {
                        Label(BSLocalization.format("正在试听 · %@", trackTitle), systemImage: "music.note")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(TimetableStyle.mine)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else if let id = performance.appleMusicArtistID, !id.isEmpty {
                        Label(BSLocalization.text("已关联 Apple Music"), systemImage: "checkmark.seal.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(TimetableStyle.mine)
                    } else {
                        Text(BSLocalization.text("未关联音乐库"))
                            .font(.system(size: 12))
                            .foregroundStyle(TimetableStyle.dim)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct TimetableErrorBanner: View {
    @Binding var message: String?

    var body: some View {
        if let text = message {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(TimetableStyle.attention)
                Text(text)
                    .font(BSFont.caption.weight(.medium))
                    .foregroundStyle(TimetableStyle.foreground)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(Color(red: 0.16, green: 0.16, blue: 0.18).opacity(0.96))
                    .shadow(color: Color.black.opacity(0.35), radius: 10, y: 4)
            )
            .overlay(Capsule().strokeBorder(TimetableStyle.attention.opacity(0.35), lineWidth: 1))
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
            .onTapGesture { dismiss() }
            .task(id: text) {
                try? await Task.sleep(for: .seconds(3.5))
                dismiss()
            }
        }
    }

    private func dismiss() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { message = nil }
    }
}

struct TimetablePreviewPlayButton: View {
    let performanceID: UUID
    let artistName: String
    let artistID: String?
    var diameter: CGFloat = 44
    var isDisabled: Bool = false

    private var isPlaying: Bool { TimetablePreviewPlayer.shared.isPlaying(performanceID: performanceID) }
    private var isLoading: Bool { TimetablePreviewPlayer.shared.isLoading(performanceID: performanceID) }

    var body: some View {
        Button {
            TimetablePreviewPlayer.shared.toggle(performanceID: performanceID, artistName: artistName, artistID: artistID)
        } label: {
            ZStack {
                Circle()
                    .fill(isPlaying ? TimetableStyle.mine.opacity(0.26) : Color.white.opacity(0.13))
                    .frame(width: diameter, height: diameter)
                if isLoading {
                    ProgressView().controlSize(.small).tint(.white)
                } else if isPlaying {
                    Image(systemName: "pause.fill")
                        .font(.system(size: diameter * 0.36, weight: .bold))
                        .foregroundStyle(TimetableStyle.mine)
                } else {
                    Image(systemName: TimetablePreviewPlayer.shared.failedPerformanceID == performanceID ? "arrow.clockwise" : "play.fill")
                        .font(.system(size: diameter * 0.34, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: 1)
                }
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.35 : 1)
        .accessibilityLabel(BSLocalization.text(isPlaying ? "暂停试听" : "试听"))
    }
}

struct TimetableStagePickerSection: View {
    let stages: [TimetableStage]
    let selectedStageID: UUID?
    var enclosedInCard: Bool = true
    let onSelect: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(BSLocalization.text("所属舞台"))
                .font(.system(size: 13, weight: enclosedInCard ? .medium : .semibold))
                .foregroundStyle(TimetableStyle.muted)
                .padding(.horizontal, enclosedInCard ? 4 : 0)

            if enclosedInCard {
                Group {
                    if stages.count <= 3 {
                        HStack(spacing: 6) {
                            ForEach(stages) { stage in
                                stageChip(stage, expanded: true)
                            }
                        }
                        .padding(8)
                    } else {
                        scrollableChips.padding(.horizontal, 12).padding(.vertical, 10)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(TimetableStyle.card))
            } else {
                scrollableChips
            }
        }
    }

    private var scrollableChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(stages) { stage in stageChip(stage, expanded: false) }
            }
        }
    }

    private func stageChip(_ stage: TimetableStage, expanded: Bool) -> some View {
        let isSelected = selectedStageID == stage.id
        let color = TimetableStageLight.color(stage.sortOrder)
        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { onSelect(stage.id) }
        } label: {
            HStack(spacing: 6) {
                TimetableStageLight.marker(stage.sortOrder).fill(color).frame(width: 8, height: 8)
                Text(stage.name)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .lineLimit(expanded ? 1 : nil)
            }
            .frame(maxWidth: expanded ? .infinity : nil)
            .padding(.horizontal, expanded ? 0 : 14)
            .padding(.vertical, expanded ? 9 : 8)
            .background {
                if expanded {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? color.opacity(0.18) : Color.white.opacity(0.04))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? color.opacity(0.6) : .clear, lineWidth: 1))
                } else {
                    Capsule()
                        .fill(isSelected ? color.opacity(0.2) : Color.white.opacity(0.06))
                        .overlay(Capsule().strokeBorder(isSelected ? color.opacity(0.8) : Color.white.opacity(0.1), lineWidth: 1))
                }
            }
            .foregroundStyle(isSelected ? TimetableStyle.foreground : TimetableStyle.muted)
        }
        .buttonStyle(.plain)
    }
}

@MainActor
enum TimetableArtistSearchHelper {
    static func search(
        query rawName: String,
        linker: TimetableArtistLinker,
        shouldContinue: () -> Bool,
        allowsAutoConnect: Bool,
        onSavedCandidates: ([RecognizedArtist]) -> Void,
        onResults: ([RecognizedArtist]) -> Void,
        onAutoConnect: (RecognizedArtist) -> Void,
        onFailure: (ArtistSearchFailureMessage) -> Void
    ) async {
        let query = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        onSavedCandidates(ArtistNameMatching.searchCandidates(linker.savedCandidates(for: query)))
        do {
            try await Task.sleep(for: .milliseconds(350))
            let results = try await linker.candidates(for: query)
            try Task.checkCancellation()
            guard shouldContinue() else { return }
            onResults(results)
            if allowsAutoConnect, let match = ArtistNameMatching.matchForTypedName(query, among: results) {
                onAutoConnect(match)
            }
        } catch {
            guard !Task.isCancelled else { return }
            onFailure(ArtistSearchFailureMessage(error: error))
        }
    }
}
