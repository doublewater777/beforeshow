import Foundation

private final class ApprovedShowCatalogBundleToken {}

/// 单场过审演出的跨端传输模型（与 `approved_shows_seed.json` / Web `catalog.json` / CloudBase `getApprovedShow` 对齐）。
struct ApprovedCatalogShow: Identifiable, Equatable, Codable, Sendable {
    struct SetlistSong: Equatable, Codable, Sendable {
        var order: Int?
        var title: String
        var artistName: String?
        var isNewlyAdded: Bool?
    }

    var id: String
    var region: String
    var city: String
    var name: String
    var date: String
    var startTime: String?
    var hasExactStartTime: Bool?
    var endDate: String?
    var venueName: String
    var venueAddress: String?
    var approvalNo: String?
    var approvalSourcePlatform: String?
    var approvalSourceURL: String?
    var approvalType: String?
    var amendmentSummary: String?
    var artists: [String]
    var setlist: [SetlistSong]
    var coverImageURL: String? = nil
    var artistAvatarURL: String? = nil
    var artistAvatars: [String: String]? = nil
    var shareUrl: String?

    func avatarURL(forArtist name: String) -> String? {
        let target = ArtistNameMatching.normalized(name)
        guard !target.isEmpty else { return nil }
        if let direct = artistAvatars?[name]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !direct.isEmpty {
            return direct
        }
        if let matched = artistAvatars?.first(where: { ArtistNameMatching.normalized($0.key) == target })?.value
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !matched.isEmpty {
            return matched
        }
        if let first = artists.first, ArtistNameMatching.normalized(first) == target,
           let primary = artistAvatarURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !primary.isEmpty {
            return primary
        }
        return nil
    }

    var confirmedStartTime: String? {
        guard hasExactStartTime != false, let startTime, !startTime.isEmpty else { return nil }
        return startTime
    }

    var dateSummary: String {
        let days = endDate.flatMap { $0.isEmpty || $0 == date ? nil : "\(date) – \($0)" } ?? date
        return [days, confirmedStartTime].compactMap { $0 }.joined(separator: " · ")
    }

    var resolvedCoverImageURL: String {
        if let cover = coverImageURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cover.isEmpty {
            return cover
        }
        return ApprovedShowCatalogService.defaultCoverURLString(for: id)
    }

    var isAmendment: Bool {
        approvalType == "amendment"
    }

    var newlyAddedSongCount: Int {
        setlist.filter { $0.isNewlyAdded == true }.count
    }

    /// 转换为 `AddShowFlowView` 可直接确认保存的 `ShowDraft`，保留完整阵容与 `approvalID`。
    func draft() -> ShowDraft {
        let trimmedAvatar = artistAvatarURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let primaryAvatar = trimmedAvatar?.isEmpty == false ? trimmedAvatar : nil
        let fullSlots = Show.normalizedArtistSlots(
            artists
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .enumerated()
                .map { index, name in
                    let resolved = avatarURL(forArtist: name) ?? (index == 0 ? primaryAvatar : nil)
                    return ArtistSlot(name: name, avatarURL: resolved)
                }
        )

        if let shareUrl,
           let url = URL(string: shareUrl),
           var decoded = ShowShareLink.draft(from: url) {
            if fullSlots.count > decoded.artists.count {
                decoded.artists = fullSlots
                decoded.recognizedFields.insert(.artist)
            } else {
                for index in decoded.artists.indices where decoded.artists[index].avatarURL == nil {
                    let fallback = avatarURL(forArtist: decoded.artists[index].name) ?? (index == 0 ? primaryAvatar : nil)
                    decoded.artists[index].avatarURL = fallback
                }
            }
            if decoded.venueAddress.isEmpty, let venueAddress, !venueAddress.isEmpty {
                decoded.venueAddress = venueAddress
            }
            if decoded.coverImageURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (ApprovedShowCatalogService.isGeneratedApprovalCoverURL(decoded.coverImageURL)
                    && !ApprovedShowCatalogService.isGeneratedApprovalCoverURL(resolvedCoverImageURL)) {
                decoded.coverImageURL = resolvedCoverImageURL
            }
            if confirmedStartTime == nil {
                decoded.startTime = nil
                decoded.recognizedFields.remove(.startTime)
            }
            decoded.sourceURL = shareUrl
            decoded.approvalID = id
            decoded.source = .approvedCatalog
            return decoded
        }

        let shanghaiTZ = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3_600)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghaiTZ

