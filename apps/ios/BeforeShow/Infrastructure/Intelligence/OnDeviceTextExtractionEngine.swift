import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 端侧语义提取产出的演出信息结构（纯值对象，与 FoundationModels 解耦）。
struct OnDeviceExtractedShowPayload: Equatable, Sendable {
    let showName: String?
    let artists: [String]
    let dateISO: String?
    let startTimeHHmm: String?
    let city: String?
    let venueName: String?
    let isDateUnannounced: Bool
}

protocol OnDeviceShowTextExtracting: Sendable {
    func extractShow(from sanitizedText: String, referenceDate: Date) async -> OnDeviceExtractedShowPayload?
}

struct LiveOnDeviceTextExtractionEngine: OnDeviceShowTextExtracting {
    let availability: any OnDeviceIntelligenceAvailabilityProviding

    init(availability: any OnDeviceIntelligenceAvailabilityProviding = LiveAppleIntelligenceAvailability()) {
        self.availability = availability
    }

    func extractShow(from sanitizedText: String, referenceDate: Date) async -> OnDeviceExtractedShowPayload? {
        let trimmed = sanitizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, availability.isAvailable else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return try? await OnDeviceIntelligenceRunner.runWithTimeout(seconds: 7.0) {
                try await Self.generateStructuredPayload(from: trimmed, referenceDate: referenceDate)
            }
        }
        #endif
        return nil
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func generateStructuredPayload(
        from text: String,
        referenceDate: Date
    ) async throws -> OnDeviceExtractedShowPayload {
        let year = Calendar.current.component(.year, from: referenceDate)
        let instructions = """
        You extract structured live music show details from Chinese or English concert posters, ticket screenshots, or chat announcements.
        Rules:
        - Only extract facts explicitly present in the input text. Never invent artists, dates, cities, or venues.
        - If a year is omitted for a month/day, assume \(year) unless clearly next year.
        - Ignore order numbers, prices, seat numbers, QR codes, and ticket-buying slogans.
        - Keep artist names clean without role labels or punctuation.
        """
        let session = LanguageModelSession(model: .default, instructions: instructions)
        let clipped = String(text.prefix(1800))
        let response = try await session.respond(
            to: "Extract live show fields from this text:\n\n\(clipped)",
            generating: GeneratedShowExtraction.self
        )
        let value = response.content
        return OnDeviceExtractedShowPayload(
            showName: Self.clean(value.showName),
            artists: Self.cleanList(value.artists),
            dateISO: Self.clean(value.dateISO),
            startTimeHHmm: Self.clean(value.startTimeHHmm),
            city: Self.clean(value.city),
            venueName: Self.clean(value.venueName),
            isDateUnannounced: value.isDateUnannounced
        )
    }

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.lowercased() != "nil",
              trimmed.lowercased() != "null" else {
            return nil
        }
        return trimmed
    }

    private static func cleanList(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in values {
            guard let item = clean(raw) else { continue }
            let key = item.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(item)
            if result.count >= 12 { break }
        }
        return result
    }
    #endif
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable(description: "Structured live music concert or festival details extracted from poster OCR or announcement text.")
private struct GeneratedShowExtraction {
    @Guide(description: "Official concert, tour, or festival title without ticket price or platform slogans.")
    var showName: String?

    @Guide(description: "Performing artist or band names mentioned in the text, up to 12 distinct names.")
    var artists: [String]

    @Guide(description: "Event date in ISO format YYYY-MM-DD when explicitly stated, otherwise nil.")
    var dateISO: String?

    @Guide(description: "Start time in 24-hour HH:mm format when explicitly stated, otherwise nil.")
    var startTimeHHmm: String?

    @Guide(description: "City name where the show takes place, without district suffixes if possible.")
    var city: String?

    @Guide(description: "Venue or livehouse name.")
    var venueName: String?

    @Guide(description: "True only when the text explicitly says the date is TBA / to be announced / 时间待定.")
    var isDateUnannounced: Bool
}
#endif
