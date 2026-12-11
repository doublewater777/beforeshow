import Foundation

/// 设备端公开演出页兜底解析器：当海外票务站对机房 IP 返回 403 / 超时时，
/// 用用户真实设备网络读取公开页面里的 Schema.org JSON-LD (`MusicEvent` / `Event`)。
enum OnDeviceEventPageParser {
    private static let eventTypeKeywords = ["event", "musicevent", "festival", "concert"]

    static func fetchDraft(
        from link: String,
        session: URLSessionProtocol
    ) async -> LinkParsedDraft? {
        guard let url = URL(string: ShowLinkDraftParser.normalizedLink(link)),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue(
            "text/html,application/xhtml+xml;q=0.9,*/*;q=0.8",
            forHTTPHeaderField: "Accept"
        )

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }

        let source = url.host().flatMap(ShowLinkPlatformCatalog.platformID(forHost:)) ?? "public"
        return parseHTML(html, source: source)
    }

    static func parseHTML(_ html: String, source: String = "public") -> LinkParsedDraft? {
        let blocks = jsonLDBlocks(in: html)
        var bestObject: [String: Any]?
        var bestScore = -1

        for block in blocks {
            guard let data = block.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) else {
                continue
            }
            walkJSON(json) { object in
                let score = eventScore(object)
                if score > bestScore {
                    bestScore = score
                    bestObject = object
                }
            }
        }

        guard bestScore >= 13, let event = bestObject else { return nil }
        return mapEventObject(event, source: source)
    }

    // MARK: - JSON-LD Extraction

    private static func jsonLDBlocks(in html: String) -> [String] {
        let pattern = #"<script\b[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>([\s\S]*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        return matches.compactMap { match in
            guard match.numberOfRanges > 1 else { return nil }
            let raw = nsHTML.substring(with: match.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return raw.isEmpty ? nil : decodeBasicEntities(raw)
        }
    }

    private static func walkJSON(_ value: Any, visit: ([String: Any]) -> Void) {
        if let array = value as? [Any] {
            for item in array { walkJSON(item, visit: visit) }
            return
        }
        guard let dict = value as? [String: Any] else { return }
        visit(dict)
        for nested in dict.values {
            walkJSON(nested, visit: visit)
        }
    }

    private static func eventScore(_ object: [String: Any]) -> Int {
        var score = 0
        let typeString = stringList(object["@type"]).joined(separator: " ").lowercased()
        if eventTypeKeywords.contains(where: { typeString.contains($0) }) { score += 8 }
        if firstNonEmptyString(object, keys: ["name", "title"]) != nil { score += 5 }
        if firstNonEmptyString(object, keys: ["startDate", "date"]) != nil { score += 5 }
        if object["location"] != nil { score += 2 }
        if object["performer"] != nil { score += 1 }
        return score
    }

    private static func mapEventObject(_ event: [String: Any], source: String) -> LinkParsedDraft? {
        guard let name = firstNonEmptyString(event, keys: ["name", "title"]),
              let rawStart = firstNonEmptyString(event, keys: ["startDate", "date"]),
              let start = parseDateTime(rawStart) else {
            return nil
        }

        let end = firstNonEmptyString(event, keys: ["endDate"]).flatMap(parseDateTime)
        let location = event["location"] as? [String: Any]
        let addressDict = location?["address"] as? [String: Any]

        let venueName = firstNonEmptyString(location, keys: ["name"]) ?? ""
        let city = firstNonEmptyString(addressDict, keys: ["addressLocality", "city"])
            ?? firstNonEmptyString(location, keys: ["city"])
            ?? ""
        let venueAddr = formatAddress(addressDict)
            ?? (location?["address"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""

        let artists = extractArtists(event["performer"])
        let coverImage = extractImageURL(event["image"])

        return LinkParsedDraft(
            name: decodeBasicEntities(name),
            city: decodeBasicEntities(city),
            date: start.date,
            startTime: start.time,
            startDateTime: start.isoDateTime,
            endDate: end?.date,
            endTime: end?.time,
            endDateTime: end?.isoDateTime,
            timeZoneIdentifier: firstNonEmptyString(event, keys: ["timeZone", "timezone"]),
            endTimeZoneIdentifier: nil,
            venueName: decodeBasicEntities(venueName),
            venueAddr: decodeBasicEntities(venueAddr),
            artist: artists.joined(separator: ", "),
            coverImageURL: coverImage,
            artistAvatarURLs: [],
            priceRange: "",
            source: source
        )
    }

    // MARK: - Field Helpers

    private struct ParsedDate {
        let date: String
        let time: String?
        let isoDateTime: String?
    }

    private static func parseDateTime(_ raw: String) -> ParsedDate? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let dateRange = trimmed.range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression) else {
            return nil
        }
        let date = String(trimmed[dateRange])

        var time: String?
        if let timeMatch = trimmed.range(of: #"(?:T|\s)(\d{2}:\d{2})"#, options: .regularExpression) {
            let token = String(trimmed[timeMatch])
            time = String(token.dropFirst())
        }

        let hasOffset = trimmed.hasSuffix("Z")
            || trimmed.range(of: #"[+-]\d{2}:\d{2}$"#, options: .regularExpression) != nil
        let iso = (time != nil && hasOffset) ? trimmed : nil
        return ParsedDate(date: date, time: time, isoDateTime: iso)
    }

    private static func formatAddress(_ dict: [String: Any]?) -> String? {
        guard let dict else { return nil }
        let parts = ["streetAddress", "addressLocality", "addressRegion", "postalCode"]
            .compactMap { (dict[$0] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func extractArtists(_ raw: Any?) -> [String] {
        var names: [String] = []
        func visit(_ item: Any?) {
            if let array = item as? [Any] {
                array.forEach(visit)
            } else if let str = item as? String {
                let clean = decodeBasicEntities(str).trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { names.append(clean) }
            } else if let dict = item as? [String: Any],
                      let name = firstNonEmptyString(dict, keys: ["name"]) {
                names.append(decodeBasicEntities(name))
            }
        }
        visit(raw)
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    private static func extractImageURL(_ raw: Any?) -> String? {
        if let str = raw as? String, !str.isEmpty { return str }
        if let array = raw as? [Any] {
            for item in array {
                if let url = extractImageURL(item) { return url }
            }
        }
        if let dict = raw as? [String: Any] {
            return firstNonEmptyString(dict, keys: ["url", "contentUrl"])
        }
        return nil
    }

    private static func firstNonEmptyString(_ dict: [String: Any]?, keys: [String]) -> String? {
        guard let dict else { return nil }
        for key in keys {
            if let str = dict[key] as? String {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func stringList(_ raw: Any?) -> [String] {
        if let str = raw as? String { return [str] }
        if let arr = raw as? [String] { return arr }
        return []
    }

    private static func decodeBasicEntities(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
