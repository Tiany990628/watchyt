import Foundation

enum YouTubeError: LocalizedError {
    case network(String)
    case notPlayable(String)
    case noStream
    case badResponse

    var errorDescription: String? {
        switch self {
        case .network(let message):
            return "連不上網路，請確認 iPhone 或手錶有網路後再試一次。(\(message))"
        case .notPlayable(let reason):
            return reason
        case .noStream:
            return "這部影片目前拿不到可播放的串流，可能是年齡限制、地區限制或需要登入。換一部試試。"
        case .badResponse:
            return "YouTube 回傳的資料看不懂，請稍後再試一次。"
        }
    }
}

struct PlaybackInfo {
    var title: String
    var author: String
    var isLive: Bool
    var hlsURL: URL?
    /// height (360/480/720) -> video-only mp4 URL
    var videoURLsByHeight: [Int: URL]
    var audioURL: URL?
    var muxedURL: URL?
}

enum YouTubeService {
    private static let apiKey = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"

    // MARK: - Search

    static func search(query: String) async throws -> [VideoItem] {
        let body: [String: Any] = [
            "context": ["client": [
                "clientName": "WEB",
                "clientVersion": "2.20250312.01.00",
                "hl": "zh-TW",
                "gl": "TW"
            ]],
            "query": query
        ]
        let json = try await post(endpoint: "search", body: body)
        var results: [VideoItem] = []
        var seen = Set<String>()
        collectVideoRenderers(in: json) { renderer in
            guard let id = renderer["videoId"] as? String, !seen.contains(id) else { return }
            seen.insert(id)
            let title = runsText(renderer["title"]) ?? "未命名影片"
            let channel = runsText(renderer["ownerText"]) ?? runsText(renderer["shortBylineText"]) ?? ""
            let duration = (renderer["lengthText"] as? [String: Any])?["simpleText"] as? String
            let badges = (renderer["badges"] as? [[String: Any]]) ?? []
            let isLiveBadge = badges.contains { badge in
                let style = ((badge["metadataBadgeRenderer"] as? [String: Any])?["style"] as? String) ?? ""
                return style.contains("LIVE")
            }
            results.append(VideoItem(
                id: id,
                title: title,
                channel: channel,
                durationText: duration ?? (isLiveBadge ? "直播中" : ""),
                isLive: isLiveBadge || duration == nil && title.uppercased().contains("LIVE")
            ))
        }
        return results
    }

    private static func collectVideoRenderers(in object: Any, handler: ([String: Any]) -> Void) {
        if let dict = object as? [String: Any] {
            if let renderer = dict["videoRenderer"] as? [String: Any] {
                handler(renderer)
            }
            for value in dict.values {
                collectVideoRenderers(in: value, handler: handler)
            }
        } else if let array = object as? [Any] {
            for value in array {
                collectVideoRenderers(in: value, handler: handler)
            }
        }
    }

    private static func runsText(_ object: Any?) -> String? {
        guard let dict = object as? [String: Any] else { return nil }
        if let simple = dict["simpleText"] as? String { return simple }
        guard let runs = dict["runs"] as? [[String: Any]] else { return nil }
        let text = runs.compactMap { $0["text"] as? String }.joined()
        return text.isEmpty ? nil : text
    }

    // MARK: - Player

    static func fetchPlayback(videoID: String) async throws -> PlaybackInfo {
        var lastReason: String?
        for client in [iosClient, androidClient] {
            let body: [String: Any] = [
                "context": ["client": client],
                "videoId": videoID,
                "playbackContext": ["contentPlaybackContext": ["html5Preference": "HTML5_PREF_WANTS"]]
            ]
            let json: [String: Any]
            do {
                json = try await post(endpoint: "player", body: body)
            } catch let error as YouTubeError {
                throw error
            } catch {
                throw YouTubeError.network(error.localizedDescription)
            }
            let status = (json["playabilityStatus"] as? [String: Any])?["status"] as? String
            if status != "OK" {
                let reason = (json["playabilityStatus"] as? [String: Any])?["reason"] as? String
                lastReason = friendlyReason(status: status, reason: reason)
                continue
            }
            if let info = parsePlayback(json) {
                return info
            }
            lastReason = nil
        }
        if let lastReason {
            throw YouTubeError.notPlayable(lastReason)
        }
        throw YouTubeError.noStream
    }