        let parsedDay = Self.parseDate(date, calendar: calendar) ?? calendar.startOfDay(for: Date())
        let parsedStart = confirmedStartTime.flatMap { Self.parseTime($0, on: parsedDay, calendar: calendar) }
        let parsedEndDay = endDate.flatMap { Self.parseDate($0, calendar: calendar) }

        var recognized: Set<ShowDraftField> = [.name, .date]
        if parsedStart != nil { recognized.insert(.startTime) }
        if !city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recognized.insert(.city)
        }
        if !venueName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recognized.insert(.venueName)
        }
        if !fullSlots.isEmpty {
            recognized.insert(.artist)
        }

        var fallback = ShowDraft(
            name: name,
            date: parsedDay,
            startTime: parsedStart,
            endDate: parsedEndDay,
            endTime: nil,
            timeZoneSecondsFromGMT: 8 * 3_600,
            timeZoneIdentifier: "Asia/Shanghai",
            city: city,
            venueName: venueName,
            venueAddress: venueAddress ?? "",
            artists: fullSlots,
            coverImageURL: resolvedCoverImageURL,
            sourceURL: shareUrl,
            source: .approvedCatalog,
            recognizedFields: recognized
        )
        fallback.approvalID = id
        return fallback
    }

    private static func parseDate(_ raw: String, calendar: Calendar) -> Date? {
        let parts = raw.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: parts[0],
            month: parts[1],
            day: parts[2]
        ).date
    }

    private static func parseTime(_ raw: String, on day: Date, calendar: Calendar) -> Date? {
        let parts = raw.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else {
            return nil
        }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }
}

/// 线程安全内存缓存：让离线种子与远端刷新结果在选秀与保存后歌单同步之间零延迟共享。
final class ApprovedShowCatalogMemoryCache: @unchecked Sendable {
    static let shared = ApprovedShowCatalogMemoryCache()

    private let lock = NSLock()
    private var byID: [String: ApprovedCatalogShow] = [:]

    func store(_ items: [ApprovedCatalogShow]) {
        lock.lock()
        defer { lock.unlock() }
        for item in items {
            byID[item.id] = item
        }
    }

    func show(id: String) -> ApprovedCatalogShow? {
        lock.lock()
        defer { lock.unlock() }
        return byID[id]
    }

    func snapshot() -> [String: ApprovedCatalogShow] {
        lock.lock()
        defer { lock.unlock() }
        return byID
    }
}

/// 开场前自有全国过审演出库服务：包内离线种子 0ms 秒开 + 后台增量拉取官网与云函数最新批次。
struct ApprovedShowCatalogService: Sendable {
    static let regionOrder = ["华东", "华南", "华北", "西南", "华中", "东北", "西北"]

    static func defaultCoverURLString(for id: String, host: String = ShowShareLink.host) -> String {
        "https://\(host)/approvals/covers/\(id).jpg"
    }

