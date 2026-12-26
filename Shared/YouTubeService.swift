import Foundation

enum YouTubeError: LocalizedError {
    case network(String)
    case notPlayable(String)
    case playbackFailed(message: String, diagnostics: String)
    case noStream
    case badResponse

    var errorDescription: String? {
        switch self {
        case .network(let message):
            return "連不上網路，請確認 iPhone 或手錶有網路後再試一次。(\(message))"
        case .notPlayable(let reason):
            return reason
        case .playbackFailed(let message, _):
            return message
        case .noStream:
            return L("這部影片目前拿不到可播放的串流，可能是年齡限制、地區限制或需要登入。換一部試試。")
        case .badResponse:
            return L("YouTube 回傳的資料看不懂，請稍後再試一次。")
        }
    }

    var diagnostics: String? {
        if case .playbackFailed(_, let diagnostics) = self, !diagnostics.isEmpty {
            return diagnostics
        }
        return nil
    }
}

struct PlaybackInfo {
    var title: String = ""
    var author: String = ""
    var isLive: Bool = false
    var durationSeconds: Double?
    var hlsURL: URL?
    /// height -> muxed (audio+video) progressive mp4 URL, e.g. itag 18 = 360p
    var muxedURLsByHeight: [Int: URL] = [:]
    /// height (360/480/720) -> video-only mp4 URL
    var videoURLsByHeight: [Int: URL] = [:]
    var audioURL: URL?
    /// One short, screenshot-friendly line per client tried. No URLs or tokens.
    var diagnostics: [String] = []
    /// HTTP headers the stream CDN requires (Bilibili/Douyin Referer + UA).
    var headers: [String: String] = [:]

    var hasCandidate: Bool {
        hlsURL != nil || !muxedURLsByHeight.isEmpty
            || (!videoURLsByHeight.isEmpty && audioURL != nil)
    }
}

