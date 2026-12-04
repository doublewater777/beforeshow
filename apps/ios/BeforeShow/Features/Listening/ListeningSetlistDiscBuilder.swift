import Foundation
import SwiftData

/// 将现场已同步的报批歌单或预习歌单（`ShowSetlistMemory`）组装为「听」Tab「本场歌单」第一张专辑卡。
/// 已匹配到 Apple Music 曲库的曲目支持完整播放/30 秒试听；尚未匹配曲库的曲目以仅信息行保留在清单中，
/// 确保用户随时能在「听」里看到完整报批曲目单而不触发无效播放。
@MainActor
enum ListeningSetlistDiscBuilder {
    nonisolated static let unmatchedTrackIDPrefix = "setlist-unmatched-"

    nonisolated static func isUnmatchedTrack(_ track: ListeningDiscTrack) -> Bool {
        track.id.hasPrefix(unmatchedTrackIDPrefix)
    }

    static func signature(for memories: [ShowSetlistMemory]) -> [String] {
        ShowSetlistRecording.ordered(memories).map {
            "\($0.order ?? -1)|\($0.catalogSongID ?? "")|\($0.manualTitle ?? "")|\($0.isMostSurprising)"
        }
    }

    static func disc(
        for show: Show,
        memories: [ShowSetlistMemory],
        catalogSongs: [CatalogSong],
        coverURL: URL?
    ) -> ListeningDisc? {
        let ordered = ShowSetlistRecording.ordered(memories)
        guard !ordered.isEmpty else { return nil }

        let byID = Dictionary(catalogSongs.map { ($0.appleMusicSongID, $0) }, uniquingKeysWith: { first, _ in first })
        let artistNames = show.artistNames
        let manualTitles = Set(ordered.compactMap { memory -> String? in
            if let id = memory.catalogSongID, byID[id] != nil { return nil }
            let title = normalizedKey(memory.manualTitle)
            return title.isEmpty ? nil : title
        })
        var songsByTitle: [String: [CatalogSong]] = [:]
        if !manualTitles.isEmpty {
            for song in catalogSongs {
                let title = normalizedKey(song.title)
                if manualTitles.contains(title) { songsByTitle[title, default: []].append(song) }
            }
        }
        var seenSongIDs = Set<String>()
        var tracks: [ListeningDiscTrack] = []

        for memory in ordered {
            if let matched = matchCatalogSong(
                for: memory,
                byID: byID,
                songsByTitle: songsByTitle,
                allowTitleOnlyMatch: artistNames.count <= 1
            ) {
                guard seenSongIDs.insert(matched.appleMusicSongID).inserted else { continue }
                tracks.append(ListeningDiscTrack(matched))
            } else if let title = memory.manualTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !title.isEmpty {
                let key = "\(unmatchedTrackIDPrefix)\(memory.id.uuidString)"
                let artist = memory.manualArtistName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                tracks.append(
                    ListeningDiscTrack(
                        id: key,
                        title: title,
                        artistName: artist.isEmpty ? (artistNames.first ?? "") : artist,
                        artworkURL: nil,
                        duration: nil,
                        previewURL: nil
                    )
                )
            }
        }

        guard !tracks.isEmpty else { return nil }

        let isApprovalSetlist = ApprovedShowCatalogService.isGeneratedApprovalCoverURL(show.coverImageURL)
            || ordered.contains(where: \.isMostSurprising)
        let title = isApprovalSetlist
            ? BSLocalization.text("报批歌单")
            : BSLocalization.text("预习歌单")

        return ListeningDisc(
            id: "compilation-\(show.id.uuidString)-setlist",
            title: title,
            artworkURL: coverURL,
            tracks: tracks,
            artistNames: artistNames,
            origin: .compilation(showID: show.id, number: 0)
        )
    }

    /// 供 `ListeningRoomCoordinator` 一行拼装：若本场有报批/预习歌单，置顶放在「本场歌单」第一位，
    /// 同时移除自动生成的「彩排」歌单，避免与真实报批/预习歌单重复。
    static func prependIfPresent(
        to baseDiscs: [ListeningDisc],
        show: Show,
        memories: [ShowSetlistMemory],
        catalogSongs: [CatalogSong],
        coverURL: URL?
    ) -> [ListeningDisc] {
        guard let setlistDisc = disc(for: show, memories: memories, catalogSongs: catalogSongs, coverURL: coverURL) else {
            return baseDiscs
        }
        let filtered = baseDiscs.filter { !isRehearsalDisc($0, showID: show.id) }
        return [setlistDisc] + filtered
    }

    private static func isRehearsalDisc(_ disc: ListeningDisc, showID: UUID) -> Bool {
        if disc.id == "compilation-\(showID)-rehearsal" { return true }
        if case .compilation = disc.origin, disc.title == ListeningCopy.text("彩排") { return true }
        return false
    }

    private static func matchCatalogSong(
        for memory: ShowSetlistMemory,
        byID: [String: CatalogSong],
        songsByTitle: [String: [CatalogSong]],
        allowTitleOnlyMatch: Bool
    ) -> CatalogSong? {
        if let id = memory.catalogSongID, let exact = byID[id] {
            return exact
        }
        guard let candidates = songsByTitle[normalizedKey(memory.manualTitle)] else { return nil }
        let targetArtist = normalizedKey(memory.manualArtistName)

        if !targetArtist.isEmpty,
           let artistMatched = candidates.first(where: { song in
               let songArtist = normalizedKey(song.artistName)
               return songArtist == targetArtist || songArtist.contains(targetArtist) || targetArtist.contains(songArtist)
           }) {
            return artistMatched
        }
        return allowTitleOnlyMatch ? candidates.first : nil
    }

    private static func normalizedKey(_ raw: String?) -> String {
        guard let raw else { return "" }
        return raw.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }
}