    private static func friendlyReason(status: String?, reason: String?) -> String {
        switch status {
        case "LOGIN_REQUIRED":
            return "這部影片需要登入 YouTube 帳號才能看（可能是年齡限制），WatchYT 沒辦法播放。"
        case "UNPLAYABLE":
            if let reason, !reason.isEmpty {
                return "這部影片目前無法播放：\(reason)"
            }
            return "這部影片目前無法播放，可能是地區限制或版權限制。"
        case "ERROR":
            return "找不到這部影片，可能已被刪除或設為私人。"
        default:
            if let reason, !reason.isEmpty { return "無法播放：\(reason)" }
            return "這部影片目前無法播放，換一部試試。"
        }
    }

    private static func parsePlayback(_ json: [String: Any]) -> PlaybackInfo? {
        guard let streaming = json["streamingData"] as? [String: Any] else { return nil }
        let details = json["videoDetails"] as? [String: Any]
        let title = details?["title"] as? String ?? ""
        let author = details?["author"] as? String ?? ""
        let isLive = (details?["isLive"] as? Bool) ?? false
        let hlsURL = (streaming["hlsManifestUrl"] as? String).flatMap(URL.init(string:))

        var videoByHeight: [Int: URL] = [:]
        var audioURL: URL?
        var audioBitrate = 0
        let adaptive = (streaming["adaptiveFormats"] as? [[String: Any]]) ?? []
        for format in adaptive {
            guard let urlString = format["url"] as? String,
                  let url = URL(string: urlString),
                  let mime = format["mimeType"] as? String else { continue }
            if mime.hasPrefix("video/mp4"), mime.contains("avc1"),
               let height = format["height"] as? Int, [360, 480, 720].contains(height) {
                if videoByHeight[height] == nil {
                    videoByHeight[height] = url
                }
            } else if mime.hasPrefix("audio/mp4") {
                let bitrate = format["bitrate"] as? Int ?? 0
                // Prefer the standard ~128k track (itag 140); avoid ultra-low or opus.
                if audioURL == nil || (bitrate > audioBitrate && bitrate <= 160_000) {
                    audioURL = url
                    audioBitrate = bitrate
                }
            }
        }

        var muxedURL: URL?
        let formats = (streaming["formats"] as? [[String: Any]]) ?? []
        for format in formats {
            if let urlString = format["url"] as? String, let url = URL(string: urlString) {
                muxedURL = url
                break
            }
        }

        if hlsURL == nil && videoByHeight.isEmpty && muxedURL == nil {
            return nil
        }
        return PlaybackInfo(
            title: title,
            author: author,
            isLive: isLive,
            hlsURL: hlsURL,
            videoURLsByHeight: videoByHeight,
            audioURL: audioURL,
            muxedURL: muxedURL
        )
    }

    // MARK: - Clients / transport

    private static let iosClient: [String: Any] = [
        "clientName": "IOS",
        "clientVersion": "20.10.4",
        "deviceModel": "iPhone16,2",
        "osName": "iPhone",
        "osVersion": "18.3.2.22D82",
        "hl": "zh-TW",
        "gl": "TW"
    ]

    private static let androidClient: [String: Any] = [
        "clientName": "ANDROID",
        "clientVersion": "20.10.38",
        "androidSdkVersion": 35,
        "osName": "Android",
        "osVersion": "15",
        "hl": "zh-TW",
        "gl": "TW"
    ]

    private static func post(endpoint: String, body: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/\(endpoint)?key=\(apiKey)&prettyPrint=false") else {
            throw YouTubeError.badResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        do {
            let (received, _) = try await URLSession.shared.data(for: request)
            data = received
        } catch {
            throw YouTubeError.network(error.localizedDescription)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw YouTubeError.badResponse
        }
        return json
    }
}
