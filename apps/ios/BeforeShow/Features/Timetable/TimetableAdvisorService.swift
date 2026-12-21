import Foundation

/// 编排音乐节撞档排期建议：提取本地口味信号 → 调用端侧 Apple 智能（可用时）→ 校验并兜底。
struct TimetableAdvisorService: Sendable {
    var engine: any OnDeviceTimetableAdvising = LiveOnDeviceTimetableAdvisorEngine()

    func advise(
        festivalName: String,
        dayDate: Date,
        timeZone: TimeZone,
        performances: [TimetableAdvisorPerformanceSnapshot],
        signals: TimetableUserTasteSignals,
        languageCode: String = Locale.preferredLanguages.first ?? "zh-Hans"
    ) async -> [TimetableClashRecommendation] {
        let groups = TimetableClashAnalyzer.clashGroups(from: performances)
        guard !groups.isEmpty else { return [] }

        let timeFormatter = DateFormatter()
        timeFormatter.timeZone = timeZone
        timeFormatter.dateFormat = "HH:mm"

        let dayFormatter = DateFormatter()
        dayFormatter.timeZone = timeZone
        dayFormatter.dateFormat = "yyyy-MM-dd"

        let inputs: [TimetableAdvisorClashGroupInput] = groups.map { group in
            let lockedCount = group.performances.filter(\.isInterested).count
            let slots = group.performances.map { perf in
                TimetableAdvisorSlotInput(
                    slotID: perf.id.uuidString,
                    artistName: perf.artistName,
                    stageName: perf.stageName,
                    startHHmm: timeFormatter.string(from: perf.startsAt),
                    endHHmm: timeFormatter.string(from: perf.endsAt),
                    isLockedByUser: lockedCount == 1 && perf.isInterested,
                    seenBefore: signals.seenCount(for: perf.artistName) > 0,
                    highestRating: signals.highestRating(for: perf.artistName),
                    familiarityScore: signals.highestRating(for: perf.artistName) ?? (perf.isInterested ? 3 : 0)
                )
            }
            return TimetableAdvisorClashGroupInput(groupID: group.id, slots: slots)
        }

        let decisions = await engine.advise(
            festivalName: festivalName,
            dayLabel: dayFormatter.string(from: dayDate),
            clashGroups: inputs,
            preferredArtists: signals.preferredArtistNames,
            languageCode: languageCode
        )

        return TimetableClashAnalyzer.mergeDecisions(
            groups: groups,
            decisions: decisions,
            signals: signals
        )
    }

    static func snapshots(from day: TimetableDay) -> [TimetableAdvisorPerformanceSnapshot] {
        day.performances.map { performance in
            TimetableAdvisorPerformanceSnapshot(
                id: performance.id,
                artistName: performance.artistName,
                stageName: performance.stage?.name ?? "",
                startsAt: performance.startsAt,
                endsAt: performance.endsAt,
                isInterested: performance.isInterested
            )
        }
    }
}
