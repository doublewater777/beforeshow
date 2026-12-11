import Foundation

enum ShowDraftSource: String, Equatable {
    case manual
    case screenshotOCR
    case link
    case approvedCatalog
    case calendar
}

enum ShowDraftField: String, Equatable, Hashable, CaseIterable {
    case name
    case date
    case startTime
    case city
    case venueName
    case artist
}

struct ShowDraft: Equatable {
    var name: String
    var date: Date
    var startTime: Date?
    var endDate: Date?
    var endTime: Date?
    var timeZoneSecondsFromGMT: Int?
    var endTimeZoneSecondsFromGMT: Int?
    var timeZoneIdentifier: String?
    var endTimeZoneIdentifier: String?
    var city: String
    var venueName: String
    var venueAddress: String
    /// 多个艺人槽位,每行带自己的头像 URL(`nil` 表示未识别)。
    var artists: [ArtistSlot] = []
    private var confirmedArtistNamesByID: [String: Set<String>] = [:]
    var coverImageURL: String
    var sourceURL: String? = nil
    /// 政务批文短 ID（仅在从过审快报码预填时携带，用于保存现场后静默同步报批歌单，不进 SwiftData 表）。
    var approvalID: String? = nil
    var source: ShowDraftSource
    /// 识别导入成功写入的字段（仅 screenshotOCR / link 来源有意义，手动与编辑流为空）。
    var recognizedFields: Set<ShowDraftField>
    /// 新建时一并写入的同行；编辑流不经过这里。
    var companionNames: [String] = []
    var creationOrigin: ShowCreationOrigin = .user

    var analyticsMethod: String {
        if approvalID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false || source == .approvedCatalog {
            return "approved_catalog"
        }
        switch source {
        case .manual: return "manual"
        case .screenshotOCR: return "screenshot"
        case .link: return "link"
        case .approvedCatalog: return "approved_catalog"
        case .calendar: return "calendar"
        }
    }

    init(
        name: String = "",
        date: Date = Date(),
        startTime: Date? = nil,
        endDate: Date? = nil,
        endTime: Date? = nil,
        timeZoneSecondsFromGMT: Int? = nil,
        endTimeZoneSecondsFromGMT: Int? = nil,
        timeZoneIdentifier: String? = nil,
        endTimeZoneIdentifier: String? = nil,
        city: String = "",
        venueName: String = "",
        venueAddress: String = "",
        artists: [ArtistSlot] = [],
        coverImageURL: String = "",
        sourceURL: String? = nil,
        source: ShowDraftSource = .manual,
        recognizedFields: Set<ShowDraftField> = []
    ) {
        self.name = name
        self.date = date
        self.startTime = startTime
        self.endDate = endDate
        self.endTime = endTime
        self.timeZoneSecondsFromGMT = timeZoneSecondsFromGMT
        self.endTimeZoneSecondsFromGMT = endTimeZoneSecondsFromGMT
        self.timeZoneIdentifier = timeZoneIdentifier
        self.endTimeZoneIdentifier = endTimeZoneIdentifier
        self.city = city
        self.venueName = venueName
        self.venueAddress = venueAddress
        self.artists = Show.normalizedArtistSlots(artists)
        self.coverImageURL = coverImageURL
        self.sourceURL = sourceURL
        self.source = source
        self.recognizedFields = recognizedFields
    }

    init(show: Show) {
        self.init(
            name: show.name,
            date: show.date,
            startTime: show.startTime,
            endDate: show.endDate,
            endTime: show.endTime,
            timeZoneSecondsFromGMT: show.timeZoneSecondsFromGMT,
            endTimeZoneSecondsFromGMT: show.endTimeZoneSecondsFromGMT,
            timeZoneIdentifier: show.timeZoneIdentifier,
            endTimeZoneIdentifier: show.endTimeZoneIdentifier,
            city: show.city ?? "",
            venueName: show.venueName ?? "",
            venueAddress: show.venueAddress ?? "",
            artists: show.artists,
            coverImageURL: show.coverImageURL ?? "",
            sourceURL: show.sourceURL,
            source: .manual
        )
        for slot in artists {
            if let id = AppleMusicArtistIdentity.artistID(for: slot) {
                confirmedArtistNamesByID[id, default: []].insert(ArtistNameMatching.normalized(slot.name))
            }
        }
    }

    mutating func updateArtistName(_ name: String, at index: Int) {
        guard artists.indices.contains(index), artists[index].name != name else { return }
        artists[index].name = name
        artists[index].avatarURL = nil
        artists[index].appleMusicURL = nil
        artists[index].appleMusicArtistID = nil
        artists[index].albumArtworkURL = nil
    }

    mutating func attachArtistIdentity(_ artist: RecognizedArtist, at index: Int) {
        // The picker or automatic matcher has already selected this identity.
        // Async callers check the original slot before applying the result.
        guard artists.indices.contains(index) else { return }
        if AppleMusicArtistIdentity.artistID(for: artists[index]) != artist.id {
            artists[index].albumArtworkURL = nil
        }
        artists[index].adoptAppleMusicIdentity(artist)
        confirmedArtistNamesByID[artist.id, default: []].insert(ArtistNameMatching.normalized(artists[index].name))
    }

