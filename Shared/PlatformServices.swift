import Foundation

/// Bilibili + Douyin data access.
///
/// Bilibili's public web APIs work unsigned: popular, search, and a
/// progressive MP4 playurl (fnval=1, html5 platform) per quality.
/// Douyin's recommendation feed needs request signing, done server-side by
/// the user's own YOINK backend (/api/douyin/feed). Search is behind a
/// login wall and is not faked. Hot-search list is unsigned; paste-a-link
/// playback goes through the YOINK parse API.
enum PlatformServices {
    static let mobileUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
    static let desktopUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
        + "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    static func getJSON(_ urlString: String, headers: [String: String],
                        timeout: TimeInterval = 15) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw YouTubeError.badResponse }
        var request = URLRequest(url: url)
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.timeoutInterval = timeout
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

    static func durationText(seconds: Int) -> String {
        guard seconds > 0 else { return "" }
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    static func absoluteImageURL(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.hasPrefix("//") { return "https:" + raw }
        if raw.hasPrefix("http://") { return "https://" + raw.dropFirst(7) }
        return raw
    }
}

// MARK: - Bilibili

enum BilibiliService {
    static let streamHeaders = [
        "Referer": "https://www.bilibili.com/",
        "User-Agent": PlatformServices.mobileUA
    ]

    private static var apiHeaders: [String: String] { streamHeaders }

    static func popular() async throws -> [VideoItem] {
        let json = try await PlatformServices.getJSON(
            "https://api.bilibili.com/x/web-interface/popular?ps=20&pn=1",
            headers: apiHeaders)
        guard (json["code"] as? Int) == 0,
              let list = (json["data"] as? [String: Any])?["list"] as? [[String: Any]] else {
            throw YouTubeError.notPlayable(L("Bilibili 熱門載入失敗，稍後再試一次。"))
        }
        return list.compactMap { item in
            guard let bvid = item["bvid"] as? String,
                  let title = item["title"] as? String else { return nil }
            let owner = (item["owner"] as? [String: Any])?["name"] as? String ?? ""
            return VideoItem(
                id: bvid, title: title, channel: owner,
                durationText: PlatformServices.durationText(seconds: item["duration"] as? Int ?? 0),
                isLive: false, platform: .bilibili,
                sourceURL: "https://www.bilibili.com/video/\(bvid)",
                thumbnail: PlatformServices.absoluteImageURL(item["pic"] as? String))
        }
    }

    static func search(keyword: String) async throws -> [VideoItem] {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let json = try await PlatformServices.getJSON(
            "https://api.bilibili.com/x/web-interface/search/all/v2?keyword=\(encoded)&page=1",
            headers: apiHeaders)
        guard (json["code"] as? Int) == 0,
              let groups = (json["data"] as? [String: Any])?["result"] as? [[String: Any]] else {
            throw YouTubeError.notPlayable(L("Bilibili 搜尋失敗，稍後再試一次。"))
        }
        var results: [VideoItem] = []
        for group in groups where (group["result_type"] as? String) == "video" {
            for item in (group["data"] as? [[String: Any]]) ?? [] {
                guard let bvid = item["bvid"] as? String,
                      let rawTitle = item["title"] as? String else { continue }
                let title = rawTitle
                    .replacingOccurrences(of: "<em class=\"keyword\">", with: "")
                    .replacingOccurrences(of: "</em>", with: "")
                results.append(VideoItem(
                    id: bvid, title: title,
                    channel: item["author"] as? String ?? "",
                    durationText: item["duration"] as? String ?? "",
                    isLive: false, platform: .bilibili,
                    sourceURL: "https://www.bilibili.com/video/\(bvid)",
                    thumbnail: PlatformServices.absoluteImageURL(item["pic"] as? String)))
            }
        }
        return results
    }

