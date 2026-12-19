import Foundation

struct ShowLinkDraftParser {
    private let service: ShowLinkParsingService

    init(service: ShowLinkParsingService) {
        self.service = service
    }

    func draft(from urlString: String) async throws -> ShowDraft {
        // 与 UI 来源 chip / 云端 extractShowUrl 一致：无协议先补 https://
        let link = Self.normalizedLink(urlString)
        if let url = URL(string: link), let shared = ShowShareLink.draft(from: url) {
            return shared
        }
        return try await service.parse(link: link)
    }

    /// 粘贴无协议域名时补上 https://，避免 UI 已识别但提交 new URL 失败。
    static func normalizedLink(_ urlString: String) -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        if trimmed.contains("://") { return trimmed }
        if trimmed.hasPrefix("//") { return "https:" + trimmed }
        return "https://" + trimmed
    }
}
