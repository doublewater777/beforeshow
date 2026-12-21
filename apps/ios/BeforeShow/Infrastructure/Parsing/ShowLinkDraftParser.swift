import Foundation

struct ShowLinkDraftParser {
    private let service: ShowLinkParsingService
    private let semanticTextParser: ShowTextSemanticDraftParser?

    init(
        service: ShowLinkParsingService,
        semanticTextParser: ShowTextSemanticDraftParser? = ShowTextSemanticDraftParser()
    ) {
        self.service = service
        self.semanticTextParser = semanticTextParser
    }

    func draft(from urlString: String) async throws -> ShowDraft {
        // 与 UI 来源 chip / 云端 extractShowUrl 一致：先从分享文案里提取干净链接，无协议再补 https://
        let link = Self.extractedOrNormalizedLink(urlString)
        if let url = URL(string: link), let shared = ShowShareLink.draft(from: url) {
            return shared
        }
        guard Self.isParseableHTTPURL(link) else {
            if let semanticTextParser,
               let textDraft = await semanticTextParser.draftFromAnnouncementText(urlString) {
                return textDraft
            }
            throw ShowLinkParsingError.unsupportedSource
        }
        return try await service.parse(link: link)
    }

    /// 先尝试从分享文案里挑出受支持平台的干净链接，避免整段中文文案带进请求；否则退回普通补全。
    static func extractedOrNormalizedLink(_ raw: String) -> String {
        if let resolved = AddShowPasteboardLinkSuggestion.resolve(from: raw) {
            return resolved.link
        }
        return normalizedLink(raw)
    }

    /// 过滤纯文字/无域名输入（如只复制了演出标题），避免发无效网络请求并误报 `network_failure`。
    static func isParseableHTTPURL(_ candidate: String) -> Bool {
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host()?.lowercased(),
              !host.isEmpty,
              host.contains("."),
              !host.hasPrefix("."),
              !host.hasSuffix(".") else {
            return false
        }
        return true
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
