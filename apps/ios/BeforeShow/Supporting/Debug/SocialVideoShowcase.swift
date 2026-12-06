#if DEBUG
import Foundation
import Observation
import SwiftData
import SwiftUI
import UIKit

extension Notification.Name {
    static let socialShowcaseOpenPick = Notification.Name("BeforeShow.socialShowcaseOpenPick")
    static let socialShowcaseClosePick = Notification.Name("BeforeShow.socialShowcaseClosePick")
    static let socialShowcaseStartFootprintScroll = Notification.Name("BeforeShow.socialShowcaseStartFootprintScroll")
}

struct SocialVideoShowcasePayload: Codable, Sendable {
    struct ArtistInput: Codable, Sendable {
        let name: String
        let appleMusicArtistID: String
        let avatarURL: String?
    }

    struct ShowInput: Codable, Sendable {
        let name: String
        let city: String?
        let venueName: String?
        let venueAddress: String?
        let dateISO: String
        let startTimeISO: String?
        let coverImageURL: String?
        let sourceURL: String?
        let artists: [ArtistInput]
    }

    struct AlbumInput: Codable, Sendable {
        let id: String
        let title: String
        let artistID: String
        let artistName: String
        let artworkURL: String?
        let releaseDateISO: String?
        let trackCount: Int?
        let trackTitles: [String]?
    }

    struct FootprintInput: Codable, Sendable {
        let name: String
        let city: String?
        let venueName: String?
        let dateISO: String
        let coverImageURL: String?
        let artistNames: [String]
        let rating: Int?
    }

    struct TimingInput: Codable, Sendable {
        let tossDuration: Double?
        let tossPressAt: Double?
        let tossHoldDuration: Double?
        let currentShowDuration: Double?
        let footprintsTopHold: Double?
        let footprintsScrollDuration: Double?
        let footprintsBottomHold: Double?
        let footprintsScrollTargetY: Double?
    }

    let readyFile: String?
    let goFile: String?
    let doneFile: String?
    let currentShow: ShowInput
    let albums: [AlbumInput]
    let footprints: [FootprintInput]
    let timing: TimingInput?
}

@MainActor
@Observable
final class SocialVideoShowcaseController {
    static let shared = SocialVideoShowcaseController()

    let payload: SocialVideoShowcasePayload?
    private(set) var isRecordingGoReceived = false
    private(set) var hasSignaledReady = false
    private(set) var hasCompletedChoreography = false

    var isActive: Bool { payload != nil }

    private init() {
        let args = ProcessInfo.processInfo.arguments
        guard let flagIdx = args.firstIndex(of: "--social-video-payload"),
              args.indices.contains(flagIdx + 1) else {
            payload = nil
            return
        }
        let path = args[flagIdx + 1]
        guard let data = FileManager.default.contents(atPath: path),
              let decoded = try? JSONDecoder().decode(SocialVideoShowcasePayload.self, from: data) else {
            payload = nil
            return
        }
        payload = decoded
    }

    func makePersistenceStartup() -> PersistenceStartup {
        let payload = self.payload
        return PersistenceStartup(
            isBackgroundLaunch: { false },
            begin: { _ in .invalid },
            end: { _ in },
            load: { try ModelContainerFactory.make(isStoredInMemoryOnly: true) },
            prepare: { container in
                guard let payload else { return }
                Self.seed(payload: payload, in: container.mainContext)
            }
        )
    }

    func makeCatalogService() -> any ListeningMusicCatalogServicing {
        SocialShowcaseCatalogService(payload: payload)
    }

    func makeArtistSearchService() -> any ArtistSearchServicing {
        ListeningFixtureArtistSearch(fails: false)
    }

    func preloadImages() async {
        guard let payload else { return }
        var urls: Set<URL> = []
        if let url = ShowCoverReference.url(payload.currentShow.coverImageURL) { urls.insert(url) }
        for artist in payload.currentShow.artists {
            if let url = ShowCoverReference.url(artist.avatarURL) { urls.insert(url) }
        }
        for album in payload.albums {
            if let url = ShowCoverReference.url(album.artworkURL) { urls.insert(url) }
        }
        for footprint in payload.footprints {
            if let url = ShowCoverReference.url(footprint.coverImageURL) { urls.insert(url) }
        }
        await withTaskGroup(of: Void.self) { group in
            for url in urls {
                group.addTask {
                    _ = await ShowCoverImageCache.shared.image(from: url)
                    if url.isFileURL {
                        _ = await FootprintLocalCoverCache.image(at: url)
                    }
                }
            }
        }
    }

