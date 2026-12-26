import Foundation
import SwiftUI

struct VideoItem: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var channel: String
    var durationText: String
    var isLive: Bool

    var thumbnailURL: URL? { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg") }
}

struct Category: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let query: String
    let symbol: String
}

enum Categories {
    static let all: [Category] = [
        Category(name: "熱門音樂", query: "台灣熱門音樂 MV", symbol: "music.note"),
        Category(name: "新聞", query: "台灣新聞 最新", symbol: "newspaper.fill"),
        Category(name: "遊戲", query: "熱門遊戲實況", symbol: "gamecontroller.fill"),
        Category(name: "搞笑", query: "搞笑影片 精選", symbol: "face.smiling.fill"),
        Category(name: "科技", query: "科技新聞 開箱評測", symbol: "cpu.fill"),
        Category(name: "直播", query: "新聞直播 LIVE", symbol: "dot.radiowaves.left.and.right")
    ]
}

enum Theme {
    static let accent = Color(red: 0.91, green: 0.16, blue: 0.20)
    static let background = Color(red: 0.05, green: 0.05, blue: 0.06)
    static let card = Color(red: 0.13, green: 0.13, blue: 0.15)
    static let secondaryText = Color(red: 0.72, green: 0.72, blue: 0.75)
}

enum VideoLinkParser {
    /// Extract a video id from youtube.com/watch, youtu.be, /shorts/, /live/, /embed/ links,
    /// or a bare 11-character id. Works inside a longer share text too.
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
}