enum YouTubeService {
    private static let apiKey = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
    private static let webUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
        + "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"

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
        let json = try await post(endpoint: "search", body: body, userAgent: webUserAgent)
        var results: [VideoItem] = []
        var seen = Set<String>()
        collectVideoRenderers(in: json) { renderer in
            guard let id = renderer["videoId"] as? String, !seen.contains(id) else { return }
            seen.insert(id)
            let title = runsText(renderer["title"]) ?? L("未命名影片")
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
                durationText: duration ?? (isLiveBadge ? L("直播中") : ""),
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

    /// Collect stream candidates across several InnerTube clients.
    ///
    /// The IOS client is OK for most videos but, for VOD, returns neither an
    /// HLS manifest nor muxed formats — only separate fragmented-MP4
    /// video/audio, which AVPlayer compositions fail on. ANDROID_VR returns a
    /// muxed progressive stream (itag 18) and TVHTML5 sometimes returns HLS,
    /// but both are bot-gated from datacenter IPs; on a residential connection
    /// they usually pass. So: try every client (stopping early only on HLS,
    /// the best candidate), merge what each offers, and let the player prefer
    /// HLS → muxed → adaptive composition.
    static func fetchPlayback(video: VideoItem) async throws -> PlaybackInfo {
        switch video.platform {
        case .youtube:
            return try await fetchYouTubePlayback(videoID: video.id)
        case .bilibili:
            return try await BilibiliService.fetchPlayback(video: video)
        case .douyin:
            return try await DouyinService.fetchPlayback(video: video)
        }
    }

    private static func fetchYouTubePlayback(videoID: String) async throws -> PlaybackInfo {
        let visitorData = await fetchVisitorData()
        var merged = PlaybackInfo()
        var sawOK = false

        for profile in playbackProfiles {
            var context = profile.context
            if let visitorData {
                context["visitorData"] = visitorData
            }
            let body: [String: Any] = [
                "context": ["client": context],
                "videoId": videoID,
                "contentCheckOk": true,
                "racyCheckOk": true
            ]
            let json: [String: Any]
            do {
                json = try await post(endpoint: "player", body: body,
                                      userAgent: profile.userAgent,
                                      visitorData: visitorData, timeout: 12)
            } catch {
                merged.diagnostics.append("\(profile.label) 連線失敗")
                continue
            }
            let status = (json["playabilityStatus"] as? [String: Any])?["status"] as? String
            guard status == "OK" else {
                merged.diagnostics.append("\(profile.label) \(shortStatus(status))")
                continue
            }
            sawOK = true
            let hadHLS = merged.hlsURL != nil
            let hadMuxed = !merged.muxedURLsByHeight.isEmpty
            merge(parsePlayback(json), into: &merged)
            if merged.hlsURL != nil && !hadHLS {
                merged.diagnostics.append("\(profile.label) HLS")
                break // HLS is the best candidate; stop spending time.
            } else if !merged.muxedURLsByHeight.isEmpty && !hadMuxed {
                merged.diagnostics.append("\(profile.label) 整合串流")
            } else if !merged.videoURLsByHeight.isEmpty {
                merged.diagnostics.append("\(profile.label) 可播但無 HLS")
            } else {
                merged.diagnostics.append("\(profile.label) 可播但無串流")
            }
        }

        if merged.hasCandidate {
            return merged
        }
        let diagnostics = merged.diagnostics.joined(separator: "・")
        if sawOK {
            throw YouTubeError.playbackFailed(
                message: L("這部影片目前拿不到可播放的串流，可能是年齡限制、地區限制或需要登入。換一部試試。"),
                diagnostics: diagnostics)
        }
        throw YouTubeError.playbackFailed(
            message: L("這部影片目前無法播放，可能是年齡限制、地區限制或需要登入。換一部試試。"),
            diagnostics: diagnostics)
    }

    private static func shortStatus(_ status: String?) -> String {
        switch status {
        case "LOGIN_REQUIRED": return L("需要登入")
        case "UNPLAYABLE": return L("無法播放")
        case "ERROR": return L("找不到影片")
        case "LIVE_STREAM_OFFLINE": return L("直播已結束")
        default: return L("無法播放")
        }
    }

    private static func merge(_ info: PlaybackInfo?, into merged: inout PlaybackInfo) {
        guard let info else { return }
        if merged.title.isEmpty { merged.title = info.title }
        if merged.author.isEmpty { merged.author = info.author }
        merged.isLive = merged.isLive || info.isLive
        if merged.durationSeconds == nil { merged.durationSeconds = info.durationSeconds }
        if merged.hlsURL == nil { merged.hlsURL = info.hlsURL }
        for (height, url) in info.muxedURLsByHeight where merged.muxedURLsByHeight[height] == nil {
            merged.muxedURLsByHeight[height] = url
        }
        for (height, url) in info.videoURLsByHeight where merged.videoURLsByHeight[height] == nil {
            merged.videoURLsByHeight[height] = url
        }
        if merged.audioURL == nil { merged.audioURL = info.audioURL }
    }

    private static func parsePlayback(_ json: [String: Any]) -> PlaybackInfo? {
        guard let streaming = json["streamingData"] as? [String: Any] else { return nil }
        let details = json["videoDetails"] as? [String: Any]
        var info = PlaybackInfo()
        info.title = details?["title"] as? String ?? ""
        info.author = details?["author"] as? String ?? ""
        info.isLive = (details?["isLive"] as? Bool) ?? (details?["isLiveContent"] as? Bool) ?? false
        if let length = details?["lengthSeconds"] as? String {
            info.durationSeconds = Double(length)
        }
        info.hlsURL = (streaming["hlsManifestUrl"] as? String).flatMap(URL.init(string:))

        var audioBitrate = 0
        let adaptive = (streaming["adaptiveFormats"] as? [[String: Any]]) ?? []
        for format in adaptive {
            guard let urlString = format["url"] as? String,
                  let url = URL(string: urlString),
                  let mime = format["mimeType"] as? String else { continue }
            if mime.hasPrefix("video/mp4"), mime.contains("avc1"),
               let height = format["height"] as? Int, [360, 480, 720].contains(height) {
                if info.videoURLsByHeight[height] == nil {
                    info.videoURLsByHeight[height] = url
                }
            } else if mime.hasPrefix("audio/mp4") {
                let bitrate = format["bitrate"] as? Int ?? 0
                // Prefer the standard ~128k track (itag 140); avoid ultra-low or opus.
                if info.audioURL == nil || (bitrate > audioBitrate && bitrate <= 160_000) {
                    info.audioURL = url
                    audioBitrate = bitrate
                }
            }
        }

        let formats = (streaming["formats"] as? [[String: Any]]) ?? []
        for format in formats {
            guard let urlString = format["url"] as? String,
                  let url = URL(string: urlString),
                  let mime = format["mimeType"] as? String,
                  mime.hasPrefix("video/mp4") else { continue }
            let height = (format["height"] as? Int) ?? inferredHeight(itag: format["itag"] as? Int)
            guard let height, info.muxedURLsByHeight[height] == nil else { continue }
            info.muxedURLsByHeight[height] = url
        }

        return info
    }

    private static func inferredHeight(itag: Int?) -> Int? {
        switch itag {
        case 18: return 360
        case 22: return 720
        case 59, 78: return 480
        default: return nil
        }
    }

    // MARK: - Visitor data

    /// A fresh visitorData clears YouTube's soft bot-gating for the keyless
    /// clients. Best effort: playback still proceeds without it.
    private static func fetchVisitorData() async -> String? {
        guard let url = URL(string: "https://www.youtube.com/") else { return nil }
        var request = URLRequest(url: url)
        request.setValue(webUserAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 8
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8),
              let start = html.range(of: "\"visitorData\":\"") else { return nil }
        let rest = html[start.upperBound...]
        guard let end = rest.range(of: "\"") else { return nil }
        let token = String(rest[..<end.lowerBound])
        return token.isEmpty ? nil : token
    }

    // MARK: - Client profiles / transport

    private struct ClientProfile {
        let label: String
        let context: [String: Any]
        let userAgent: String
    }

    private static let playbackProfiles: [ClientProfile] = [
        ClientProfile(
            label: "IOS",
            context: [
                "clientName": "IOS",
                "clientVersion": "20.30.4",
                "deviceMake": "Apple",
                "deviceModel": "iPhone17,1",
                "osName": "iPhone",
                "osVersion": "18.3.2.22D82",
                "utcOffsetMinutes": 0,
                "hl": "zh-TW",
                "gl": "TW"
            ],
            userAgent: "com.google.ios.youtube/20.30.4 (iPhone17,1; U; CPU iOS 18_3_2 like Mac OS X;)"
        ),
        ClientProfile(
            label: "VR",
            context: [
                "clientName": "ANDROID_VR",
                "clientVersion": "1.62.27",
                "deviceMake": "Oculus",
                "deviceModel": "Quest 3",
                "osName": "Android",
                "osVersion": "12L",
                "androidSdkVersion": 32,
                "utcOffsetMinutes": 0,
                "hl": "zh-TW",
                "gl": "TW"
            ],
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.62.27 "
                + "(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
        ),
        ClientProfile(
            label: "TV",
            context: [
                "clientName": "TVHTML5",
                "clientVersion": "7.20250120.19.00",
                "hl": "zh-TW",
                "gl": "TW"
            ],
            userAgent: "Mozilla/5.0 (PlayStation; PlayStation 4/12.00) "
                + "AppleWebKit/605.1.15 (KHTML, like Gecko)"
        ),
        ClientProfile(
            label: "ANDROID",
            context: [
                "clientName": "ANDROID",
                "clientVersion": "20.10.38",
                "deviceMake": "Samsung",
                "deviceModel": "SM-S918B",
                "osName": "Android",
                "osVersion": "14",
                "androidSdkVersion": 34,
                "platform": "MOBILE",
                "utcOffsetMinutes": 0,
                "hl": "zh-TW",
                "gl": "TW"
            ],
            userAgent: "com.google.android.youtube/20.10.38 (Linux; U; Android 14; SM-S918B) gzip"
        )
    ]

    private static func post(endpoint: String, body: [String: Any], userAgent: String,
                             visitorData: String? = nil, timeout: TimeInterval = 20) async throws -> [String: Any] {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/\(endpoint)?key=\(apiKey)&prettyPrint=false") else {
            throw YouTubeError.badResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("2", forHTTPHeaderField: "X-Goog-Api-Format-Version")
        if let visitorData, !visitorData.isEmpty {
            request.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id")
        }
        request.timeoutInterval = timeout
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