    /// Resolve progressive MP4 URLs at 360/480/720 (qn 16/32/64).
    static func fetchPlayback(video: VideoItem) async throws -> PlaybackInfo {
        var bvid = video.id
        if VideoLinkParser.extractBVID(from: bvid) == nil {
            // Short link (b23.tv): follow redirects to find the BV id.
            if let source = video.sourceURL, let resolved = await resolveBVID(source) {
                bvid = resolved
            } else {
                throw YouTubeError.playbackFailed(
                    message: "看不出這支 Bilibili 影片的編號，換一個連結試試。",
                    diagnostics: "Bilibili 連結解析失敗")
            }
        }

        let pageJSON = try await PlatformServices.getJSON(
            "https://api.bilibili.com/x/player/pagelist?bvid=\(bvid)",
            headers: apiHeaders)
        guard (pageJSON["code"] as? Int) == 0,
              let page = (pageJSON["data"] as? [[String: Any]])?.first,
              let cid = page["cid"] as? Int else {
            throw YouTubeError.playbackFailed(
                message: L("這支 Bilibili 影片目前無法播放，可能是地區限制或已下架。"),
                diagnostics: "Bilibili pagelist 失敗")
        }

        var info = PlaybackInfo()
        info.title = video.title
        info.author = video.channel
        if let seconds = page["duration"] as? Int, seconds > 0 {
            info.durationSeconds = Double(seconds)
        }
        info.headers = streamHeaders

        for (quality, qn) in [(720, 64), (480, 32), (360, 16)] {
            let urlString = "https://api.bilibili.com/x/player/playurl?bvid=\(bvid)&cid=\(cid)"
                + "&qn=\(qn)&fnval=1&platform=html5&high_quality=1"
            guard let json = try? await PlatformServices.getJSON(urlString, headers: apiHeaders),
                  (json["code"] as? Int) == 0,
                  let durl = (json["data"] as? [String: Any])?["durl"] as? [[String: Any]],
                  let first = durl.first,
                  let raw = first["url"] as? String,
                  let url = URL(string: raw) else {
                info.diagnostics.append("Bilibili \(quality)p 無串流")
                continue
            }
            // The API may return a lower quality than asked; record what it
            // actually gave us when it says so.
            let actualQn = (json["data"] as? [String: Any])?["quality"] as? Int
            let actualHeight = actualQn.flatMap { [16: 360, 32: 480, 64: 720][$0] } ?? quality
            if info.muxedURLsByHeight[actualHeight] == nil {
                info.muxedURLsByHeight[actualHeight] = url
            }
            if info.durationSeconds == nil, let lengthMs = first["length"] as? Int, lengthMs > 0 {
                info.durationSeconds = Double(lengthMs) / 1000
            }
        }
        if info.muxedURLsByHeight.isEmpty {
            throw YouTubeError.playbackFailed(
                message: L("這支 Bilibili 影片目前拿不到可播放的串流，可能是地區限制。"),
                diagnostics: info.diagnostics.joined(separator: "・"))
        }
        info.diagnostics.append("Bilibili 整合串流")
        return info
    }

    private static func resolveBVID(_ link: String) async -> String? {
        guard let url = URL(string: link) else { return nil }
        var request = URLRequest(url: url)
        request.setValue(mobileUAHeader, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let final = response.url?.absoluteString else { return nil }
        return VideoLinkParser.extractBVID(from: final)
    }

    private static var mobileUAHeader: String { PlatformServices.mobileUA }
}

// MARK: - Douyin

struct DouyinHotWord: Identifiable, Hashable {
    var id: String { word }
    let rank: Int
    let word: String
    let hotValue: Int
    let cover: String?

    var hotText: String {
        if hotValue >= 10_000 {
            return String(format: "%.1f萬熱度", Double(hotValue) / 10_000)
        }
        return "\(hotValue) 熱度"
    }
}

enum DouyinService {
    static let streamHeaders = [
        "Referer": "https://www.douyin.com/",
        "User-Agent": PlatformServices.mobileUA
    ]

    /// Recommendation feed from the user's own YOINK backend, which does
    /// the Douyin request signing server-side. Returns no-watermark
    /// progressive MP4 play URLs. Latency is a few seconds.
    static func feed(count: Int = 10) async throws -> [VideoItem] {
        let json = try await PlatformServices.getJSON(
            "https://yoinktw.pages.dev/api/douyin/feed?count=\(count)",
            headers: ["User-Agent": PlatformServices.mobileUA],
            timeout: 30)
        guard (json["ok"] as? Bool) == true,
              let videos = json["videos"] as? [[String: Any]] else {
            throw YouTubeError.notPlayable(L("抖音推薦載入失敗，稍後再試一次。"))
        }
        let items: [VideoItem] = videos.compactMap { item in
            guard let id = item["id"] as? String,
                  let playURL = item["play_url"] as? String,
                  URL(string: playURL) != nil else { return nil }
            let rawTitle = (item["title"] as? String) ?? ""
            let title = rawTitle
                .components(separatedBy: .newlines).first?
                .trimmingCharacters(in: .whitespaces) ?? ""
            return VideoItem(
                id: id,
                title: title.isEmpty ? "抖音影片" : title,
                channel: item["author"] as? String ?? "",
                durationText: PlatformServices.durationText(
                    seconds: item["duration"] as? Int ?? 0),
                isLive: false, platform: .douyin,
                sourceURL: "https://www.douyin.com/video/\(id)",
                thumbnail: PlatformServices.absoluteImageURL(item["cover"] as? String),
                streamURL: playURL)
        }
        if items.isEmpty {
            throw YouTubeError.notPlayable(L("抖音推薦目前沒有影片，稍後再試一次。"))
        }
        return items
    }

