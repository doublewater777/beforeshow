import Foundation

/// Reads a show from text shared by apps whose pages block our server (Bandsintown, Songkick),
/// e.g. "Phoebe Bridgers at Madison Square Garden on Sat, Jun 14, 2026 https://…".
enum ShowShareTextReader {
    static func draft(from text: String, recognizer: ShowScreenshotRecognitionService = .init()) -> ShowDraft? {
        let ns = NSMutableString(string: text)
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        for match in (detector?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? []).reversed() {
            ns.replaceCharacters(in: match.range, with: "\n")
        }
        // "X at Venue on Date" is one sentence; break it so name, venue and date read as separate fields.
        let lines = (ns as String)
            .replacingOccurrences(of: " at ", with: "\n")
            .replacingOccurrences(of: " on ", with: "\n")
            .replacingOccurrences(of: " @ ", with: "\n")
        guard var draft = recognizer.draft(fromRecognizedText: lines),
              draft.recognizedFields.contains(.date) else { return nil }
        draft.source = .link
        return draft
    }
}
