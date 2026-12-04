import Foundation
import Observation

// MARK: - On-Device Apple Music Avatar Store for Catalog Rows

/// Lazily resolves official Apple Music artist portraits for visible catalog rows
/// that don't yet have a portrait in the bundled/remote catalog seed.
/// Never prompts for MusicKit authorization (reuses `AppleMusicArtistSearchService`
/// public lookup + existing MusicKit authorization state).
@MainActor
@Observable
final class CatalogArtistAvatarStore {
    private(set) var portraits: [String: String] = [:]
    private(set) var recognizedArtists: [String: RecognizedArtist] = [:]

    @ObservationIgnored private let search: any ArtistSearchServicing
    @ObservationIgnored private let maxConcurrentLookups: Int
    @ObservationIgnored private var attemptedKeys: Set<String> = []
    @ObservationIgnored private var pendingQueue: [String] = []
    @ObservationIgnored private var pendingKeySet: Set<String> = []
    @ObservationIgnored private var activeCount = 0

    init(
        search: any ArtistSearchServicing = AppleMusicArtistSearchService(),
        maxConcurrentLookups: Int = 3
    ) {
        self.search = search
        self.maxConcurrentLookups = max(1, maxConcurrentLookups)
    }

    func portraitURL(for artistName: String) -> String? {
        let key = ArtistNameMatching.normalized(artistName)
        guard !key.isEmpty else { return nil }
        return portraits[key]
    }

    func recognizedArtist(for artistName: String) -> RecognizedArtist? {
        let key = ArtistNameMatching.normalized(artistName)
        guard !key.isEmpty else { return nil }
        return recognizedArtists[key]
    }

    func mergedPortraits(with base: [String: String]) -> [String: String] {
        guard !portraits.isEmpty else { return base }
        return base.merging(portraits) { _, resolved in resolved }
    }

    /// Attaches any already-resolved Apple Music artist IDs & official portraits
    /// to a `ShowDraft` selected from the catalog.
    func applyResolvedIdentities(to draft: inout ShowDraft) {
        for index in draft.artists.indices {
            let slot = draft.artists[index]
            guard let recognized = recognizedArtist(for: slot.name) else { continue }
            if slot.appleMusicArtistID == nil {
                draft.attachArtistIdentity(recognized, at: index)
            }
            if recognized.isOfficialArtistPhoto, let official = recognized.avatarURL?.absoluteString {
                draft.artists[index].avatarURL = official
            } else if draft.artists[index].avatarURL == nil,
                      let url = recognized.avatarURL?.absoluteString {
                draft.artists[index].avatarURL = url
            }
        }
    }

    /// Enqueues missing artists for a visible catalog show.
    func resolveIfNeeded(for show: ApprovedCatalogShow, knownPortraits: [String: String]) {
        guard ShowFlavor.inferred(name: show.name, venue: show.venueName) != .festival else { return }
        let names = Array(show.artists.prefix(2))
        guard !names.isEmpty else { return }

        var enqueuedAny = false
        for rawName in names {
            let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = ArtistNameMatching.normalized(trimmed)
            guard !key.isEmpty else { continue }
            if show.avatarURL(forArtist: trimmed) != nil || knownPortraits[key] != nil || portraits[key] != nil {
                continue
            }
            guard !attemptedKeys.contains(key), !pendingKeySet.contains(key) else { continue }
            pendingKeySet.insert(key)
            pendingQueue.append(trimmed)
            enqueuedAny = true
        }

        if enqueuedAny {
            drainQueueIfNeeded()
        }
    }

    /// Direct async resolution seam for deterministic tests.
    func resolve(artistName: String) async -> RecognizedArtist? {
        let trimmed = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = ArtistNameMatching.normalized(trimmed)
        guard !key.isEmpty else { return nil }
        if let cached = recognizedArtists[key] { return cached }
        attemptedKeys.insert(key)

        for query in Self.lookupQueries(for: trimmed) {
            guard !Task.isCancelled else { return nil }
            guard let candidates = try? await search.searchArtists(query: query),
                  let match = ArtistNameMatching.automaticMatch(for: query, among: candidates) else {
                continue
            }
            let displayURL = ArtistAvatarResolver.shared.displayURL(
                artistID: match.id,
                stored: match.avatarURL?.absoluteString
            ) ?? match.avatarURL
            if let displayURL {
                recognizedArtists[key] = match
                portraits[key] = displayURL.absoluteString
                return match
            }
        }
        return nil
    }

    private func drainQueueIfNeeded() {
        while activeCount < maxConcurrentLookups, !pendingQueue.isEmpty {
            let nextName = pendingQueue.removeFirst()
            let key = ArtistNameMatching.normalized(nextName)
            pendingKeySet.remove(key)
            guard !attemptedKeys.contains(key), portraits[key] == nil else { continue }
            attemptedKeys.insert(key)
            activeCount += 1

            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = await self.resolve(artistName: nextName)
                self.activeCount -= 1
                self.drainQueueIfNeeded()
            }
        }
    }

    static func lookupQueries(for rawName: String) -> [String] {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var queries: [String] = []
        var seen: Set<String> = []
        func append(_ value: String) {
            let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = ArtistNameMatching.searchKey(cleaned)
            guard cleaned.count >= 2, !key.isEmpty, seen.insert(key).inserted else { return }
            queries.append(cleaned)
        }

        if let open = trimmed.lastIndex(where: { $0 == "(" || $0 == "（" }),
           trimmed.last == ")" || trimmed.last == "）" {
            let outside = String(trimmed[..<open])
            let inside = String(trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)])
            append(outside)
            append(inside)
        } else {
            append(trimmed)
        }

        for variant in ArtistNameMatching.nameVariants(for: trimmed) where queries.count < 3 {
            // Skip pure Traditional duplicates if Simplified is already queued
            if ArtistNameMatching.normalized(variant) == ArtistNameMatching.normalized(trimmed),
               !queries.isEmpty {
                continue
            }
            append(variant)
        }
        return Array(queries.prefix(3))
    }
}