    static func isGeneratedApprovalCoverURL(_ raw: String?) -> Bool {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw),
              url.path.hasPrefix("/approvals/covers/") else {
            return false
        }
        return true
    }

    var webHost: String
    var cloudRootURL: URL
    var session: URLSessionProtocol

    init(
        webHost: String = ShowShareLink.host,
        cloudRootURL: URL = BeforeShowCloudClient.productionRootURL,
        session: URLSessionProtocol = URLSession.shared
    ) {
        self.webHost = webHost
        self.cloudRootURL = cloudRootURL
        self.session = session
    }

    static let live = ApprovedShowCatalogService()

    private static let bundledShowsByID: [String: ApprovedCatalogShow] = {
        let bundles = [Bundle.main, Bundle(for: ApprovedShowCatalogBundleToken.self)]
        for bundle in bundles {
            if let url = bundle.url(forResource: "approved_shows_seed", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode(SeedEnvelope.self, from: data),
               !decoded.shows.isEmpty {
                return Dictionary(decoded.shows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            }
        }
        return [:]
    }()

    static func bundledShows() -> [ApprovedCatalogShow] {
        sortShows(Array(bundledShowsByID.values))
    }

    private static var cachedAndBundledShowsByID: [String: ApprovedCatalogShow] {
        bundledShowsByID.merging(ApprovedShowCatalogMemoryCache.shared.snapshot()) { _, cached in cached }
    }

    static func cachedOrBundledShows() -> [ApprovedCatalogShow] {
        sortShows(Array(cachedAndBundledShowsByID.values))
    }

    static func cachedOrBundledShow(id: String) -> ApprovedCatalogShow? {
        ApprovedShowCatalogMemoryCache.shared.show(id: id) ?? bundledShowsByID[id]
    }

    static func stage(_ show: ApprovedCatalogShow) {
        ApprovedShowCatalogMemoryCache.shared.store([show])
    }

    func loadShow(id: String) async -> ApprovedCatalogShow? {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let local = Self.cachedOrBundledShow(id: trimmed), !local.setlist.isEmpty {
            return local
        }
        let refreshed = await loadShows()
        return refreshed.first { $0.id == trimmed } ?? Self.cachedOrBundledShow(id: trimmed)
    }

    func loadShows() async -> [ApprovedCatalogShow] {
        async let webShows = fetchWebCatalog()
        async let cloudShows = fetchCloudRecentShows()
        let updates = await webShows + cloudShows
        var mergedByID = Self.cachedAndBundledShowsByID

        for var item in updates {
            if let previous = mergedByID[item.id] {
                if item.artists.isEmpty { item.artists = previous.artists }
                if item.setlist.isEmpty { item.setlist = previous.setlist }
                if item.date == previous.date {
                    item.endDate = item.endDate ?? previous.endDate
                    if item.startTime == nil && item.hasExactStartTime == nil {
                        item.startTime = previous.startTime
                        item.hasExactStartTime = previous.hasExactStartTime
                    }
                }
                if let name = item.artists.first, let previousName = previous.artists.first,
                   ArtistNameMatching.normalized(name) == ArtistNameMatching.normalized(previousName) {
                    item.artistAvatarURL = item.artistAvatarURL ?? previous.artistAvatarURL
                }
                if let previousAvatars = previous.artistAvatars, !previousAvatars.isEmpty {
                    var mergedAvatars = previousAvatars
                    for (artist, url) in item.artistAvatars ?? [:] where !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        mergedAvatars[artist] = url
                    }
                    item.artistAvatars = mergedAvatars
                }
                if item.coverImageURL == nil || (Self.isGeneratedApprovalCoverURL(item.coverImageURL)
                    && !Self.isGeneratedApprovalCoverURL(previous.coverImageURL)) {
                    item.coverImageURL = previous.coverImageURL ?? item.coverImageURL
                }
            }
            mergedByID[item.id] = item
        }

        ApprovedShowCatalogMemoryCache.shared.store(updates.compactMap { mergedByID[$0.id] })
        return Self.sortShows(Array(mergedByID.values))
    }

    static func filter(
        _ shows: [ApprovedCatalogShow],
        region: String?,
        city: String?,
        query: String
    ) -> [ApprovedCatalogShow] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return shows.filter { item in
            if let region, !region.isEmpty, item.region != region {
                return false
            }
            if let city, !city.isEmpty, item.city != city {
                return false
            }
            guard !trimmedQuery.isEmpty else { return true }
            let haystack = [
                item.name,
                item.region,
                item.city,
                item.venueName,
                item.approvalNo ?? "",
                item.artists.joined(separator: " "),
                item.setlist.map(\.title).joined(separator: " ")
            ]
            .joined(separator: " ")
            .lowercased()
            return haystack.contains(trimmedQuery)
        }
    }

    static func sortShows(_ shows: [ApprovedCatalogShow], now: Date = .now) -> [ApprovedCatalogShow] {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3_600)
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: now)

        return shows.sorted { lhs, rhs in
            let lhsEffective = (lhs.endDate?.isEmpty == false ? lhs.endDate! : lhs.date)
            let rhsEffective = (rhs.endDate?.isEmpty == false ? rhs.endDate! : rhs.date)
            let lhsUpcoming = lhsEffective >= today
            let rhsUpcoming = rhsEffective >= today
            if lhsUpcoming != rhsUpcoming {
                return lhsUpcoming && !rhsUpcoming
            }
            if lhs.date != rhs.date {
                return lhsUpcoming ? (lhs.date < rhs.date) : (lhs.date > rhs.date)
            }
            if lhs.confirmedStartTime != rhs.confirmedStartTime {
                return (lhs.confirmedStartTime ?? "~") < (rhs.confirmedStartTime ?? "~")
            }
            let lhsHasSetlist = !lhs.setlist.isEmpty
            let rhsHasSetlist = !rhs.setlist.isEmpty
            if lhsHasSetlist != rhsHasSetlist {
                return lhsHasSetlist
            }
            let lhsHasPortrait = lhs.artistAvatarURL?.isEmpty == false
            let rhsHasPortrait = rhs.artistAvatarURL?.isEmpty == false
            if lhsHasPortrait != rhsHasPortrait {
                return lhsHasPortrait
            }
            return lhs.id < rhs.id
        }
    }

    private func fetchWebCatalog() async -> [ApprovedCatalogShow] {
        var components = URLComponents()
        components.scheme = "https"
        components.host = webHost
        components.path = "/approvals/catalog.json"
        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 8

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(SeedEnvelope.self, from: data),
              decoded.ok else {
            return []
        }
        return decoded.shows
    }

    private func fetchCloudRecentShows() async -> [ApprovedCatalogShow] {
        guard var components = URLComponents(
            url: cloudRootURL.appendingPathComponent("getApprovedShow"),
            resolvingAgainstBaseURL: false
        ) else {
            return []
        }
        components.queryItems = [
            URLQueryItem(name: "list", value: "recent"),
            URLQueryItem(name: "status", value: "approved"),
            URLQueryItem(name: "limit", value: "60")
        ]
        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 8

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(CloudListEnvelope.self, from: data),
              decoded.ok else {
            return []
        }
        return decoded.shows.map { $0.toCatalogShow() }
    }
}

