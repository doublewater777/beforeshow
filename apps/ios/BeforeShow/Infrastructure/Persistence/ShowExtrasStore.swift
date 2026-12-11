import Foundation
import Observation

/// 搭子在音乐节时刻表里勾出的想看场次，用于本机「一起看 / 分开冲」对照。
struct BuddyTimetableSelection: Codable, Equatable, Sendable {
    var buddyName: String
    /// 归一化后的「艺人名|开演时间」键集合，便于跨设备匹配同一场演出。
    var slotKeys: [String]
}

/// 挂在单场演出上的轻量扩展状态（座位/检票口、待开票时间、现场最爱曲目、搭子排期对照、散场精选相册照片）。
/// 单独落在 UserDefaults，零 SwiftData 迁移风险，同时保证线上旧数据平滑兼容。
struct ShowExtrasRecord: Codable, Equatable, Sendable {
    var seatNote: String?
    var onSaleAt: Date?
    var favoriteTrackTitles: [String] = []
    var buddyTimetable: BuddyTimetableSelection?
    var dispersalPhotoAssetIDs: [String] = []

    var isEmpty: Bool {
        (seatNote?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            && onSaleAt == nil
            && favoriteTrackTitles.isEmpty
            && buddyTimetable == nil
            && dispersalPhotoAssetIDs.isEmpty
    }
}

@MainActor
@Observable
final class ShowExtrasStore {
    static let shared = ShowExtrasStore()
    static let storageKey = "beforeshow.showExtras.v1"

    private let defaults: UserDefaults
    private(set) var records: [UUID: ShowExtrasRecord] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.records = Self.load(from: defaults)
    }

    func record(for showID: UUID) -> ShowExtrasRecord {
        records[showID] ?? ShowExtrasRecord()
    }

    // MARK: - Seat & Gate

    func seatNote(for showID: UUID) -> String? {
        let trimmed = record(for: showID).seatNote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    func setSeatNote(_ note: String?, for showID: UUID) {
        let cleaned = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate(showID) { $0.seatNote = (cleaned?.isEmpty == false) ? cleaned : nil }
    }

    // MARK: - On-Sale Countdown

    func onSaleAt(for showID: UUID) -> Date? {
        record(for: showID).onSaleAt
    }

    func isAwaitingOnSale(showID: UUID, now: Date = Date()) -> Bool {
        guard let onSaleAt = onSaleAt(for: showID) else { return false }
        return onSaleAt > now
    }

    func setOnSaleAt(_ date: Date?, for showID: UUID) {
        mutate(showID) { $0.onSaleAt = date }
    }

    func markTicketSecured(for showID: UUID) {
        mutate(showID) { $0.onSaleAt = nil }
    }

    // MARK: - Favorite Live Tracks

    func favoriteTrackTitles(for showID: UUID) -> [String] {
        record(for: showID).favoriteTrackTitles
    }

    func isFavoriteTrack(_ title: String, for showID: UUID) -> Bool {
        let target = Self.normalizeTrackKey(title)
        return favoriteTrackTitles(for: showID).contains { Self.normalizeTrackKey($0) == target }
    }

    @discardableResult
    func toggleFavoriteTrack(_ title: String, for showID: UUID) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let target = Self.normalizeTrackKey(trimmed)
        var added = false
        mutate(showID) { record in
            if let idx = record.favoriteTrackTitles.firstIndex(where: { Self.normalizeTrackKey($0) == target }) {
                record.favoriteTrackTitles.remove(at: idx)
                added = false
            } else {
                record.favoriteTrackTitles.append(trimmed)
                // 保持精选克制：最多保留 5 首现场最爱
                if record.favoriteTrackTitles.count > 5 {
                    record.favoriteTrackTitles.removeFirst(record.favoriteTrackTitles.count - 5)
                }
                added = true
            }
        }
        return added
    }

    // MARK: - Buddy Timetable Alignment

    func buddyTimetable(for showID: UUID) -> BuddyTimetableSelection? {
        record(for: showID).buddyTimetable
    }

    func setBuddyTimetable(_ selection: BuddyTimetableSelection?, for showID: UUID) {
        mutate(showID) { $0.buddyTimetable = selection }
    }

    // MARK: - Dispersal Selected Photos

    func dispersalPhotoAssetIDs(for showID: UUID) -> [String] {
        record(for: showID).dispersalPhotoAssetIDs
    }

    func setDispersalPhotoAssetIDs(_ ids: [String], for showID: UUID) {
        let unique = Array(NSOrderedSet(array: ids).compactMap { $0 as? String }.prefix(3))
        mutate(showID) { $0.dispersalPhotoAssetIDs = unique }
    }

    // MARK: - Cleanup

    func removeExtras(for showID: UUID) {
        records.removeValue(forKey: showID)
        persist()
    }

    // MARK: - Internal

    private func mutate(_ showID: UUID, _ update: (inout ShowExtrasRecord) -> Void) {
        var current = records[showID] ?? ShowExtrasRecord()
        update(&current)
        if current.isEmpty {
            records.removeValue(forKey: showID)
        } else {
            records[showID] = current
        }
        persist()
    }

    private func persist() {
        let keyed = Dictionary(uniqueKeysWithValues: records.map { ($0.key.uuidString, $0.value) })
        guard let data = try? JSONEncoder().encode(keyed) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    private static func load(from defaults: UserDefaults) -> [UUID: ShowExtrasRecord] {
        guard let data = defaults.data(forKey: storageKey),
              let raw = try? JSONDecoder().decode([String: ShowExtrasRecord].self, from: data) else {
            return [:]
        }
        var mapped: [UUID: ShowExtrasRecord] = [:]
        for (key, value) in raw {
            if let uuid = UUID(uuidString: key) {
                mapped[uuid] = value
            }
        }
        return mapped
    }

    private static func normalizeTrackKey(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
