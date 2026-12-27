import Foundation
import SwiftUI

/// In-app language switcher: 繁體中文 / 简体中文 / English.
/// The zh-Hant source string is the key; missing entries fall back to it.
/// Stored per device (no app group), so iPhone and Watch each keep their
/// own choice. Root views observe `appLanguage` and rebuild on change.
enum AppLanguage: String, CaseIterable, Identifiable {
    case zhHant = "zh-Hant"
    case zhHans = "zh-Hans"
    case en = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zhHant: return "繁體中文"
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    static var current: AppLanguage {
        if let saved = UserDefaults.standard.string(forKey: "appLanguage"),
           let language = AppLanguage(rawValue: saved) {
            return language
        }
        let preferred = Locale.preferredLanguages.first ?? "zh-Hant"
        if preferred.hasPrefix("zh-Hans") || preferred.hasPrefix("zh-CN") { return .zhHans }
        if preferred.hasPrefix("zh") { return .zhHant }
        return .en
    }
}

/// Localize a zh-Hant source string into the selected app language.
func L(_ key: String) -> String {
    switch AppLanguage.current {
    case .zhHant:
        return key
    case .zhHans:
        return L10n.zhHans[key] ?? key
    case .en:
        return L10n.en[key] ?? key
    }
}

enum L10n {
    static let zhHans: [String: String] = [
        "播放": "播放", "暫停": "暂停", "搜尋紀錄": "搜索记录", "清除搜尋紀錄": "清除搜索记录", "我的": "我的", "說明": "说明", "收藏": "收藏",
        "已收藏": "已收藏", "取消收藏": "取消收藏", "觀看紀錄": "观看记录",
        "預設畫質": "默认画质", "畫質": "画质", "手錶平台": "手表平台",
        "搜尋・分類": "搜索・分类", "推薦・熱搜榜": "推荐・热搜榜",
        "熱門・搜尋": "热门・搜索", "帳號": "账号", "免登入": "免登录",
        "使用說明": "使用说明", "關於 WristPlay": "关于 WristPlay", "語言": "语言",
        "抖音": "抖音", "熱門音樂": "热门音乐", "新聞": "新闻", "遊戲": "游戏",
        "搞笑": "搞笑", "科技": "科技", "直播": "直播", "直播中": "直播中",
        "分類": "分类", "搜尋影片": "搜索视频", "搜尋 Bilibili": "搜索 Bilibili",
        "搜尋": "搜索", "熱門": "热门", "推薦": "推荐", "熱搜": "热搜", "熱搜榜": "热搜榜",
        "換一批": "换一批", "載入中…": "加载中…", "載入推薦中…": "加载推荐中…",
        "載入影片中…": "加载视频中…", "再試一次": "再试一次",
        "還沒有內容": "还没有内容", "清除全部": "清除全部",
        "找不到影片": "找不到视频", "推薦裡找不到相關影片，換個關鍵字試試。": "推荐里找不到相关视频，换个关键词试试。", "搜尋抖音": "搜索抖音", "上下滑看推薦": "上下滑看推荐", "換個關鍵字再搜尋看看。": "换个关键词再搜索看看。",
        "在播放頁按「收藏」，影片就會出現在這裡。": "在播放页按「收藏」，视频就会出现在这里。",
        "你看過的影片會自動記錄在這裡。": "你看过的视频会自动记录在这里。",
        "YouTube／抖音／Bilibili 連結": "YouTube／抖音／Bilibili 链接",
        "YouTube（一般影片、Shorts、直播）、抖音、Bilibili 連結都可以，整段分享文字貼上來也行。": "YouTube（一般视频、Shorts、直播）、抖音、Bilibili 链接都可以，整段分享文字贴上来也行。",
        "看不懂這個連結，請貼上完整的 YouTube、抖音或 Bilibili 影片連結。": "看不懂这个链接，请贴上完整的 YouTube、抖音或 Bilibili 视频链接。",
        "手錶螢幕本身不到 720p，480p 通常最順；720p 畫面更銳利，但比較耗電和流量。部分影片只有較低畫質的整合串流時，會自動用能播的最高畫質。": "手表屏幕本身不到 720p，480p 通常最顺；720p 画面更锐利，但比较耗电和流量。部分视频只有较低画质的整合串流时，会自动用能播的最高画质。",
        "伺服器準備串流中，第一次載入較久": "服务器准备串流中，第一次加载较久",
        "還在載入，網路慢時會更久，可返回換一部": "还在加载，网络慢时会更久，可返回换一部",
        "影片串流載入失敗，可能是網路不穩或這部影片被限制。按「再試一次」，或換一部影片。": "视频串流加载失败，可能是网络不稳或这部视频被限制。按「再试一次」，或换一部视频。",
        "影片串流載入失敗，抖音連結可能已過期。回推薦列表重新選一部，或按「再試一次」。": "视频串流加载失败，抖音链接可能已过期。回推荐列表重新选一部，或按「再试一次」。",
        "影片串流載入失敗。": "视频串流加载失败。",
        "診斷": "诊断", "未命名影片": "未命名视频",
        "熱搜還不能直接點開看影片；回「推薦」分頁有可以直接播放的影片。": "热搜还不能直接点开看视频；回「推荐」分页有可以直接播放的视频。",
        "在 Apple Watch 上看": "在 Apple Watch 上看",
        "安裝手錶版": "安装手表版",
        "打開 iPhone 的「Watch」App，進入「我的手錶」，往下找到 WristPlay，按「安裝」即可將手錶版裝到 Apple Watch。": "打开 iPhone 的「Watch」App，进入「我的手表」，往下找到 WristPlay，按「安装」即可将手表版装到 Apple Watch。",
        "手錶需要網路": "手表需要网络",
        "播放時手錶要連得到網路：帶著 iPhone 在身邊，或手錶自己連 Wi-Fi／行動網路都可以。": "播放时手表要连得到网络：带着 iPhone 在身边，或手表自己连 Wi-Fi／行动网络都可以。",
        "聲音": "声音",
        "建議戴 AirPods 或藍牙耳機，聲音會清楚很多；轉動數位錶冠可以調音量。": "建议戴 AirPods 或蓝牙耳机，声音会清楚很多；转动数位表冠可以调音量。",
        "畫質與流量": "画质与流量",
        "手錶播放預設 480p 已高於手錶螢幕解析度；720p 更銳利，但較耗電與流量，可在預設畫質中調整。": "手表播放默认 480p 已高于手表屏幕分辨率；720p 更锐利，但较耗电与流量，可在默认画质中调整。",
        "WristPlay 讓你在 Apple Watch 上觀看 YouTube、抖音與 Bilibili 影片：搜尋、分類瀏覽、推薦與熱搜、收藏與觀看紀錄，全螢幕播放，支援 360p／480p／720p 畫質。iPhone 版提供預設畫質與語言設定。": "WristPlay 让你在 Apple Watch 上观看 YouTube、抖音与 Bilibili 视频：搜索、分类浏览、推荐与热搜、收藏与观看记录，全屏幕播放，支持 360p／480p／720p 画质。iPhone 版提供默认画质与语言设置。",
        "部分影片受年齡、地區或版權限制，可能無法播放。": "部分视频受年龄、地区或版权限制，可能无法播放。",
        "版本": "版本",
        "這部影片目前拿不到可播放的串流，可能是年齡限制、地區限制或需要登入。換一部試試。": "这部视频目前拿不到可播放的串流，可能是年龄限制、地区限制或需要登录。换一部试试。",
        "這部影片目前無法播放，可能是年齡限制、地區限制或需要登入。換一部試試。": "这部视频目前无法播放，可能是年龄限制、地区限制或需要登录。换一部试试。",
        "YouTube 回傳的資料看不懂，請稍後再試一次。": "YouTube 回传的数据看不懂，请稍后再试一次。",
        "需要登入": "需要登录", "無法播放": "无法播放", "直播已結束": "直播已结束",
        "Bilibili 熱門載入失敗，稍後再試一次。": "Bilibili 热门加载失败，稍后再试一次。",
        "Bilibili 搜尋失敗，稍後再試一次。": "Bilibili 搜索失败，稍后再试一次。",
        "這支 Bilibili 影片目前無法播放，可能是地區限制或已下架。": "这支 Bilibili 视频目前无法播放，可能是地区限制或已下架。",
        "這支 Bilibili 影片目前拿不到可播放的串流，可能是地區限制。": "这支 Bilibili 视频目前拿不到可播放的串流，可能是地区限制。",
        "抖音推薦載入失敗，稍後再試一次。": "抖音推荐加载失败，稍后再试一次。",
        "抖音推薦目前沒有影片，稍後再試一次。": "抖音推荐目前没有视频，稍后再试一次。",
        "抖音熱搜榜載入失敗，稍後再試一次。": "抖音热搜榜加载失败，稍后再试一次。",
        "沒有抖音連結可以解析，重新貼一次分享連結。": "没有抖音链接可以解析，重新贴一次分享链接。",
        "這個抖音連結裡沒有影片（可能是圖文作品）。": "这个抖音链接里没有视频（可能是图文作品）。"
    ]

