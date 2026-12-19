import Foundation
import SwiftData

// MARK: - Footprint Archive Domain

struct FootprintRankItem: Identifiable, Equatable, Hashable {
    /// 默认用 name;同名不同实体的排行项(如不同城市的同名场馆)必须显式传 id。
    let id: String
    let name: String
    let count: Int

    init(name: String, count: Int, id: String? = nil) {
        self.id = id ?? name
        self.name = name
        self.count = count
    }
}

struct FootprintYearGroup: Identifiable {
    let year: Int
    let shows: [Show]
    var id: Int { year }
}

struct PreparedFootprint {
    let archive: FootprintArchiveSnapshot
    let covers: [UUID: FootprintCover]
}

struct FootprintArchiveSnapshot {
    let shows: [Show]
    let artists: [FootprintRankItem]
    let cities: [FootprintRankItem]
    let venues: [FootprintRankItem]
    let years: [FootprintYearGroup]
    /// 全部归档现场的观看时长合计(分钟),动态计算不持久化。
    let totalDurationMinutes: Int

    var firstShow: Show? { shows.last }
}

enum FootprintEmptyStateCopy {
    struct Content: Equatable {
        let title: String
        let message: String
        let actionTitle: String?
    }

    static func content(hasCurrentShow: Bool) -> Content {
        if hasCurrentShow {
            return Content(
                title: BSLocalization.text("散场后送你"),
                message: BSLocalization.text("这场结束后会收进足迹，\n第一张唱片现在就能先听。"),
                actionTitle: BSLocalization.text("添加现场")
            )
        }

        return Content(
            title: BSLocalization.text("这里会长出你的足迹"),
            message: BSLocalization.text("补进第一场看过的现场，\n场次、城市和回忆都会慢慢累积。"),
            actionTitle: BSLocalization.text("添加现场")
        )
    }
}

struct FootprintDetailDestination: Identifiable, Hashable {
    let show: Show

    let id: PersistentIdentifier

    init(show: Show) {
        self.show = show
        self.id = show.persistentModelID
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
enum FootprintArchiveBuilder {
    static func make(
        shows: [Show],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> FootprintArchiveSnapshot {
        let archived = shows
            .filter {
                guard $0.changeStatus != .canceled else { return false }
                let kind = CurrentShowTimeState(show: $0, calendar: calendar, now: now).kind
                return kind == .postShow || kind == .ended
            }
            .sorted { $0.effectiveDate > $1.effectiveDate }
        let grouped = Dictionary(grouping: archived) {
            $0.timingCalendar(fallback: calendar).component(.year, from: $0.effectiveDate)
        }
        let totalDurationMinutes = archived.reduce(0) { partial, show in
            let timeState = CurrentShowTimeState(show: show, calendar: calendar, now: now)
            guard let minutes = ShowDurationFormatter.minutes(for: show, timeState: timeState) else { return partial }
            return partial + minutes
        }

        return FootprintArchiveSnapshot(
            shows: archived,
            artists: FootprintArchiveRankingBuilder.artists(in: archived),
            cities: FootprintArchiveRankingBuilder.cities(in: archived).map { FootprintRankItem(name: $0.name, count: $0.count) },
            venues: FootprintArchiveRankingBuilder.venues(in: archived).map(\.rankItem),
            years: grouped.keys.sorted(by: >).map {
                FootprintYearGroup(year: $0, shows: grouped[$0] ?? [])
            },
            totalDurationMinutes: totalDurationMinutes
        )
    }
}

func footprintDayText(_ date: Date, calendar: Calendar = .current) -> String {
    let components = calendar.dateComponents([.month, .day], from: date)
    return String(format: "%02d.%02d", components.month ?? 0, components.day ?? 0)
}

func footprintFullDateText(_ date: Date, calendar: Calendar = .current) -> String {
    let components = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d.%02d.%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
}
