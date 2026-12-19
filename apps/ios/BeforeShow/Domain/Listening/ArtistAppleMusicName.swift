import Foundation
import SwiftData

extension ArtistSlot {
    /// Links the slot to its Apple Music artist and takes that artist's name.
    mutating func adoptAppleMusicIdentity(_ artist: RecognizedArtist) {
        appleMusicArtistID = artist.id
        appleMusicURL = artist.appleMusicURL?.absoluteString
        let appleMusicName = artist.canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !appleMusicName.isEmpty { name = appleMusicName }
    }
}

/// 匹配到 Apple Music 的艺人一律用 Apple Music 的名字，现场阵容与时刻表一致。
enum ArtistAppleMusicName {
    /// Slots renamed to their Apple Music names, or nil when nothing changes.
    static func adopting(_ namesByID: [String: String], in slots: [ArtistSlot]) -> [ArtistSlot]? {
        var renamed = slots
        var changed = false
        for index in renamed.indices {
            guard let id = AppleMusicArtistIdentity.artistID(for: renamed[index]),
                  let name = namesByID[id], renamed[index].name != name else { continue }
            renamed[index].name = name
            changed = true
        }
        return changed ? renamed : nil
    }

    /// Renames every matched artist whose Apple Music name is cached locally.
    @MainActor @discardableResult
    static func sync(in context: ModelContext) throws -> Bool {
        var namesByID: [String: String] = [:]
        for snapshot in try context.fetch(FetchDescriptor<ArtistCatalogSnapshot>()) {
            let name = snapshot.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { namesByID[snapshot.artistID] = name }
        }
        guard !namesByID.isEmpty else { return false }
        var changed = false
        for show in try context.fetch(FetchDescriptor<Show>()) {
            guard let renamed = adopting(namesByID, in: show.artists) else { continue }
            show.artists = renamed
            show.updatedAt = Date()
            changed = true
        }
        for performance in try context.fetch(FetchDescriptor<TimetablePerformance>()) {
            guard let id = performance.appleMusicArtistID, let name = namesByID[id],
                  performance.artistName != name else { continue }
            performance.artistName = name
            changed = true
        }
        if changed { try context.save() }
        return changed
    }
}


struct RecognizedArtist: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let canonicalName: String
    let avatarURL: URL?
    let appleMusicURL: URL?
    /// avatarURL 是 MusicKit 或 Apple Music 公开艺人页提供的艺人照片。
    var isOfficialArtistPhoto = false
}

enum AppleMusicArtistIdentity {
    static func artistID(from rawURL: String?) -> String? {
        guard let rawURL,
              let url = URL(string: rawURL),
              url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "music.apple.com",
              let artistIndex = url.pathComponents.firstIndex(of: "artist"),
              artistIndex == 1 || artistIndex == 2,
              artistIndex == 1 || (url.pathComponents[1].utf8.count == 2
                && url.pathComponents[1].utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })),
              (1...2).contains(url.pathComponents.count - artistIndex - 1),
              let last = url.pathComponents.last,
              !last.isEmpty,
              last.utf8.allSatisfy({ (48...57).contains($0) }) else {
            return nil
        }
        return last
    }

    static func artistID(for slot: ArtistSlot) -> String? {
        if let id = slot.appleMusicArtistID?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty {
            return id
        }
        return artistID(from: slot.appleMusicURL)
    }
}