    /// Keyword search via the YOINK backend (/api/douyin/search), which
    /// tries Douyin's signed search APIs server-side. Falls back to the
    /// recommendation pool only when the backend finds nothing.
    static func search(keyword: String) async throws -> [VideoItem] {
        if let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let json = try? await PlatformServices.getJSON(
               "https://yoinktw.pages.dev/api/douyin/search?keyword=\(encoded)&count=10",
               headers: ["User-Agent": PlatformServices.mobileUA], timeout: 60),
           (json["ok"] as? Bool) == true,
           let videos = json["videos"] as? [[String: Any]] {
            let items = parseFeedVideos(videos)
            if !items.isEmpty { return items }
        }
        async let a = feed(count: 20)
        async let b = feed(count: 20)
        var seen = Set<String>()
        var matches: [VideoItem] = []
        for batch in [try await a, try await b] {
            for video in batch where seen.insert(video.id).inserted {
                if video.title.localizedCaseInsensitiveContains(keyword)
                    || video.channel.localizedCaseInsensitiveContains(keyword) {
                    matches.append(video)
                }
            }
        }
        if matches.isEmpty {
            throw YouTubeError.notPlayable(L("找不到相關影片，換個關鍵字試試。"))
        }
        return matches
    }

    private static func parseFeedVideos(_ videos: [[String: Any]]) -> [VideoItem] {
        videos.compactMap { item in
            guard let id = item["id"] as? String,
                  let playURL = item["play_url"] as? String,
                  URL(string: playURL) != nil else { return nil }
            let rawTitle = (item["title"] as? String) ?? ""
            let title = rawTitle.components(separatedBy: .newlines).first?
                .trimmingCharacters(in: .whitespaces) ?? ""
            return VideoItem(
                id: id, title: title.isEmpty ? "抖音影片" : title,
                channel: item["author"] as? String ?? "",
                durationText: PlatformServices.durationText(seconds: item["duration"] as? Int ?? 0),
                isLive: false, platform: .douyin,
                sourceURL: "https://www.douyin.com/video/\(id)",
                thumbnail: PlatformServices.absoluteImageURL(item["cover"] as? String),
                streamURL: playURL)
        }
    }

    /// Unsigned hot-search list.
    static func hotList() async throws -> [DouyinHotWord] {
        let urlString = "https://www.douyin.com/aweme/v1/web/hot/search/list/"
            + "?device_platform=webapp&aid=6383&channel=channel_pc_web&detail_list=1"
        let json = try await PlatformServices.getJSON(urlString, headers: [
            "Referer": "https://www.douyin.com/",
            "User-Agent": PlatformServices.desktopUA
        ])
        guard let words = (json["data"] as? [String: Any])?["word_list"] as? [[String: Any]] else {
            throw YouTubeError.notPlayable(L("抖音熱搜榜載入失敗，稍後再試一次。"))
        }
        return words.enumerated().compactMap { index, item in
            guard let word = item["word"] as? String else { return nil }
            let cover = ((item["word_cover"] as? [String: Any])?["url_list"] as? [String])?.first
            return DouyinHotWord(
                rank: index + 1, word: word,
                hotValue: item["hot_value"] as? Int ?? 0,
                cover: PlatformServices.absoluteImageURL(cover))
        }
    }

    /// Paste-a-link playback through the user's own YOINK parse API, which
    /// returns no-watermark MP4 items: {ok, platform, title, author,
    /// items: [{type, url, thumb, duration}]}.
    static func fetchPlayback(video: VideoItem) async throws -> PlaybackInfo {
        // Feed items carry a direct play URL captured at fetch time.
        if let stream = video.streamURL, let url = URL(string: stream) {
            var info = PlaybackInfo()
            info.title = video.title
            info.author = video.channel
            info.headers = streamHeaders
            info.muxedURLsByHeight[0] = url
            info.diagnostics.append("抖音 推薦串流")
            return info
        }
        guard let source = video.sourceURL,
              let encoded = source.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            throw YouTubeError.playbackFailed(
                message: L("沒有抖音連結可以解析，重新貼一次分享連結。"),
                diagnostics: "抖音 無連結")
        }
        let json = try await PlatformServices.getJSON(
            "https://yoinktw.pages.dev/api/parse?url=\(encoded)",
            headers: ["User-Agent": PlatformServices.mobileUA])
        guard (json["ok"] as? Bool) == true,
              let items = json["items"] as? [[String: Any]] else {
            let reason = json["error"] as? String ?? "解析失敗"
            throw YouTubeError.playbackFailed(
                message: "這支抖音解析失敗：\(reason)",
                diagnostics: "抖音 YOINK 解析失敗")
        }
        guard let item = items.first(where: { ($0["type"] as? String) == "video" }),
              let raw = item["url"] as? String,
              let url = URL(string: raw) else {
            throw YouTubeError.playbackFailed(
                message: L("這個抖音連結裡沒有影片（可能是圖文作品）。"),
                diagnostics: "抖音 無影片項目")
        }
        var info = PlaybackInfo()
        info.title = (json["title"] as? String) ?? video.title
        info.author = (json["author"] as? String) ?? video.channel
        if let duration = item["duration"] as? Double, duration > 0 {
            info.durationSeconds = duration
        } else if let duration = item["duration"] as? Int, duration > 0 {
            info.durationSeconds = Double(duration)
        }
        info.headers = streamHeaders
        // Height unknown; 0 sorts below every quality choice, so the muxed
        // picker always selects it.
        info.muxedURLsByHeight[0] = url
        info.diagnostics.append("抖音 連結解析")
        return info
    }
}
