import Foundation

/// 单个时间段演出快照（纯值对象，与 SwiftData 模型解耦，便于单测和跨线程计算）。
struct TimetableAdvisorPerformanceSnapshot: Identifiable, Equatable, Sendable {
    let id: UUID
    let artistName: String
    let stageName: String
    let startsAt: Date
    let endsAt: Date
    let isInterested: Bool
}

/// 一组存在时间重叠的跨舞台演出集合。
struct TimetableClashGroup: Identifiable, Equatable, Sendable {
    let id: String
    let performances: [TimetableAdvisorPerformanceSnapshot]

    var earliestStart: Date {
        performances.map(\.startsAt).min() ?? Date.distantPast
    }

    var latestEnd: Date {
        performances.map(\.endsAt).max() ?? Date.distantPast
    }
}

/// 单个撞档组的推荐结果。
struct TimetableClashRecommendation: Identifiable, Equatable, Sendable {
    let group: TimetableClashGroup
    let originalRecommendedID: UUID
    var chosenPerformanceID: UUID
    let reason: String
    let splitTip: String?
    let usedAppleIntelligence: Bool

    var id: String { group.id }

    var isOverriddenByUser: Bool {
        chosenPerformanceID != originalRecommendedID
    }

    var chosenPerformance: TimetableAdvisorPerformanceSnapshot? {
        group.performances.first { $0.id == chosenPerformanceID }
    }

    var effectiveSplitTip: String? {
        guard isOverriddenByUser else { return splitTip }
        guard let chosen = chosenPerformance else { return nil }
        return TimetableClashAnalyzer.splitTip(for: group, chosen: chosen)
    }

    init(
        group: TimetableClashGroup,
        chosenPerformanceID: UUID,
        reason: String,
        splitTip: String?,
        usedAppleIntelligence: Bool
    ) {
        self.group = group
        self.originalRecommendedID = chosenPerformanceID
        self.chosenPerformanceID = chosenPerformanceID
        self.reason = reason
        self.splitTip = splitTip
        self.usedAppleIntelligence = usedAppleIntelligence
    }
}

/// 用户本地观演偏好摘要（仅从本地 Show 列表提取，不离端）。
struct TimetableUserTasteSignals: Equatable, Sendable {
    let seenCountByNormalizedArtist: [String: Int]
    let highestRatingByNormalizedArtist: [String: Int]
    let preferredArtistNames: [String]

    static func build(from shows: [Show], excludingShowID: UUID? = nil) -> TimetableUserTasteSignals {
        var seenCounts: [String: Int] = [:]
        var highestRatings: [String: Int] = [:]
        var displayNameByKey: [String: String] = [:]

        for show in shows where show.id != excludingShowID {
            let isHistorical = show.endedAt != nil || show.wasAddedAsHistorical == true
            for name in show.artistNames {
                let key = Self.normalize(name)
                guard !key.isEmpty else { continue }
                if displayNameByKey[key] == nil {
                    displayNameByKey[key] = name
                }
                if isHistorical {
                    seenCounts[key, default: 0] += 1
                }
                if let rating = show.rating {
                    highestRatings[key] = max(highestRatings[key] ?? 0, rating)
                }
            }
        }

        let rankedKeys = displayNameByKey.keys.sorted { lhs, rhs in
            let lhsScore = (highestRatings[lhs] ?? 0) * 10 + (seenCounts[lhs] ?? 0) * 3
            let rhsScore = (highestRatings[rhs] ?? 0) * 10 + (seenCounts[rhs] ?? 0) * 3
            if lhsScore != rhsScore { return lhsScore > rhsScore }
            return (displayNameByKey[lhs] ?? "") < (displayNameByKey[rhs] ?? "")
        }
        return TimetableUserTasteSignals(
            seenCountByNormalizedArtist: seenCounts,
            highestRatingByNormalizedArtist: highestRatings,
            preferredArtistNames: rankedKeys.compactMap { displayNameByKey[$0] }
        )
    }

    func seenCount(for artistName: String) -> Int {
        seenCountByNormalizedArtist[Self.normalize(artistName)] ?? 0
    }

    func highestRating(for artistName: String) -> Int? {
        highestRatingByNormalizedArtist[Self.normalize(artistName)]
    }

