import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 送给端侧排期参谋的脱敏单场信息（纯值对象）。
struct TimetableAdvisorSlotInput: Equatable, Sendable {
    let slotID: String
    let artistName: String
    let stageName: String
    let startHHmm: String
    let endHHmm: String
    let isLockedByUser: Bool
    let seenBefore: Bool
    let highestRating: Int?
    let familiarityScore: Int
}

struct TimetableAdvisorClashGroupInput: Equatable, Sendable {
    let groupID: String
    let slots: [TimetableAdvisorSlotInput]
}

struct TimetableAdvisorDecision: Equatable, Sendable {
    let chosenSlotID: String
    let reason: String
    let splitTip: String?
}

protocol OnDeviceTimetableAdvising: Sendable {
    func advise(
        festivalName: String,
        dayLabel: String,
        clashGroups: [TimetableAdvisorClashGroupInput],
        preferredArtists: [String],
        languageCode: String
    ) async -> [TimetableAdvisorDecision]?
}

struct LiveOnDeviceTimetableAdvisorEngine: OnDeviceTimetableAdvising {
    let availability: any OnDeviceIntelligenceAvailabilityProviding

    init(availability: any OnDeviceIntelligenceAvailabilityProviding = LiveAppleIntelligenceAvailability()) {
        self.availability = availability
    }

    func advise(
        festivalName: String,
        dayLabel: String,
        clashGroups: [TimetableAdvisorClashGroupInput],
        preferredArtists: [String],
        languageCode: String
    ) async -> [TimetableAdvisorDecision]? {
        guard !clashGroups.isEmpty, availability.isAvailable else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return try? await OnDeviceIntelligenceRunner.runWithTimeout(seconds: 8.0) {
                try await Self.generateDecisions(
                    festivalName: festivalName,
                    dayLabel: dayLabel,
                    clashGroups: clashGroups,
                    preferredArtists: preferredArtists,
                    languageCode: languageCode
                )
            }
        }
        #endif
        return nil
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func generateDecisions(
        festivalName: String,
        dayLabel: String,
        clashGroups: [TimetableAdvisorClashGroupInput],
        preferredArtists: [String],
        languageCode: String
    ) async throws -> [TimetableAdvisorDecision] {
        let replyLanguage = languageCode.hasPrefix("en") ? "English" : "Simplified Chinese"
        let instructions = """
        You are a concise live-music festival timetable advisor.
        Rules:
        - Output strictly in \(replyLanguage).
        - For each clash group, pick exactly ONE slotID from that group's provided candidates.
        - If a slot has locked=true, you MUST choose that locked slotID.
        - Base reasons strictly on the provided familiarity, prior attendance, ratings, and stage timing. Never invent music facts.
        - Keep every reason understated and brief (under 22 Chinese characters or 14 English words).
        """
        let lines = clashGroups.map { group -> String in
            let options = group.slots.map { slot in
                let ratingText = slot.highestRating.map { "rating=\($0)/5" } ?? "rating=none"
                return "  - slotID=\(slot.slotID) | artist=\(slot.artistName) | stage=\(slot.stageName) | \(slot.startHHmm)-\(slot.endHHmm) | locked=\(slot.isLockedByUser) | seenBefore=\(slot.seenBefore) | \(ratingText) | listeningScore=\(slot.familiarityScore)"
            }.joined(separator: "\n")
            return "Group \(group.groupID):\n\(options)"
        }.joined(separator: "\n\n")

        let preferredLine = preferredArtists.isEmpty ? "None" : preferredArtists.prefix(12).joined(separator: ", ")
        let prompt = """
        Festival: \(festivalName) (\(dayLabel))
        User's favorite/history artists: \(preferredLine)

        Resolve these overlapping stage groups:
        \(lines)
        """
        let session = LanguageModelSession(model: .default, instructions: instructions)
        let response = try await session.respond(to: prompt, generating: GeneratedTimetableAdvice.self)
        return response.content.picks.map { pick in
            TimetableAdvisorDecision(
                chosenSlotID: pick.chosenSlotID.trimmingCharacters(in: .whitespacesAndNewlines),
                reason: pick.reason.trimmingCharacters(in: .whitespacesAndNewlines),
                splitTip: pick.splitTip?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            )
        }
    }
    #endif
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable(description: "One recommendation for a festival time-clash group.")
private struct GeneratedClashPick {
    @Guide(description: "Must exactly match one of the provided slotID values from this clash group.")
    var chosenSlotID: String

    @Guide(description: "A concise, grounded, tastefully understated reason under 22 Chinese characters or 14 English words.")
    var reason: String

    @Guide(description: "Optional brief split-set tip if two overlapping sets can be partially caught, otherwise nil.")
    var splitTip: String?
}

@available(iOS 26.0, *)
@Generable(description: "Festival clash recommendations for all overlapping time groups.")
private struct GeneratedTimetableAdvice {
    var picks: [GeneratedClashPick]
}
#endif

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
