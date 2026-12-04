import Foundation
import SwiftData

/// 保存带 `approvalID` 的过审现场后，后台静默拉取完整报批歌单与完整阵容写入本机；离线或未上云时自动兜底读取包内/内存过审库。
struct ApprovedShowSetlistSyncService: Sendable {
    var rootURL: URL
    var webHost: String
    var session: URLSessionProtocol

    init(
        rootURL: URL = BeforeShowCloudClient.productionRootURL,
        webHost: String = ShowShareLink.host,
        session: URLSessionProtocol = URLSession.shared
    ) {
        self.rootURL = rootURL
        self.webHost = webHost
        self.session = session
    }

    static let live = ApprovedShowSetlistSyncService()

    @MainActor
    func syncIfNeeded(
        approvalID: String?,
        showID: UUID,
        in modelContext: ModelContext
    ) async {
        guard let rawID = approvalID?.trimmingCharacters(in: .whitespacesAndNewlines),
              rawID.range(of: "^[a-z0-9-]{3,64}$", options: .regularExpression) != nil else {
            return
        }

        // 1. 先 0ms 写入本地过审库缓存/包内种子，确保保存关闭瞬间就能看到封面与报批歌单。
        var localHasSongs = false
        if let localShow = ApprovedShowCatalogService.cachedOrBundledShow(id: rawID) {
            localHasSongs = !localShow.setlist.isEmpty
            apply(Self.adapt(localShow), approvalID: rawID, to: showID, in: modelContext)
        }

        // 2. 尝试拉取云端最新变更批文（若有新增曲目/艺人则幂等合并）。
        if let remoteShow = await fetchRemoteShow(id: rawID) {
            apply(remoteShow, approvalID: rawID, to: showID, in: modelContext)
            return
        }

        // 3. 若本地无曲目且云函数未命中，再从官网实时 catalog.json 兜底拉取。
        if !localHasSongs, let webShow = await fetchWebCatalogShow(id: rawID) {
            ApprovedShowCatalogService.stage(webShow)
            apply(Self.adapt(webShow), approvalID: rawID, to: showID, in: modelContext)
        }
    }

    private static func adapt(_ localShow: ApprovedCatalogShow) -> RemoteApprovedShow {
        RemoteApprovedShow(
            coverImageURL: localShow.resolvedCoverImageURL,
            artistAvatarURL: localShow.artistAvatarURL,
            artists: localShow.artists.map { RemoteApprovedShow.ArtistEntry(name: $0) },
            setlist: localShow.setlist.map {
                RemoteApprovedShow.SetlistEntry(
                    order: $0.order,
                    title: $0.title,
                    artistName: $0.artistName,
                    isNewlyAdded: $0.isNewlyAdded
                )
            }
        )
    }

    private func fetchWebCatalogShow(id: String) async -> ApprovedCatalogShow? {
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
              let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let decoded = try? JSONDecoder().decode(WebCatalogEnvelope.self, from: data),
              decoded.ok else {
            return nil
        }
        return decoded.shows.first { $0.id == id }
    }

    private func fetchRemoteShow(id: String) async -> RemoteApprovedShow? {
        guard var components = URLComponents(
            url: rootURL.appendingPathComponent("getApprovedShow"),
            resolvingAgainstBaseURL: false
        ) else {
            return nil
        }
        components.queryItems = [URLQueryItem(name: "id", value: id)]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 12

        guard let (data, response) = try? await session.data(for: request),
              let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let decoded = try? JSONDecoder().decode(ApprovedShowEnvelope.self, from: data),
              decoded.ok else {
            return nil
        }
        return decoded.show
    }

    @MainActor
    private func apply(
        _ remoteShow: RemoteApprovedShow,
        approvalID: String,
        to showID: UUID,
        in modelContext: ModelContext
    ) {
        let descriptor = FetchDescriptor<Show>(predicate: #Predicate { $0.id == showID })
        guard let persistedShow = try? modelContext.fetch(descriptor).first else { return }

        let currentCover = persistedShow.coverImageURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if currentCover.isEmpty {
            let candidateCover = remoteShow.coverImageURL?.trimmingCharacters(in: .whitespacesAndNewlines)
            persistedShow.coverImageURL = (candidateCover?.isEmpty == false ? candidateCover : nil)
                ?? ApprovedShowCatalogService.defaultCoverURLString(for: approvalID, host: webHost)
        }

        // 若二维码只带了前 5 个音乐节艺人，用完整阵容补齐剩余艺人。
        let remoteArtists = (remoteShow.artists ?? [])
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let primaryAvatar = remoteShow.artistAvatarURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        var updatedSlots = persistedShow.artists
        var artistsChanged = false
        if !remoteArtists.isEmpty {
            let existingLower = Set(updatedSlots.map { $0.name.lowercased() })
            for name in remoteArtists where !existingLower.contains(name.lowercased()) {
                updatedSlots.append(ArtistSlot(name: name, avatarURL: nil))
                artistsChanged = true
            }
        }
        if let primaryAvatar, !primaryAvatar.isEmpty,
           !updatedSlots.isEmpty,
           updatedSlots[0].avatarURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true {
            updatedSlots[0].avatarURL = primaryAvatar
            artistsChanged = true
        }
        if artistsChanged {
            persistedShow.artists = Show.normalizedArtistSlots(updatedSlots)
            try? ShowMutationCoordinator.reconcileListening(in: modelContext)
        }

        let defaultArtist = persistedShow.artistNames.first ?? remoteArtists.first ?? ""
        let sortedSongs = (remoteShow.setlist ?? []).sorted {
            ($0.order ?? .max) < ($1.order ?? .max)
        }
        for (idx, item) in sortedSongs.enumerated() {
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let artistName = (item.artistName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
                $0.isEmpty ? nil : $0
            } ?? defaultArtist
            try? ShowSetlistRecording.addManual(
                title: title,
                artistName: artistName,
                showID: showID,
                in: modelContext,
                wasPlayed: false,
                isMostSurprising: item.isNewlyAdded ?? false,
                order: item.order ?? (idx + 1)
            )
        }

        try? modelContext.save()
    }
}

private struct WebCatalogEnvelope: Decodable {
    let ok: Bool
    let shows: [ApprovedCatalogShow]
}

private struct ApprovedShowEnvelope: Decodable {
    let ok: Bool
    let show: RemoteApprovedShow?
}

private struct RemoteApprovedShow: Decodable {
    struct ArtistEntry: Decodable {
        let name: String
    }

    struct SetlistEntry: Decodable {
        let order: Int?
        let title: String
        let artistName: String?
        let isNewlyAdded: Bool?
    }

    let coverImageURL: String?
    let artistAvatarURL: String?
    let artists: [ArtistEntry]?
    let setlist: [SetlistEntry]?
}