    static let en: [String: String] = [
        "播放": "Play", "暫停": "Pause", "搜尋紀錄": "Recent Searches", "清除搜尋紀錄": "Clear Search History", "我的": "My Library", "說明": "About", "收藏": "Favorites",
        "已收藏": "Saved", "取消收藏": "Remove Favorite", "觀看紀錄": "History",
        "預設畫質": "Default Quality", "畫質": "Quality", "手錶平台": "On Apple Watch",
        "搜尋・分類": "Search · Categories", "推薦・熱搜榜": "For You · Trending",
        "熱門・搜尋": "Popular · Search", "帳號": "Account", "免登入": "No sign-in",
        "使用說明": "How to Use", "關於 WristPlay": "About WristPlay", "語言": "Language",
        "抖音": "Douyin", "熱門音樂": "Music", "新聞": "News", "遊戲": "Gaming",
        "搞笑": "Comedy", "科技": "Tech", "直播": "Live", "直播中": "LIVE",
        "分類": "Categories", "搜尋影片": "Search videos", "搜尋 Bilibili": "Search Bilibili",
        "搜尋": "Search", "熱門": "Popular", "推薦": "For You", "熱搜": "Trending", "熱搜榜": "Trending",
        "換一批": "Refresh", "載入中…": "Loading…", "載入推薦中…": "Loading…",
        "載入影片中…": "Loading video…", "再試一次": "Try Again",
        "還沒有內容": "Nothing Here Yet", "清除全部": "Clear All",
        "找不到影片": "No Videos Found", "推薦裡找不到相關影片，換個關鍵字試試。": "No matches in recommendations. Try another keyword.", "搜尋抖音": "Search Douyin", "上下滑看推薦": "Swipe Recommendations", "換個關鍵字再搜尋看看。": "Try a different search.",
        "在播放頁按「收藏」，影片就會出現在這裡。": "Tap Favorite while watching and videos will appear here.",
        "你看過的影片會自動記錄在這裡。": "Videos you watch are saved here automatically.",
        "YouTube／抖音／Bilibili 連結": "YouTube / Douyin / Bilibili link",
        "YouTube（一般影片、Shorts、直播）、抖音、Bilibili 連結都可以，整段分享文字貼上來也行。": "Paste a YouTube (video, Shorts, or live), Douyin, or Bilibili link. Full share text works too.",
        "看不懂這個連結，請貼上完整的 YouTube、抖音或 Bilibili 影片連結。": "That link isn't recognized. Paste a complete YouTube, Douyin, or Bilibili video link.",
        "手錶螢幕本身不到 720p，480p 通常最順；720p 畫面更銳利，但比較耗電和流量。部分影片只有較低畫質的整合串流時，會自動用能播的最高畫質。": "The watch display is below 720p, so 480p is usually smoothest. 720p is sharper but uses more battery and data. If a video only offers a lower quality, the best playable quality is used automatically.",
        "伺服器準備串流中，第一次載入較久": "Preparing stream — first load takes longer",
        "還在載入，網路慢時會更久，可返回換一部": "Still loading. Slow networks take longer; go back to pick another video.",
        "影片串流載入失敗，可能是網路不穩或這部影片被限制。按「再試一次」，或換一部影片。": "Couldn't load this video. The network may be unstable, or the video may be restricted. Try again or pick another video.",
        "影片串流載入失敗，抖音連結可能已過期。回推薦列表重新選一部，或按「再試一次」。": "Couldn't load this video — the Douyin link may have expired. Pick it again from For You, or try again.",
        "影片串流載入失敗。": "Couldn't load this video.",
        "診斷": "Diagnostics", "未命名影片": "Untitled video",
        "熱搜還不能直接點開看影片；回「推薦」分頁有可以直接播放的影片。": "Trending topics can't be opened directly yet. The For You tab has videos you can play.",
        "在 Apple Watch 上看": "Watching on Apple Watch",
        "安裝手錶版": "Install the Watch App",
        "打開 iPhone 的「Watch」App，進入「我的手錶」，往下找到 WristPlay，按「安裝」即可將手錶版裝到 Apple Watch。": "Open the Watch app on iPhone, go to My Watch, scroll to WristPlay, and tap Install to add it to your Apple Watch.",
        "手錶需要網路": "Your Watch Needs a Connection",
        "播放時手錶要連得到網路：帶著 iPhone 在身邊，或手錶自己連 Wi-Fi／行動網路都可以。": "Playback needs a network connection: keep your iPhone nearby, or connect the watch to Wi-Fi or cellular.",
        "聲音": "Audio",
        "建議戴 AirPods 或藍牙耳機，聲音會清楚很多；轉動數位錶冠可以調音量。": "AirPods or Bluetooth headphones give much clearer audio. Turn the Digital Crown to adjust volume.",
        "畫質與流量": "Quality and Data",
        "手錶播放預設 480p 已高於手錶螢幕解析度；720p 更銳利，但較耗電與流量，可在預設畫質中調整。": "480p already exceeds the watch display resolution. 720p is sharper but uses more battery and data; change it under Default Quality.",
        "WristPlay 讓你在 Apple Watch 上觀看 YouTube、抖音與 Bilibili 影片：搜尋、分類瀏覽、推薦與熱搜、收藏與觀看紀錄，全螢幕播放，支援 360p／480p／720p 畫質。iPhone 版提供預設畫質與語言設定。": "WristPlay brings YouTube, Douyin, and Bilibili to Apple Watch: search, categories, recommendations and trending, favorites and history, fullscreen playback in 360p, 480p, or 720p. On iPhone, set your default quality and language.",
        "部分影片受年齡、地區或版權限制，可能無法播放。": "Some videos may be unavailable due to age, region, or rights restrictions.",
        "版本": "Version",
        "這部影片目前拿不到可播放的串流，可能是年齡限制、地區限制或需要登入。換一部試試。": "No playable stream is available for this video — it may be age-restricted, region-restricted, or require sign-in. Try another video.",
        "這部影片目前無法播放，可能是年齡限制、地區限制或需要登入。換一部試試。": "This video can't be played — it may be age-restricted, region-restricted, or require sign-in. Try another video.",
        "YouTube 回傳的資料看不懂，請稍後再試一次。": "Unexpected response from YouTube. Please try again later.",
        "需要登入": "Sign-in required", "無法播放": "Unavailable", "直播已結束": "Stream ended",
        "Bilibili 熱門載入失敗，稍後再試一次。": "Couldn't load Bilibili popular videos. Try again later.",
        "Bilibili 搜尋失敗，稍後再試一次。": "Bilibili search failed. Try again later.",
        "這支 Bilibili 影片目前無法播放，可能是地區限制或已下架。": "This Bilibili video can't be played — it may be region-restricted or removed.",
        "這支 Bilibili 影片目前拿不到可播放的串流，可能是地區限制。": "No playable stream for this Bilibili video — it may be region-restricted.",
        "抖音推薦載入失敗，稍後再試一次。": "Couldn't load Douyin recommendations. Try again later.",
        "抖音推薦目前沒有影片，稍後再試一次。": "No Douyin recommendations right now. Try again later.",
        "抖音熱搜榜載入失敗，稍後再試一次。": "Couldn't load Douyin trending. Try again later.",
        "沒有抖音連結可以解析，重新貼一次分享連結。": "No Douyin link found. Paste the share link again.",
        "這個抖音連結裡沒有影片（可能是圖文作品）。": "This Douyin link has no video (it may be a photo post)."
    ]
}