    func markReadyAndWaitForGo() async {
        guard let payload, !hasSignaledReady else { return }
        hasSignaledReady = true
        if let readyFile = payload.readyFile {
            try? "ready\n".write(toFile: readyFile, atomically: true, encoding: .utf8)
        }
        if let goFile = payload.goFile {
            let deadline = Date().addingTimeInterval(15)
            while !FileManager.default.fileExists(atPath: goFile), Date() < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
        } else {
            try? await Task.sleep(for: .milliseconds(600))
        }
        isRecordingGoReceived = true
    }

    func runChoreography(setTab: @escaping @MainActor (BeforeShowTab) -> Void) async {
        guard let payload, !hasCompletedChoreography else { return }
        await preloadImages()
        setTab(.listen)

        // Wait briefly for Listen room to hydrate the seeded discs, then open 冲天抛洒.
        let hydrateDeadline = Date().addingTimeInterval(8)
        while Date() < hydrateDeadline {
            if let room = ListeningRoomSessionStore.shared.room,
               room.show != nil,
               !room.discs.isEmpty {
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        NotificationCenter.default.post(name: .socialShowcaseOpenPick, object: nil)
        try? await Task.sleep(for: .milliseconds(550))

        await markReadyAndWaitForGo()

        let timing = payload.timing
        let tossDuration = timing?.tossDuration ?? 5.8
        let currentDuration = timing?.currentShowDuration ?? 4.0
        let footprintsTopHold = timing?.footprintsTopHold ?? 0.9
        let footprintsScrollDuration = timing?.footprintsScrollDuration ?? 3.8
        let footprintsBottomHold = timing?.footprintsBottomHold ?? 1.2

        // Scene 1: 听 -> 挑一张 -> 冲天抛洒
        try? await Task.sleep(for: .milliseconds(Int(tossDuration * 1000)))

        // Scene 2: 当前现场 (switch tab underneath while fullScreenCover slides away)
        setTab(.current)
        NotificationCenter.default.post(name: .socialShowcaseClosePick, object: nil)
        try? await Task.sleep(for: .milliseconds(Int(currentDuration * 1000)))

        // Scene 3: 足迹 -> 全部现场
        withAnimation(.easeInOut(duration: 0.25)) {
            setTab(.footprints)
        }
        try? await Task.sleep(for: .milliseconds(Int(footprintsTopHold * 1000)))
        NotificationCenter.default.post(name: .socialShowcaseStartFootprintScroll, object: nil)
        try? await Task.sleep(for: .milliseconds(Int((footprintsScrollDuration + footprintsBottomHold) * 1000)))

        hasCompletedChoreography = true
        if let doneFile = payload.doneFile {
            try? "done\n".write(toFile: doneFile, atomically: true, encoding: .utf8)
        }
    }

    // MARK: - Seeding

    private static func parseDate(_ iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: iso) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: iso) { return d }
        let dayOnly = DateFormatter()
        dayOnly.locale = Locale(identifier: "en_US_POSIX")
        dayOnly.timeZone = TimeZone(identifier: "Asia/Shanghai")
        dayOnly.dateFormat = "yyyy-MM-dd"
        return dayOnly.date(from: iso)
    }

