#if DEBUG
import Foundation
import SwiftData

enum ListeningFixtureScenario: String, CaseIterable {
    case artistLibrary = "artist-library"
    case noCurrent = "no-current", singleFull = "single-full", multiFull = "multi-full", unmatchedArtist = "unmatched-artist"
    case previewOnly = "preview-only", metadataOnly = "metadata-only"
    case approvalSetlist = "approval-setlist"
    case authorizationDenied = "authorization-denied"
    var startsWithoutCatalog: Bool { self == .authorizationDenied }
    static var requested: Self? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--listen-fixture"), args.indices.contains(index + 1) else { return nil }
        return Self(rawValue: args[index + 1])
    }
}

@MainActor struct ListeningDebugFixtures {
    let scenario: ListeningFixtureScenario
    let container: ModelContainer

    /// A disc with real cover art, loaded by `--listen-seed-disc <url>` so
    /// artwork-driven disc details can be inspected in the simulator.
    var seededDisc: ListeningDisc? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--listen-seed-disc"),
              args.indices.contains(index + 1),
              let url = URL(string: args[index + 1]) else { return nil }
        let tracks = (0..<4).map { number in
            ListeningDiscTrack(CatalogSong(
                appleMusicSongID: "seed-song-" + String(number),
                title: ["夜色", "最后一班车", "微光", "蓝色时刻"][number],
                artistName: "夜航",
                albumID: "seed-album",
                duration: 180,
                performerArtistIDs: ["seed-artist"]
            ))
        }
        return ListeningDisc(id: "seed-album", title: "夜航 · Album", artworkURL: url, tracks: tracks)
    }

    init(scenario: ListeningFixtureScenario) throws {
        self.scenario = scenario
        container = try ModelContainerFactory.make(isStoredInMemoryOnly: true)
        guard scenario != .noCurrent else { return }
        let context = container.mainContext
        let start = Date().addingTimeInterval(864_000)
        let show = try Show(name: "夜航 · Listen", date: start, startTime: start)
        let seedArgs = ProcessInfo.processInfo.arguments
        if let seedIndex = seedArgs.firstIndex(of: "--listen-seed-disc"),
           seedArgs.indices.contains(seedIndex + 1) {
            show.coverImageURL = seedArgs[seedIndex + 1]
        }
        let artistNames = scenario == .multiFull ? ["夜航", "海岸"] : scenario == .unmatchedArtist ? ["夜航", "Coast"] : ["Aimer"]
        show.artists = artistNames.enumerated().map { index, name in
            let unlinked = scenario == .multiFull || (scenario == .unmatchedArtist && index == 1)
            return ArtistSlot(name: name, avatarURL: nil, appleMusicArtistID: unlinked ? nil : "fixture-artist-\(index)")
        }
        context.insert(show)
        context.insert(CurrentShowSelection(selectedShowID: show.id))
        if scenario == .approvalSetlist {
            for order in 1...25 {
                let catalogID = order == 1 ? "fixture-song-0-0" : order == 3 ? "fixture-song-0-1" : nil
                context.insert(ShowSetlistMemory(
                    showID: show.id, catalogSongID: catalogID, manualTitle: "Approval-only track \(order)",
                    isMostSurprising: order == 2, wasPlayed: false, order: order
                ))
            }
        }
        for index in artistNames.indices where !scenario.startsWithoutCatalog {
            let artistID = "fixture-artist-\(index)"
            let songIDs = (0..<4).map { "fixture-song-\(index)-\($0)" }
            for (number, id) in songIDs.enumerated() {
                context.insert(CatalogSong(appleMusicSongID: id, title: ["夜色", "最后一班车", "微光", "蓝色时刻"][number],
                    artistName: artistNames[index], albumID: "fixture-album-\(index)", duration: 180,
                    performerArtistIDs: [artistID], previewURL: scenario == .previewOnly ? "https://example.invalid/preview.m4a" : nil))
            }
            context.insert(CatalogAlbum(appleMusicAlbumID: "fixture-album-\(index)", title: "\(artistNames[index]) · Album", artistIDs: [artistID], artistNames: [artistNames[index]], orderedTrackIDs: songIDs))
            context.insert(ArtistCatalogSnapshot(artistID: artistID, artistName: artistNames[index],
                orderedSongIDs: songIDs, topSongIDs: Array(songIDs.prefix(2)), albumIDs: ["fixture-album-\(index)"]))
        }
        if scenario == .artistLibrary {
            let albumIDs = (1...4).map { "fixture-library-\($0)" }
            for (index, id) in albumIDs.enumerated() {
                let title = index == 2 ? "Aimer · Single" : index == 3 ? "Aimer - EP" : "Aimer · Album \(index + 1)"
                context.insert(CatalogAlbum(appleMusicAlbumID: id, title: title,
                    artistIDs: ["fixture-artist-0"], artistNames: ["Aimer"], isSingle: index == 2,
                    orderedTrackIDs: (0..<4).map { "fixture-song-0-\($0)" }))
            }
            let predicate = #Predicate<ArtistCatalogSnapshot> { $0.artistID == "fixture-artist-0" }
            if let snapshot = try context.fetch(FetchDescriptor(predicate: predicate)).first {
                snapshot.albumIDs = albumIDs
            }
        }
        try context.save()
    }
}

