import Foundation

struct TimetableDraftPerformance: Identifiable, Equatable, Hashable, Sendable {
    var id: UUID
    var artistName: String {
        didSet {
            if ArtistNameMatching.normalized(oldValue) != ArtistNameMatching.normalized(artistName) {
                disconnectArtist()
            }
        }
    }
    private(set) var appleMusicArtistID: String?
    private(set) var artistAvatarURL: String?
    var startsAt: Date
    var endsAt: Date
    var isInterested: Bool

    init(
        id: UUID = UUID(),
        artistName: String,
        startsAt: Date,
        endsAt: Date,
        isInterested: Bool = false
    ) {
        self.id = id
        self.artistName = artistName
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.isInterested = isInterested
    }

    init(from performance: TimetablePerformance) {
        self.id = performance.id
        self.artistName = performance.artistName
        self.appleMusicArtistID = performance.appleMusicArtistID
        self.artistAvatarURL = performance.artistAvatarURL
        self.startsAt = performance.startsAt
        self.endsAt = performance.endsAt
        self.isInterested = performance.isInterested
    }

    func buildPerformance() throws -> TimetablePerformance {
        let performance = try TimetablePerformance(
            id: id,
            artistName: artistName,
            startsAt: startsAt,
            endsAt: endsAt,
            appleMusicArtistID: appleMusicArtistID,
            artistAvatarURL: artistAvatarURL
        )
        performance.isInterested = isInterested
        return performance
    }

    mutating func connectArtist(_ artist: RecognizedArtist) {
        artistName = artist.canonicalName
        appleMusicArtistID = artist.id
        artistAvatarURL = artist.avatarURL?.absoluteString
    }

    mutating func disconnectArtist() {
        appleMusicArtistID = nil
        artistAvatarURL = nil
    }

    /// Keeps a link the user already had for the same set; never clears one.
    mutating func inheritArtistLink(from previous: TimetableDraftPerformance) {
        guard let id = previous.appleMusicArtistID else { return }
        appleMusicArtistID = id
        artistAvatarURL = previous.artistAvatarURL
    }
}

struct TimetableDraftStage: Identifiable, Equatable, Hashable, Sendable {
    var id: UUID
    var name: String
    var sortOrder: Int
    var performances: [TimetableDraftPerformance]

    init(
        id: UUID = UUID(),
        name: String,
        sortOrder: Int = 0,
        performances: [TimetableDraftPerformance] = []
    ) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.performances = performances
    }

    init(from stage: TimetableStage) {
        self.id = stage.id
        self.name = stage.name
        self.sortOrder = stage.sortOrder
        self.performances = stage.orderedPerformances.map(TimetableDraftPerformance.init)
    }

    func buildStage() throws -> TimetableStage {
        let perfs = try performances.map { try $0.buildPerformance() }
        return try TimetableStage(
            id: id,
            name: name,
            sortOrder: sortOrder,
            performances: perfs
        )
    }
}

struct TimetableDraftDay: Identifiable, Equatable, Hashable, Sendable {
    var id: UUID
    var date: Date
    var stages: [TimetableDraftStage]

    init(
        id: UUID = UUID(),
        date: Date,
        stages: [TimetableDraftStage] = []
    ) {
        self.id = id
        self.date = date
        self.stages = stages
    }

    init(from day: TimetableDay) {
        self.id = day.id
        self.date = day.date
        self.stages = day.orderedStages.map(TimetableDraftStage.init)
    }

    func buildDay() throws -> TimetableDay {
        let builtStages = try stages.map { try $0.buildStage() }
        return try TimetableDay(id: id, date: date, stages: builtStages)
    }
}

struct TimetableDraft: Equatable, Sendable {
    var timeZoneIdentifier: String
    var days: [TimetableDraftDay]

    init(timeZoneIdentifier: String = "Asia/Shanghai", days: [TimetableDraftDay] = []) {
        self.timeZoneIdentifier = timeZoneIdentifier
        self.days = days
    }

    init(from timetable: Timetable) {
        self.timeZoneIdentifier = timetable.timeZoneIdentifier
        self.days = timetable.orderedDays.map(TimetableDraftDay.init)
    }

    func buildTimetable(id: UUID = UUID()) throws -> Timetable {
        let builtDays = try days.map { try $0.buildDay() }
        return try Timetable(id: id, timeZoneIdentifier: timeZoneIdentifier, days: builtDays)
    }
}