    func hasConfirmedArtistIdentity(_ slot: ArtistSlot) -> Bool {
        guard let id = AppleMusicArtistIdentity.artistID(for: slot) else { return false }
        return confirmedArtistNamesByID[id]?.contains(ArtistNameMatching.normalized(slot.name)) == true
    }

    func makeShow() throws -> Show {
        let prepared = try Show.prepared(from: self)
        return try Show(
            name: prepared.name,
            date: prepared.date,
            startTime: prepared.startTime,
            endDate: prepared.endDate,
            endTime: prepared.endTime,
            timeZoneSecondsFromGMT: prepared.timeZoneSecondsFromGMT,
            endTimeZoneSecondsFromGMT: prepared.endTimeZoneSecondsFromGMT,
            timeZoneIdentifier: prepared.timeZoneIdentifier,
            endTimeZoneIdentifier: prepared.endTimeZoneIdentifier,
            city: prepared.city,
            venueName: prepared.venueName,
            venueAddress: prepared.venueAddress,
            artists: prepared.artists,
            coverImageURL: prepared.coverImageURL,
            sourceURL: prepared.sourceURL,
            companionNames: companionNames,
            creationOrigin: creationOrigin
        )
    }

    func hasValidEndTime(calendar: Calendar = .current) -> Bool {
        guard let startTime else { return false }
        let eventCalendar = timingCalendar(fallback: calendar)
        return Show.hasValidEndTime(
            date: date,
            startTime: startTime,
            endDate: endDate,
            endTime: endTime,
            calendar: eventCalendar,
            endCalendar: endTimingCalendar(fallback: calendar)
        )
    }

    func timingCalendar(fallback: Calendar = .current) -> Calendar {
        if let timeZoneIdentifier,
           let timeZone = TimeZone(identifier: timeZoneIdentifier) {
            var calendar = fallback
            calendar.timeZone = timeZone
            return calendar
        }
        guard let timeZoneSecondsFromGMT,
              let timeZone = TimeZone(secondsFromGMT: timeZoneSecondsFromGMT) else {
            return fallback
        }
        var calendar = fallback
        calendar.timeZone = timeZone
        return calendar
    }

    func endTimingCalendar(fallback: Calendar = .current) -> Calendar {
        Show.timingCalendar(
            timeZoneIdentifier: endTimeZoneIdentifier ?? timeZoneIdentifier,
            timeZoneSecondsFromGMT: endTimeZoneSecondsFromGMT ?? timeZoneSecondsFromGMT,
            fallback: fallback
        )
    }

    func mergedTime(_ time: Date, into day: Date, calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: time)
        return calendar.date(
            bySettingHour: components.hour ?? 0,
            minute: components.minute ?? 0,
            second: components.second ?? 0,
            of: calendar.startOfDay(for: day)
        ) ?? day
    }

    /// 结束日期还是开场当天、结束时刻却不晚于开场时，按跨午夜处理顺延一天
    /// （20:00 开场、00:30 散场）；用户已选更晚的日期时原样保留。
    func resolvedEndDay(requested: Date, endClock: Date, startClock: Date) -> Date {
        let calendar = timingCalendar()
        let endCalendar = endTimingCalendar()
        let startDay = calendar.startOfDay(for: date)
        let endDay = max(endCalendar.startOfDay(for: requested), startDay)
        guard endDay == startDay else { return endDay }
        let start = mergedTime(startClock, into: startDay, calendar: calendar)
        let end = mergedTime(endClock, into: endDay, calendar: endCalendar)
        guard end <= start else { return endDay }
        return endCalendar.date(byAdding: .day, value: 1, to: endDay) ?? endDay
    }
}

extension ShowDraft {
    mutating func enrichArtists(from incoming: ShowDraft) {
        guard !incoming.artists.isEmpty else { return }
        artists = incoming.artists
        confirmedArtistNamesByID = incoming.confirmedArtistNamesByID
    }

