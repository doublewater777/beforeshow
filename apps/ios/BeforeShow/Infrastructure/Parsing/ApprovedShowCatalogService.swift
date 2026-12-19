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

    var resolvedCoverImageURL: String {
        if let cover = coverImageURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cover.isEmpty {
            return cover
        }
        return ApprovedShowCatalogService.defaultCoverURLString(for: id)
    }
}

/// 线程安全内存缓存：让离线种子与远端刷新结果在深链预填与保存后歌单同步之间零延迟共享。
final class ApprovedShowCatalogMemoryCache: @unchecked Sendable {
    static let shared = ApprovedShowCatalogMemoryCache()

    private let lock = NSLock()
    private var byID: [String: ApprovedCatalogShow] = [:]

    func store(_ items: [ApprovedCatalogShow]) {
        lock.lock()
        defer { lock.unlock() }
        for item in items { byID[item.id] = item }
    }

    func show(id: String) -> ApprovedCatalogShow? {
        lock.lock()
        defer { lock.unlock() }
        return byID[id]
    }
}

/// 过审演出单场查询服务：包内离线种子 + 官网 catalog.json 按 ID 回查，支撑官网 `/approvals/` 深链与报批歌单同步。
struct ApprovedShowCatalogService: Sendable {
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
    var session: URLSessionProtocol

    init(
        webHost: String = ShowShareLink.host,
        session: URLSessionProtocol = URLSession.shared
    ) {
        self.webHost = webHost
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
        if let remote = await fetchWebCatalogShow(id: trimmed) {
            Self.stage(remote)
            return remote
        }
        return Self.cachedOrBundledShow(id: trimmed)
    }

    func fetchWebCatalogShow(id: String) async -> ApprovedCatalogShow? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = webHost
        components.path = "/approvals/catalog.json"
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 8

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(SeedEnvelope.self, from: data),
              decoded.ok else {
            return nil
        }
        return decoded.shows.first { $0.id == id }
    }
}

private struct SeedEnvelope: Decodable {
    let ok: Bool
    let shows: [ApprovedCatalogShow]
}