private struct SeedEnvelope: Decodable {
    let ok: Bool
    let shows: [ApprovedCatalogShow]
}

private struct CloudListEnvelope: Decodable {
    struct CloudArtist: Decodable {
        let name: String
    }

    struct CloudItem: Decodable {
        let _id: String
        let region: String?
        let city: String
        let name: String
        let date: String
        let startTime: String?
        let hasExactStartTime: Bool?
        let endDate: String?
        let venueName: String
        let venueAddress: String?
        let approvalNo: String?
        let approvalSourcePlatform: String?
        let approvalSourceURL: String?
        let approvalType: String?
        let amendmentSummary: String?
        let artists: [CloudArtist]?
        let setlist: [ApprovedCatalogShow.SetlistSong]?
        let coverImageURL: String?
        let artistAvatarURL: String?
        let artistAvatars: [String: String]?
        let shareUrl: String?

        func toCatalogShow() -> ApprovedCatalogShow {
            ApprovedCatalogShow(
                id: _id,
                region: region ?? Self.inferRegion(for: city),
                city: city,
                name: name,
                date: date,
                startTime: startTime,
                hasExactStartTime: hasExactStartTime,
                endDate: endDate,
                venueName: venueName,
                venueAddress: venueAddress,
                approvalNo: approvalNo,
                approvalSourcePlatform: approvalSourcePlatform,
                approvalSourceURL: approvalSourceURL,
                approvalType: approvalType,
                amendmentSummary: amendmentSummary,
                artists: (artists ?? []).map(\.name),
                setlist: setlist ?? [],
                coverImageURL: coverImageURL,
                artistAvatarURL: artistAvatarURL,
                artistAvatars: artistAvatars,
                shareUrl: shareUrl
            )
        }

        private static func inferRegion(for city: String) -> String {
            if ["上海", "杭州", "苏州", "南京", "宁波", "合肥", "厦门", "福州", "济南", "青岛"].contains(where: city.contains) {
                return "华东"
            }
            if ["广州", "深圳", "佛山", "东莞", "清远", "南宁", "海口"].contains(where: city.contains) {
                return "华南"
            }
            if ["北京", "天津", "石家庄", "太原", "呼和浩特"].contains(where: city.contains) {
                return "华北"
            }
            if ["成都", "重庆", "昆明", "贵阳"].contains(where: city.contains) {
                return "西南"
            }
            if ["武汉", "长沙", "郑州", "南昌"].contains(where: city.contains) {
                return "华中"
            }
            if ["西安", "兰州", "银川", "乌鲁木齐"].contains(where: city.contains) {
                return "西北"
            }
            if ["沈阳", "大连", "哈尔滨", "长春"].contains(where: city.contains) {
                return "东北"
            }
            return "全国"
        }
    }

    let ok: Bool
    let shows: [CloudItem]
}