    /// 把识别 / 链接解析的 `incoming` 草稿合并进 `self`,跳过用户已手改的字段。
    /// 首次 import（`userEdited` 为空）等价于旧的 `draft = incoming` 整段替换;
    /// 二次 import 时用户已手改的部分会被保护,避免 OCR / link 偷偷冲掉输入。
    /// `recognizedFields` 取并集后减去 `userEdited` —— 用户接管后「已识别」描边消失。
    mutating func mergeRespectingUserEdits(
        from incoming: ShowDraft,
        userEdited: Set<ShowDraftField>
    ) {
        if !userEdited.contains(.name), !incoming.name.isEmpty {
            name = incoming.name
        }
        if !userEdited.contains(.date) {
            date = incoming.date
            recognizedFields.remove(.date)
        }
        if !userEdited.contains(.startTime) {
            startTime = incoming.startTime
        }
        if !userEdited.contains(.city), !incoming.city.isEmpty {
            city = incoming.city
        }
        if !userEdited.contains(.venueName), !incoming.venueName.isEmpty {
            venueName = incoming.venueName
        }
        if !userEdited.contains(.artist) {
            // OCR / link 没识别出艺人时保留本地已有艺人数组,只在识别出艺人时整段覆盖。
            if !incoming.artists.isEmpty {
                artists = incoming.artists
                confirmedArtistNamesByID = incoming.confirmedArtistNamesByID
            }
        }
        // 时间字段不直接对应 ShowDraftField,跟着 startTime / date 走同样的开关。
        if !userEdited.contains(.startTime) {
            endDate = incoming.endDate
            endTime = incoming.endTime
            timeZoneSecondsFromGMT = incoming.timeZoneSecondsFromGMT
            endTimeZoneSecondsFromGMT = incoming.endTimeZoneSecondsFromGMT
            timeZoneIdentifier = incoming.timeZoneIdentifier
            endTimeZoneIdentifier = incoming.endTimeZoneIdentifier
        }
        venueAddress = incoming.venueAddress
        coverImageURL = incoming.coverImageURL
        if let newSourceURL = incoming.sourceURL, !newSourceURL.isEmpty {
            sourceURL = newSourceURL
        }
        if let incomingApprovalID = incoming.approvalID, !incomingApprovalID.isEmpty {
            approvalID = incomingApprovalID
        }
        if source == .manual { source = incoming.source }
        recognizedFields.formUnion(incoming.recognizedFields)
        recognizedFields.subtract(userEdited)
    }

    static func shouldUpgradeCover(existing: String?, with incoming: String?) -> Bool {
        guard let next = incoming?.trimmingCharacters(in: .whitespacesAndNewlines), !next.isEmpty else {
            return false
        }
        guard let current = existing?.trimmingCharacters(in: .whitespacesAndNewlines), !current.isEmpty else {
            return true
        }
        return ApprovedShowCatalogService.isGeneratedApprovalCoverURL(current)
            && !ApprovedShowCatalogService.isGeneratedApprovalCoverURL(next)
    }

    static func shouldUpgradeSourceURL(existing: String?, with incoming: String?) -> Bool {
        guard let next = incoming?.trimmingCharacters(in: .whitespacesAndNewlines), !next.isEmpty else {
            return false
        }
        guard let current = existing?.trimmingCharacters(in: .whitespacesAndNewlines), !current.isEmpty else {
            return true
        }
        return isInternalShareURL(current) && !isInternalShareURL(next)
    }

    private static func isInternalShareURL(_ raw: String) -> Bool {
        guard let url = URL(string: raw) else { return false }
        if url.scheme?.lowercased() == ShowShareLink.scheme { return true }
        return url.host()?.lowercased() == ShowShareLink.host
    }

    /// 将新导入草稿与已有同一场现场合并：保留原现场已填写信息，补齐缺失的结束时间、封面、地址、链接并合并阵容，同时保留 `approvalID`。
    static func merging(incoming: ShowDraft, into existing: Show) -> ShowDraft {
        var merged = ShowDraft(show: existing)
        if merged.endDate == nil { merged.endDate = incoming.endDate }
        if merged.endTime == nil { merged.endTime = incoming.endTime }
        if merged.timeZoneSecondsFromGMT == nil { merged.timeZoneSecondsFromGMT = incoming.timeZoneSecondsFromGMT }
        if merged.endTimeZoneSecondsFromGMT == nil { merged.endTimeZoneSecondsFromGMT = incoming.endTimeZoneSecondsFromGMT }
        if merged.timeZoneIdentifier == nil { merged.timeZoneIdentifier = incoming.timeZoneIdentifier }
        if merged.endTimeZoneIdentifier == nil { merged.endTimeZoneIdentifier = incoming.endTimeZoneIdentifier }
        if merged.city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { merged.city = incoming.city }
        if merged.venueName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { merged.venueName = incoming.venueName }
        if merged.venueAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { merged.venueAddress = incoming.venueAddress }
        if shouldUpgradeCover(existing: merged.coverImageURL, with: incoming.coverImageURL) {
            merged.coverImageURL = incoming.coverImageURL
        }
        if shouldUpgradeSourceURL(existing: merged.sourceURL, with: incoming.sourceURL) {
            merged.sourceURL = incoming.sourceURL
        }
        merged.artists = ShowDuplicateMatcher.mergedArtistSlots(existing: existing.artists, incoming: incoming.artists)
        merged.confirmedArtistNamesByID.merge(incoming.confirmedArtistNamesByID) { existingName, _ in existingName }
        merged.approvalID = incoming.approvalID ?? merged.approvalID
        merged.source = incoming.source
        merged.recognizedFields = incoming.recognizedFields
        return merged
    }
}
