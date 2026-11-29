import Foundation

/// Mainland China listeners use QQ 音乐、网易云、哔哩哔哩; everyone else gets Apple Music and YouTube first.
enum ListenerMarket {
    static var isMainland: Bool {
        isMainland(region: Locale.current.region?.identifier, language: Bundle.main.preferredLocalizations.first)
    }

    static func isMainland(region: String?, language: String?) -> Bool {
        region == "CN" || language == "zh-Hans"
    }
}