    static func normalize(_ raw: String) -> String {
        raw.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// 纯算法层：识别跨舞台撞档群组 + 生成确定性规则兜底推荐。
enum TimetableClashAnalyzer {
    /// 识别某天内所有包含跨舞台重叠演出的连通分组（至少 2 场且涉及 ≥ 2 个舞台）。
    static func clashGroups(from performances: [TimetableAdvisorPerformanceSnapshot]) -> [TimetableClashGroup] {
        let sorted = performances.sorted { lhs, rhs in
            if lhs.startsAt != rhs.startsAt { return lhs.startsAt < rhs.startsAt }
            if lhs.endsAt != rhs.endsAt { return lhs.endsAt < rhs.endsAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        guard sorted.count >= 2 else { return [] }

        var groups: [[TimetableAdvisorPerformanceSnapshot]] = []
        var current: [TimetableAdvisorPerformanceSnapshot] = []
        var currentMaxEnd = Date.distantPast

        for item in sorted {
            if current.isEmpty {
                current = [item]
                currentMaxEnd = item.endsAt
            } else if item.startsAt < currentMaxEnd {
                current.append(item)
                currentMaxEnd = max(currentMaxEnd, item.endsAt)
            } else {
                groups.append(current)
                current = [item]
                currentMaxEnd = item.endsAt
            }
        }
        if !current.isEmpty {
            groups.append(current)
        }

        return groups.enumerated().compactMap { index, members in
            guard members.count >= 2 else { return nil }
            let distinctStages = Set(members.map(\.stageName))
            guard distinctStages.count >= 2 else { return nil }
            return TimetableClashGroup(id: "clash-\(index + 1)", performances: members)
        }
    }

    /// 规则兜底：严格尊重用户唯一已勾「想看」；否则按「历史高分 / 还没看过的新鲜度 / 时长完整度」打分。
    static func fallbackRecommendation(
        for group: TimetableClashGroup,
        signals: TimetableUserTasteSignals
    ) -> TimetableClashRecommendation {
        let locked = group.performances.filter(\.isInterested)
        if locked.count == 1, let mustSee = locked.first {
            return TimetableClashRecommendation(
                group: group,
                chosenPerformanceID: mustSee.id,
                reason: BSLocalization.text("保留你已标记的想看场次"),
                splitTip: splitTip(for: group, chosen: mustSee),
                usedAppleIntelligence: false
            )
        }

        let ranked = group.performances.sorted { lhs, rhs in
            let lScore = score(lhs, signals: signals)
            let rScore = score(rhs, signals: signals)
            if lScore != rScore { return lScore > rScore }
            return lhs.startsAt < rhs.startsAt
        }
        let chosen = ranked.first ?? group.performances[0]
        let reason: String
        if let rating = signals.highestRating(for: chosen.artistName), rating >= 4 {
            reason = BSLocalization.text("你给过这场艺人高分，优先看完整场")
        } else if signals.seenCount(for: chosen.artistName) == 0,
                  group.performances.contains(where: { signals.seenCount(for: $0.artistName) > 0 }) {
            reason = BSLocalization.text("还没看过这组现场，适合优先打卡")
        } else if chosen.isInterested {
            reason = BSLocalization.text("在你的想看列表里，优先保留")
        } else {
            reason = BSLocalization.text("时段更完整，方便前后衔接其他舞台")
        }

        return TimetableClashRecommendation(
            group: group,
            chosenPerformanceID: chosen.id,
            reason: reason,
            splitTip: splitTip(for: group, chosen: chosen),
            usedAppleIntelligence: false
        )
    }

    /// 校验并合并端侧 Apple 智能产出的决定：非法 slotID 或违背用户唯一锁定场次时强制回退。
    static func mergeDecisions(
        groups: [TimetableClashGroup],
        decisions: [TimetableAdvisorDecision]?,
        signals: TimetableUserTasteSignals
    ) -> [TimetableClashRecommendation] {
        let decisionBySlotID = Dictionary(
            (decisions ?? []).map { ($0.chosenSlotID, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        return groups.map { group in
            let fallback = fallbackRecommendation(for: group, signals: signals)
            let locked = group.performances.filter(\.isInterested)

            // 找到端侧命中本组某个真实 performance 的建议
            guard let matched = group.performances.first(where: { decisionBySlotID[$0.id.uuidString] != nil }),
                  let decision = decisionBySlotID[matched.id.uuidString],
                  !decision.reason.isEmpty else {
                return fallback
            }
            // 硬约束：用户只锁定了 1 场想看时，端侧建议不得推翻用户必看。
            if locked.count == 1, locked[0].id != matched.id {
                return fallback
            }
            return TimetableClashRecommendation(
                group: group,
                chosenPerformanceID: matched.id,
                reason: decision.reason,
                splitTip: decision.splitTip ?? fallback.splitTip,
                usedAppleIntelligence: true
            )
        }
    }

    private static func score(
        _ item: TimetableAdvisorPerformanceSnapshot,
        signals: TimetableUserTasteSignals
    ) -> Int {
        var total = 0
        if item.isInterested { total += 50 }
        if let rating = signals.highestRating(for: item.artistName) {
            total += rating * 10
        }
        if signals.seenCount(for: item.artistName) == 0 {
            total += 6
        }
        let minutes = Int(item.endsAt.timeIntervalSince(item.startsAt) / 60)
        total += min(minutes / 10, 8)
        return total
    }

    /// 计算「应用到我的排期」应更新的 `isInterested` 映射：
    /// 选中场次置 true，仅与选中场次**真实时间重叠**的同组场次置 false，绝不误清空链式组中无重叠的场次。
    static func interestedUpdates(
        for recommendations: [TimetableClashRecommendation]
    ) -> [UUID: Bool] {
        var updates: [UUID: Bool] = [:]
        for rec in recommendations {
            guard let chosen = rec.chosenPerformance else { continue }
            updates[chosen.id] = true
            for perf in rec.group.performances where perf.id != chosen.id {
                let overlapsChosen = perf.startsAt < chosen.endsAt && chosen.startsAt < perf.endsAt
                if overlapsChosen && updates[perf.id] != true {
                    updates[perf.id] = false
                }
            }
        }
        return updates
    }

    static func splitTip(
        for group: TimetableClashGroup,
        chosen: TimetableAdvisorPerformanceSnapshot
    ) -> String? {
        guard let other = group.performances.first(where: {
            $0.id != chosen.id && $0.startsAt < chosen.endsAt && chosen.startsAt < $0.endsAt
        }) else {
            return nil
        }
        let overlapStart = max(chosen.startsAt, other.startsAt)
        let overlapEnd = min(chosen.endsAt, other.endsAt)
        let overlapMinutes = Int(overlapEnd.timeIntervalSince(overlapStart) / 60)
        let otherDuration = Int(other.endsAt.timeIntervalSince(other.startsAt) / 60)
        guard overlapMinutes > 0, otherDuration - overlapMinutes >= 15 else { return nil }
        if other.endsAt > chosen.endsAt {
            return BSLocalization.format("散场后可顺路赶去「%@」看尾声", other.artistName)
        }
        if other.startsAt < chosen.startsAt {
            return BSLocalization.format("开场前可先去「%@」听前段", other.artistName)
        }
        return nil
    }
}
