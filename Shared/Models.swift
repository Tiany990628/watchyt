import Foundation
import SwiftUI

enum Platform: String, Codable, Hashable {
    case youtube
    case douyin
    case bilibili

    var displayName: String {
        switch self {
        case .youtube: return "YouTube"
        case .douyin: return "抖音"
        case .bilibili: return "Bilibili"
        }
    }
}

struct VideoItem: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var channel: String
    var durationText: String
    var isLive: Bool
    var platform: Platform = .youtube
    /// Original share link, needed to replay Douyin items (and short links).
    var sourceURL: String?
    /// Thumbnail URL for non-YouTube platforms.
    var thumbnail: String?
    /// Direct progressive stream URL captured at fetch time (Douyin feed).
    /// Signed URLs expire; replay failure tells the user to re-pick.
    var streamURL: String?

    var thumbnailURL: URL? {
        if let thumbnail, let url = URL(string: thumbnail) { return url }
        guard platform == .youtube else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")
    }

    var identityKey: String { "\(platform.rawValue):\(id)" }
}

extension VideoItem {
    /// Graceful migration: items saved before platforms existed decode as YouTube.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        channel = try container.decode(String.self, forKey: .channel)
        durationText = try container.decode(String.self, forKey: .durationText)
        isLive = try container.decode(Bool.self, forKey: .isLive)
        platform = try container.decodeIfPresent(Platform.self, forKey: .platform) ?? .youtube
        sourceURL = try container.decodeIfPresent(String.self, forKey: .sourceURL)
        thumbnail = try container.decodeIfPresent(String.self, forKey: .thumbnail)
        streamURL = try container.decodeIfPresent(String.self, forKey: .streamURL)
    }
}

struct Category: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let query: String
    let symbol: String
}

enum Categories {
    static var all: [Category] { [
        Category(name: L("熱門音樂"), query: "台灣熱門音樂 MV", symbol: "music.note"),
        Category(name: L("新聞"), query: "台灣新聞 最新", symbol: "newspaper.fill"),
        Category(name: L("遊戲"), query: "熱門遊戲實況", symbol: "gamecontroller.fill"),
        Category(name: L("搞笑"), query: "搞笑影片 精選", symbol: "face.smiling.fill"),
        Category(name: L("科技"), query: "科技新聞 開箱評測", symbol: "cpu.fill"),
        Category(name: L("直播"), query: "新聞直播 LIVE", symbol: "dot.radiowaves.left.and.right")
    ] }
}

/// Design tokens. Brand is the space-grey ribbon icon: every icon tile
/// is the same graphite with a white glyph (platforms read by glyph
/// shape, not colour), chrome tint is silver-white, and red is reserved
/// for semantic state only (live, favorite).
enum Theme {
    static let accent = Color(red: 0.91, green: 0.16, blue: 0.20)
    static let background = Color(red: 0.05, green: 0.05, blue: 0.06)
    static let card = Color(red: 0.13, green: 0.13, blue: 0.15)
    static let secondaryText = Color(red: 0.72, green: 0.72, blue: 0.75)
    /// Quiet icon tile for settings rows (space grey, matches app icon).
    static let graphite = Color(red: 0.23, green: 0.24, blue: 0.27)
    static let tileBorder = Color.white.opacity(0.08)
    /// Silver-white chrome tint: back buttons, checkmarks, controls.
    static let chrome = Color(red: 0.92, green: 0.93, blue: 0.95)
}

/// Press feedback for card/list rows: scale 0.96 over 150ms ease-out
/// (better-motion), retargets mid-press, off under Reduce Motion.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

enum VideoLinkParser {
    /// Extract a YouTube video id from youtube.com/watch, youtu.be, /shorts/,
    /// /live/, /embed/ links, or a bare 11-character id. Works inside a
    /// longer share text too.
    static func extractVideoID(from text: String) -> String? {
        let patterns = [
            #"(?:youtube\.com/(?:watch\?[^ \n]*v=|shorts/|live/|embed/|v/)|youtu\.be/)([A-Za-z0-9_-]{11})"#,
            #"^([A-Za-z0-9_-]{11})$"#
        ]
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: trimmed) {
                return String(trimmed[range])
            }
        }
        return nil
    }

    static func extractURL(from text: String) -> String? {
        let pattern = #"https?://[^\s<>\"，。、；：！？）】」』]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: ")].,;!?"))
    }

    /// Build a playable item from a pasted YouTube / Douyin / Bilibili link
    /// (or a whole share text containing one).
    static func makeVideoItem(from text: String) -> VideoItem? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = extractVideoID(from: trimmed) {
            return VideoItem(id: id, title: "YouTube 影片", channel: "",
                             durationText: "", isLive: false, platform: .youtube)
        }
        guard let link = extractURL(from: trimmed),
              let host = URL(string: link)?.host?.lowercased() else { return nil }
        if host.hasSuffix("douyin.com") || host.hasSuffix("iesdouyin.com") {
            return VideoItem(id: link, title: "抖音影片", channel: "",
                             durationText: "", isLive: false,
                             platform: .douyin, sourceURL: link)
        }
        if host.hasSuffix("bilibili.com") || host == "b23.tv" {
            let bvid = extractBVID(from: link) ?? link
            return VideoItem(id: bvid, title: "Bilibili 影片", channel: "",
                             durationText: "", isLive: false,
                             platform: .bilibili, sourceURL: link)
        }
        return nil
    }

    static func extractBVID(from text: String) -> String? {
        let pattern = #"(BV[0-9A-Za-z]{10})"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