    private static func seed(payload: SocialVideoShowcasePayload, in context: ModelContext) {
        let shanghaiTZ = TimeZone(identifier: "Asia/Shanghai")?.secondsFromGMT() ?? 28_800
        let now = Date()
        let showDate = parseDate(payload.currentShow.dateISO) ?? now.addingTimeInterval(6 * 86_400)
        let startTime = parseDate(payload.currentShow.startTimeISO) ?? showDate
        let artistSlots = payload.currentShow.artists.map {
            ArtistSlot(name: $0.name, avatarURL: $0.avatarURL, appleMusicArtistID: $0.appleMusicArtistID)
        }

        do {
            let current = try Show(
                name: payload.currentShow.name,
                date: showDate,
                startTime: startTime,
                timeZoneSecondsFromGMT: shanghaiTZ,
                timeZoneIdentifier: "Asia/Shanghai",
                city: payload.currentShow.city,
                venueName: payload.currentShow.venueName,
                venueAddress: payload.currentShow.venueAddress,
                artists: artistSlots,
                coverImageURL: payload.currentShow.coverImageURL,
                sourceURL: payload.currentShow.sourceURL
            )
            context.insert(current)
            context.insert(CurrentShowSelection(selectedShowID: current.id))

            // Seed albums, songs, and artist catalog snapshots so Listen & 冲天抛洒 render immediately.
            var albumsByArtist: [String: [String]] = [:]
            var songsByArtist: [String: [String]] = [:]
            for album in payload.albums {
                let count = max(album.trackCount ?? 8, 1)
                let titles = album.trackTitles ?? []
                var trackIDs: [String] = []
                for idx in 0..<min(count, 12) {
                    let songID = "social-song-\(album.id)-\(idx)"
                    trackIDs.append(songID)
                    let title = titles.indices.contains(idx) ? titles[idx] : "\(album.title) · Track \(idx + 1)"
                    context.insert(CatalogSong(
                        appleMusicSongID: songID,
                        title: title,
                        artistName: album.artistName,
                        albumID: album.id,
                        albumTitle: album.title,
                        artworkURL: album.artworkURL,
                        duration: 215,
                        performerArtistIDs: [album.artistID],
                        performerArtistNames: [album.artistName],
                        previewURL: nil
                    ))
                }
                context.insert(CatalogAlbum(
                    appleMusicAlbumID: album.id,
                    title: album.title,
                    artworkURL: album.artworkURL,
                    releaseDate: parseDate(album.releaseDateISO),
                    artistIDs: [album.artistID],
                    artistNames: [album.artistName],
                    orderedTrackIDs: trackIDs
                ))
                albumsByArtist[album.artistID, default: []].append(album.id)
                songsByArtist[album.artistID, default: []].append(contentsOf: trackIDs)
            }

            for artist in payload.currentShow.artists {
                let songIDs = songsByArtist[artist.appleMusicArtistID] ?? []
                let albumIDs = albumsByArtist[artist.appleMusicArtistID] ?? []
                context.insert(ArtistCatalogSnapshot(
                    artistID: artist.appleMusicArtistID,
                    artistName: artist.name,
                    artworkURL: artist.avatarURL,
                    orderedSongIDs: songIDs,
                    topSongIDs: Array(songIDs.prefix(4)),
                    albumIDs: albumIDs
                ))
            }

            // Seed ended footprints so 足迹 -> 全部现场 shows a rich multi-year poster wall.
            for item in payload.footprints {
                let fpDate = parseDate(item.dateISO) ?? now.addingTimeInterval(-30 * 86_400)
                let endedAt = fpDate.addingTimeInterval(2.5 * 3_600)
                let fpShow = try Show(
                    name: item.name,
                    date: fpDate,
                    startTime: fpDate,
                    timeZoneSecondsFromGMT: shanghaiTZ,
                    timeZoneIdentifier: "Asia/Shanghai",
                    city: item.city,
                    venueName: item.venueName,
                    artists: item.artistNames.map { ArtistSlot(name: $0, avatarURL: nil) },
                    coverImageURL: item.coverImageURL,
                    endedAt: endedAt
                )
                if let rating = item.rating {
                    try? fpShow.setClosingRitual(rating: rating, note: nil)
                }
                context.insert(fpShow)
            }

            try context.save()
            try OpeningFamiliarityCoordinator.captureDueBaselines(in: context)
            try OpeningFamiliarityCoordinator.resolveAvailableTiers(in: context)
        } catch {
            assertionFailure("Failed to seed SocialVideoShowcase: \(error)")
        }
    }
}

private struct SocialShowcaseCatalogService: ListeningMusicCatalogServicing {
    let payload: SocialVideoShowcasePayload?

