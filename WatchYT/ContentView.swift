import SwiftUI

/// iPhone companion: a settings-style home, like other watch YouTube apps.
/// Browsing/searching happens on the watch; the phone handles paste-link
/// playback, default quality, favorites/history, and install help.
struct ContentView: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        PasteLinkView()
                    } label: {
                        SettingsRow(symbol: "link", color: .red, title: L("貼上影片連結播放"))
                    }
                    NavigationLink {
                        QualityView()
                    } label: {
                        SettingsRow(symbol: "rectangle.on.rectangle.angled",
                                    color: .blue, title: L("預設畫質"),
                                    value: "\(library.quality)p")
                    }
                } header: {
                    Text(L("播放"))
                }

                Section {
                    NavigationLink {
                        StoredListView(
                            title: L("收藏"),
                            videos: library.favorites,
                            emptySymbol: "heart",
                            emptyMessage: L("在播放頁按「收藏」，影片就會出現在這裡。")
                        )
                    } label: {
                        SettingsRow(symbol: "heart.fill", color: .pink, title: L("收藏"))
                    }
                    NavigationLink {
                        StoredListView(
                            title: L("觀看紀錄"),
                            videos: library.history,
                            emptySymbol: "clock.arrow.circlepath",
                            emptyMessage: L("你看過的影片會自動記錄在這裡。"),
                            onClear: { library.clearHistory() }
                        )
                    } label: {
                        SettingsRow(symbol: "clock.arrow.circlepath",
                                    color: .orange, title: L("觀看紀錄"))
                    }
                } header: {
                    Text(L("我的"))
                }

                Section {
                    HStack {
                        SettingsRow(symbol: "play.rectangle.fill", color: .red,
                                    title: "YouTube", value: L("搜尋・分類"))
                        Spacer()
                    }
                    HStack {
                        SettingsRow(symbol: "music.note", color: .black,
                                    title: L("抖音"), value: L("推薦・熱搜榜"))
                        Spacer()
                    }
                    HStack {
                        SettingsRow(symbol: "tv.fill",
                                    color: Color(red: 0.98, green: 0.45, blue: 0.62),
                                    title: "Bilibili", value: L("熱門・搜尋"))
                        Spacer()
                    }
                } header: {
                    Text(L("手錶平台"))
                }

                Section {
                    HStack {
                        SettingsRow(symbol: "person.crop.circle.fill",
                                    color: .gray, title: L("帳號"), value: L("免登入"))
                        Spacer()
                    NavigationLink {
                        LanguagePickerView()
                    } label: {
                        SettingsRow(symbol: "globe", color: .blue, title: L("語言"),
                                    value: AppLanguage.current.displayName)
                    }
                    NavigationLink {
                        HelpView()
                    } label: {
                        SettingsRow(symbol: "applewatch", color: .green, title: L("使用說明"))
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        SettingsRow(symbol: "info.circle.fill",
                                    color: .indigo, title: L("關於 WatchYT"))
                    }
                } header: {
                    Text(L("說明"))
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .environment(\.defaultMinListRowHeight, 44)
            .navigationTitle("WatchYT")
            .navigationBarTitleDisplayMode(.large)
        }
        .preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

}
}

/// Colored rounded-square icon + title (+ optional trailing value), the
/// standard iOS settings-row look.
struct SettingsRow: View {
    let symbol: String
    let color: Color
    let title: String
    var value: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(color, in: RoundedRectangle(cornerRadius: 7))
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(1)
            if let value {
                Spacer(minLength: 8)
                Text(value)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(minHeight: 36)
    }
}

struct PasteLinkView: View {
    @State private var linkText = ""
    @State private var linkError: String?
    @State private var linkVideo: VideoItem?

    var body: some View {
        List {
            Section {
                TextField(L("YouTube／抖音／Bilibili 連結"), text: $linkText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit(playLink)
                Button {
                    playLink()
                } label: {
                    Label(L("播放這個連結"), systemImage: "play.fill")
                }
                .disabled(linkText.trimmingCharacters(in: .whitespaces).isEmpty)
                if let linkError {
                    Text(linkError)
                        .font(.footnote)
                        .foregroundStyle(Theme.accent)
                }
            } footer: {
                Text(L("YouTube（一般影片、Shorts、直播）、抖音、Bilibili 連結都可以，整段分享文字貼上來也行。"))
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListRowHeight, 44)
        .navigationTitle(L("貼上連結播放"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $linkVideo) { video in
            PlayerView(video: video)
        }
    }

    private func playLink() {
        guard let item = VideoLinkParser.makeVideoItem(from: linkText) else {
            linkError = L("看不懂這個連結，請貼上完整的 YouTube、抖音或 Bilibili 影片連結。")
            return
        }
        linkError = nil
        linkVideo = item
    }
}

struct QualityView: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        List {
            Section {
                ForEach([360, 480, 720], id: \.self) { quality in
                    Button {
                        library.quality = quality
                    } label: {
                        HStack {
                            Text("\(quality)p")
                                .foregroundStyle(.primary)
                            Spacer()
                            if library.quality == quality {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Theme.accent)
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                }
            } footer: {
                Text(L("手錶螢幕本身不到 720p，480p 通常最順；720p 畫面更銳利，但比較耗電和流量。部分影片只有較低畫質的整合串流時，會自動用能播的最高畫質。"))
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListRowHeight, 44)
        .navigationTitle(L("預設畫質"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HelpView: View {
    var body: some View {
        List {
            Section(L("在 Apple Watch 上看")) {
                helpRow(symbol: "applewatch",
                        title: L("安裝手錶版"),
                        message: L("打開 iPhone 的「Watch」App，進入「我的手錶」，往下找到 WatchYT，按「安裝」即可將手錶版裝到 Apple Watch。"))
                helpRow(symbol: "wifi",
                        title: L("手錶需要網路"),
                        message: L("播放時手錶要連得到網路：帶著 iPhone 在身邊，或手錶自己連 Wi-Fi／行動網路都可以。"))
                helpRow(symbol: "speaker.wave.2.fill",
                        title: L("聲音"),
                        message: L("建議戴 AirPods 或藍牙耳機，聲音會清楚很多；轉動數位錶冠可以調音量。"))
                helpRow(symbol: "rectangle.on.rectangle.angled",
                        title: L("畫質與流量"),
                        message: L("手錶播放預設 480p 已高於手錶螢幕解析度；720p 更銳利，但較耗電與流量，可在預設畫質中調整。"))
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListRowHeight, 44)
        .navigationTitle(L("使用說明"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func helpRow(symbol: String, title: String, message: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(L(title))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(L(message))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct AboutView: View {
    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "\(L("版本")) \(version) (\(build))"
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 29, height: 29)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("WatchYT")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(versionText)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                            }
            Section {
                Text(L("WatchYT 讓你在 Apple Watch 上觀看 YouTube、抖音與 Bilibili 影片：搜尋、分類瀏覽、推薦與熱搜、收藏與觀看紀錄，全螢幕播放，支援 360p／480p／720p 畫質。iPhone 版提供貼上連結播放、預設畫質與語言設定。"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(L("部分影片受年齡、地區或版權限制，可能無法播放。"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListRowHeight, 44)
        .navigationTitle(L("關於 WatchYT"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
