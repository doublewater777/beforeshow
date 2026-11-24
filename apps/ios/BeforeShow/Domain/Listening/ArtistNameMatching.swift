import Foundation

enum ArtistNameMatching {
    private static let simplified = StringTransform("Traditional-Simplified")
    private static let traditional = StringTransform("Simplified-Traditional")

    /// A remote-query cache key must preserve the original script.
    static func searchKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .split { $0.isWhitespace || $0.isNewline }
            .joined(separator: " ")
    }

    static func normalized(_ name: String) -> String {
        let converted = name.applyingTransform(simplified, reverse: false) ?? name
        return searchKey(converted)
    }

    static func contains(_ text: String, query: String) -> Bool {
        let query = normalized(query)
        return query.isEmpty || normalized(text).localizedStandardContains(query)
    }

    /// Local spellings for comparing saved identities; these do not create remote searches.
    static func nameVariants(for name: String) -> [String] {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var queries: [String] = []
        var seen = Set<String>()
        func append(_ value: String) {
            let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty && seen.insert(cleaned.lowercased()).inserted { queries.append(cleaned) }
        }
        append(trimmed)
        if let value = trimmed.applyingTransform(simplified, reverse: false) { append(value) }
        if let value = trimmed.applyingTransform(traditional, reverse: false) { append(value) }

        if let open = trimmed.lastIndex(where: { $0 == "(" || $0 == "（" }),
           trimmed.last == ")" || trimmed.last == "）" {
            append(String(trimmed[..<open]))
            append(String(trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)]))
        }

        let isHan: (Character) -> Bool = { character in
            character.unicodeScalars.contains {
                (0x3400...0x9FFF).contains($0.value) || (0x20000...0x2FA1F).contains($0.value)
            }
        }
        let han = String(trimmed.filter(isHan))
        let other = String(trimmed.filter { !isHan($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols))
        let hasLatin = other.unicodeScalars.contains {
            (65...90).contains($0.value) || (97...122).contains($0.value)
        }
        if !han.isEmpty && hasLatin {
            append(han)
            append(other)
        }
        return queries
    }

    static func uniqueExactMatch(for query: String, among candidates: [RecognizedArtist]) -> RecognizedArtist? {
        let key = normalized(query)
        guard !key.isEmpty else { return nil }
        return uniqueID(candidates.filter { normalized($0.canonicalName) == key })
    }

    /// Keep the search provider's order, admitting only candidates with a portrait.
    static func searchCandidates(_ candidates: [RecognizedArtist]) -> [RecognizedArtist] {
        var seen = Set<String>()
        return candidates.filter { $0.avatarURL != nil && seen.insert($0.id).inserted }
    }

    /// Search ranking owns spelling, aliases and suffixes among name-related results;
    /// unrelated results (e.g. a song title's performer) are skipped. Only a same-name
    /// ID collision around the preferred result requires a manual choice.
    static func automaticMatch(for query: String, among candidates: [RecognizedArtist]) -> RecognizedArtist? {
        let eligible = searchCandidates(candidates)
        guard let first = eligible.first(where: { isRelatedName(query, $0.canonicalName) }) else { return nil }
        return uniqueID(eligible.filter { hasSameName($0.canonicalName, first.canonicalName) })
    }

    /// While the user is typing, never replace their text with a different credit
    /// or promote a lower-ranked exact-name artist over the preferred related result.
    static func matchForTypedName(_ query: String, among candidates: [RecognizedArtist]) -> RecognizedArtist? {
        guard let match = automaticMatch(for: query, among: candidates),
              normalized(query) == normalized(match.canonicalName) else { return nil }
        return match
    }

    /// Same spelling, alias, containment (suffixes like 乐队), a small typo, or a
    /// cross-script rendering (落日飞车 ↔ Sunset Rollercoaster) that spelling cannot compare.
    private static func isRelatedName(_ credit: String, _ candidate: String) -> Bool {
        if isConfidentMatch(credit, candidateName: candidate) { return true }
        let a = withoutPunctuation(credit), b = withoutPunctuation(candidate)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a.contains(b) || b.contains(a) { return true }
        if editDistance(Array(a), Array(b)) <= min(a.count, b.count) / 6 { return true }

        func letters(_ name: String) -> (latin: Bool, other: Bool) {
            var result = (latin: false, other: false)
            for scalar in name.unicodeScalars where CharacterSet.letters.contains(scalar) {
                if scalar.isASCII { result.latin = true } else { result.other = true }
            }
            return result
        }
        let lhs = letters(a), rhs = letters(b)
        return (lhs.latin && !lhs.other && rhs.other && !rhs.latin)
            || (lhs.other && !lhs.latin && rhs.latin && !rhs.other)
    }

    static func isConfidentMatch(_ name: String, candidateName: String) -> Bool {
        guard !normalized(name).isEmpty else { return false }
        return normalized(name) == normalized(candidateName)
            || isAliasEquivalent(name, candidateName)
    }

    private static func isAliasEquivalent(_ lhs: String, _ rhs: String) -> Bool {
        let left = nameVariants(for: lhs).map(normalized)
        let right = Set(nameVariants(for: rhs).map(normalized))
        if left.contains(where: { right.contains($0) }) { return true }

        return hasSameName(lhs, rhs)
    }

    /// Ignore punctuation, but keep internal spaces significant ("A B" != "AB").
    private static func hasSameName(_ lhs: String, _ rhs: String) -> Bool {
        let a = withoutPunctuation(lhs)
        return !a.isEmpty && a == withoutPunctuation(rhs)
    }

    private static func withoutPunctuation(_ name: String) -> String {
        let scalars = normalized(name).unicodeScalars.filter {
            !CharacterSet.punctuationCharacters.contains($0) && !CharacterSet.symbols.contains($0)
        }
        return String(String.UnicodeScalarView(scalars))
            .split { $0.isWhitespace }
            .joined(separator: " ")
    }

    /// Optimal string alignment distance for non-empty names: a transposition is one edit.
    private static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        var previous2: [Int] = [], previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    current[j] = min(current[j], previous2[j - 2] + 1)
                }
            }
            (previous2, previous) = (previous, current)
        }
        return previous[b.count]
    }

    private static func uniqueID(_ candidates: [RecognizedArtist]) -> RecognizedArtist? {
        guard !candidates.isEmpty, Set(candidates.map(\.id)).count == 1 else { return nil }
        return candidates.first
    }
}