struct ListeningFixtureArtistSearch: ArtistSearchServicing {
    func searchArtists(query: String) async throws -> [RecognizedArtist] {
        // "Coast" remains ambiguous so the fixture still exercises manual artist selection.
        let names = ["夜航", "海岸"]
        guard let index = names.firstIndex(of: query) ?? (query == "Coast" ? 1 : nil) else { return [] }
        let portrait = URL(string: "https://example.invalid/fixture-artist-\(index).jpg")
        let preferred = RecognizedArtist(id: "fixture-artist-\(index)", canonicalName: names[index], avatarURL: portrait, appleMusicURL: nil)
        if query == "Coast" {
            return [preferred, RecognizedArtist(id: "fixture-namesake", canonicalName: names[index], avatarURL: portrait, appleMusicURL: nil)]
        }
        return [preferred]
    }
}

final class ListeningFixtureCatalog: ListeningMusicCatalogServicing, @unchecked Sendable {
    let scenario: ListeningFixtureScenario
    private let lock = NSLock()
    private var authorization: ListeningMusicAuthorizationStatus
    let pace: Double

    init(scenario: ListeningFixtureScenario, pace: Double = 1) {
        self.scenario = scenario
        self.pace = pace
        authorization = scenario == .authorizationDenied ? .denied : .authorized
    }

    func currentAuthorizationStatus() -> ListeningMusicAuthorizationStatus { lock.withLock { authorization } }
    func requestAuthorization() async -> ListeningMusicAuthorizationStatus { currentAuthorizationStatus() }
    func currentAccess() async -> ListeningMusicAccess {
        let status = currentAuthorizationStatus()
        return .init(authorizationStatus: status, canPlayCatalogContent: status == .authorized && scenario != .previewOnly && scenario != .metadataOnly)
    }
    func fetchRuntimeSongs(artistID: String) async throws -> [ListeningCatalogSongPayload] { [] }
    func fetchArtistCatalog(artistID: String, fetchedAt: Date) async throws -> ListeningArtistCatalogPayload {
        let ids = (0..<4).map { "fixture-song-\(artistID.hasSuffix("1") ? 1 : 0)-\($0)" }
        return .init(artistID: artistID, artistName: artistID.hasSuffix("1") ? "海岸" : "夜航", artworkURL: nil,
                     editorialText: nil, genreNames: [], orderedSongIDs: ids, topSongIDs: Array(ids.prefix(2)),
                     albumIDs: scenario == .artistLibrary ? (1...4).map { "fixture-library-\($0)" } : ["fixture-album-\(artistID.hasSuffix("1") ? 1 : 0)"],
                     songs: [], albums: [], fetchedAt: fetchedAt)
    }
}

/// Simulated player for fixtures: no network or audio, time follows the clock.
@MainActor @Observable final class ListeningFixturePlayer: ListeningPlaybackServicing {
    let source: ListeningPlaybackSource
    private(set) var phase: ListeningPlaybackTransportPhase = .stopped
    private(set) var currentSongID: String?
    private(set) var queuedSongIDs: [String] = []
    @ObservationIgnored private var items: [ListeningPlaybackItem] = []
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var elapsed: TimeInterval = 0

    init(source: ListeningPlaybackSource = .fullCatalog) { self.source = source }
    var hasEnded: Bool { false }
    var failure: ListeningPlaybackError? { nil }
    var currentDuration: TimeInterval? {
        guard let item = items.first(where: { $0.songID == currentSongID }) else { return nil }
        return source == .preview ? 30 : item.duration ?? 180
    }
    var currentTime: TimeInterval {
        let value = elapsed + (startedAt.map { Date().timeIntervalSince($0) } ?? 0)
        return min(value, currentDuration ?? value)
    }

    func load(_ items: [ListeningPlaybackItem], startingAt songID: String?, at time: TimeInterval) async throws {
        let playable = source == .preview ? items.filter { $0.previewURL != nil } : items
        guard let first = playable.first else { throw ListeningPlaybackError.emptyQueue }
        self.items = playable
        queuedSongIDs = playable.map(\.songID)
        currentSongID = playable.first { $0.songID == songID }?.songID ?? first.songID
        elapsed = time; startedAt = nil; phase = .paused
    }
    func play() async throws {
        guard currentSongID != nil else { throw ListeningPlaybackError.emptyQueue }
        if startedAt == nil { startedAt = Date() }
        phase = .playing
    }
    func pause() {
        if let startedAt { elapsed += Date().timeIntervalSince(startedAt) }
        startedAt = nil
        if currentSongID != nil { phase = .paused }
    }
    func skipToNext() async throws { try move(by: 1) }
    func skipToPrevious() async throws { try move(by: -1) }
    func skip(to songID: String) async throws {
        guard queuedSongIDs.contains(songID) else { throw ListeningPlaybackError.songUnavailable(songID) }
        currentSongID = songID; restartClock()
    }
    func stop() { items = []; queuedSongIDs = []; currentSongID = nil; startedAt = nil; elapsed = 0; phase = .stopped }
    private func move(by delta: Int) throws {
        guard let currentSongID, let index = queuedSongIDs.firstIndex(of: currentSongID),
              queuedSongIDs.indices.contains(index + delta) else { throw ListeningPlaybackError.queueBoundary }
        self.currentSongID = queuedSongIDs[index + delta]; restartClock()
    }
    private func restartClock() { elapsed = 0; if startedAt != nil { startedAt = Date() } }
}
#endif
