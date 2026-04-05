import SwiftUI

enum Platform: String, CaseIterable, Codable {
    case telegram = "Telegram"
    case youtube = "YouTube"
    case twitch = "Twitch"
    case tiktok = "TikTok"
    case twitter = "Twitter/X"
    case instagram = "Instagram"
    case vimeo = "Vimeo"
    case other = "Other"

    // SF Symbol name for each platform — NO emojis
    var symbolName: String {
        switch self {
        case .telegram: return "paperplane.fill"
        case .youtube: return "play.rectangle.fill"
        case .twitch: return "tv.fill"
        case .tiktok: return "music.note"
        case .twitter: return "bubble.left.fill"
        case .instagram: return "camera.fill"
        case .vimeo: return "film.fill"
        case .other: return "globe"
        }
    }

    var accentColor: Color {
        switch self {
        case .telegram: return Color(hex: "#2AABEE")
        case .youtube: return Color(hex: "#FF0000")
        case .twitch: return Color(hex: "#9146FF")
        case .tiktok: return Color(hex: "#FFFFFF") // white on dark bg
        case .twitter: return Color(hex: "#1DA1F2")
        case .instagram: return Color(hex: "#E1306C")
        case .vimeo: return Color(hex: "#1AB7EA")
        case .other: return Color(hex: "#888888")
        }
    }

    static func detect(from url: String) -> Platform {
        let lower = url.lowercased()
        if lower.contains("t.me") || lower.contains("telegram") { return .telegram }
        if lower.contains("youtube.com") || lower.contains("youtu.be") { return .youtube }
        if lower.contains("twitch.tv") { return .twitch }
        if lower.contains("tiktok.com") { return .tiktok }
        if lower.contains("twitter.com") || lower.contains("x.com") { return .twitter }
        if lower.contains("instagram.com") { return .instagram }
        if lower.contains("vimeo.com") { return .vimeo }
        return .other
    }
}