/// Language picker used on iPhone and Watch (per-device setting).
struct LanguagePickerView: View {
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.current.rawValue

    var body: some View {
        Group {
#if os(iOS)
        ScrollView {
            VStack(spacing: 24) {
                CardSection {
                    ForEach(Array(AppLanguage.allCases.enumerated()), id: \.element.id) { index, language in
                        Button {
                            appLanguage = language.rawValue
                        } label: {
                            HStack {
                                Text(language.displayName)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if appLanguage == language.rawValue {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.chrome)
                                        .fontWeight(.semibold)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        .cardRow(separator: index != AppLanguage.allCases.count - 1,
                                 separatorLeading: 12)
                        .animation(.spring(duration: 0.3, bounce: 0), value: appLanguage)
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .background(Color(.systemGroupedBackground))
#else
        List {
            ForEach(AppLanguage.allCases) { language in
                Button {
                    appLanguage = language.rawValue
                } label: {
                    HStack {
                        Text(language.displayName)
                            .foregroundStyle(.primary)
                        Spacer()
                        if appLanguage == language.rawValue {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Theme.chrome)
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            }
        }
#endif
        }
        .navigationTitle(L("語言"))
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }
}

/// Interpolated UI strings, formatted per language.
enum L10nFormat {
    static func waited(seconds: Int) -> String {
        switch AppLanguage.current {
        case .zhHant: return "已等待 \(seconds) 秒"
        case .zhHans: return "已等待 \(seconds) 秒"
        case .en: return "Waiting \(seconds)s"
        }
    }

    static func loading(percent: Int) -> String {
        switch AppLanguage.current {
        case .zhHant: return "載入中 \(percent)%"
        case .zhHans: return "加载中 \(percent)%"
        case .en: return "Loading \(percent)%"
        }
    }

    static func qualityAccessibility(quality: Int) -> String {
        switch AppLanguage.current {
        case .zhHant: return "畫質 \(quality)p，點按切換"
        case .zhHans: return "画质 \(quality)p，点按切换"
        case .en: return "Quality \(quality)p, tap to change"
        }
    }

    static func hotRank(rank: Int, hotText: String) -> String {
        switch AppLanguage.current {
        case .zhHant: return "熱搜第 \(rank) 名・\(hotText)"
        case .zhHans: return "热搜第 \(rank) 名・\(hotText)"
        case .en: return "Trending #\(rank) · \(hotText)"
        }
    }
}