    func currentAuthorizationStatus() -> ListeningMusicAuthorizationStatus { .authorized }
    func requestAuthorization() async -> ListeningMusicAuthorizationStatus { .authorized }
    func currentAccess() async -> ListeningMusicAccess {
        ListeningMusicAccess(authorizationStatus: .authorized, catalogPlaybackAccess: .available)
    }

    func fetchArtistCatalog(artistID: String, fetchedAt: Date) async throws -> ListeningArtistCatalogPayload {
        let albums = (payload?.albums ?? []).filter { $0.artistID == artistID }
        let artistName = payload?.currentShow.artists.first(where: { $0.appleMusicArtistID == artistID })?.name ?? ""
        var songs: [ListeningCatalogSongPayload] = []
        var albumPayloads: [ListeningCatalogAlbumPayload] = []
        for album in albums {
            let count = max(album.trackCount ?? 8, 1)
            let titles = album.trackTitles ?? []
            var trackIDs: [String] = []
            for idx in 0..<min(count, 12) {
                let songID = "social-song-\(album.id)-\(idx)"
                trackIDs.append(songID)
                let title = titles.indices.contains(idx) ? titles[idx] : "\(album.title) · Track \(idx + 1)"
                songs.append(.init(
                    songID: songID,
                    title: title,
                    artistName: album.artistName,
                    albumID: album.id,
                    albumTitle: album.title,
                    artworkURL: album.artworkURL,
                    duration: 215,
                    performerArtistIDs: [album.artistID],
                    performerArtistNames: [album.artistName],
                    previewURL: nil
                ))
            }
            albumPayloads.append(.init(
                albumID: album.id,
                title: album.title,
                artworkURL: album.artworkURL,
                releaseDate: nil,
                artistIDs: [album.artistID],
                artistNames: [album.artistName],
                orderedTrackIDs: trackIDs
            ))
        }
        return .init(
            artistID: artistID,
            artistName: artistName,
            artworkURL: nil,
            editorialText: nil,
            genreNames: [],
            orderedSongIDs: songs.map(\.songID),
            topSongIDs: Array(songs.prefix(4).map(\.songID)),
            albumIDs: albumPayloads.map(\.albumID),
            songs: songs,
            albums: albumPayloads,
            fetchedAt: fetchedAt
        )
    }
}

struct SocialShowcaseFootprintScrollModifier: ViewModifier {
    func body(content: Content) -> some View {
        if SocialVideoShowcaseController.shared.isActive, #available(iOS 18.0, *) {
            content.modifier(SocialShowcaseFootprintScrollModifier18())
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct SocialShowcaseFootprintScrollModifier18: ViewModifier {
    @State private var scrollPosition = ScrollPosition(y: 0)
    @State private var ticker = ShowcaseScrollTicker()

    func body(content: Content) -> some View {
        content
            .scrollPosition($scrollPosition)
            .onReceive(NotificationCenter.default.publisher(for: .socialShowcaseStartFootprintScroll)) { _ in
                let timing = SocialVideoShowcaseController.shared.payload?.timing
                let duration = timing?.footprintsScrollDuration ?? 3.8
                let targetY = CGFloat(timing?.footprintsScrollTargetY ?? 680)
                ticker.start(duration: duration) { progress in
                    // Smooth cubic ease-in-out glide through 「全部现场」 poster wall
                    let eased = progress < 0.5
                        ? 4 * progress * progress * progress
                        : 1 - pow(-2 * progress + 2, 3) / 2
                    scrollPosition.scrollTo(y: targetY * CGFloat(eased))
                }
            }
            .onDisappear { ticker.stop() }
    }
}

@MainActor
private final class ShowcaseScrollTicker: NSObject {
    private var link: CADisplayLink?
    private var startedAt: CFTimeInterval?
    private var duration: Double = 3.8
    private var onProgress: ((Double) -> Void)?

    func start(duration: Double, onProgress: @escaping (Double) -> Void) {
        stop()
        self.duration = max(duration, 0.2)
        self.onProgress = onProgress
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        startedAt = nil
        onProgress = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        if startedAt == nil { startedAt = now }
        let elapsed = max(0, now - (startedAt ?? now))
        let progress = min(1, elapsed / duration)
        onProgress?(progress)
        if progress >= 1 { stop() }
    }
}
#endif
