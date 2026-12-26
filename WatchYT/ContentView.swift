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
                        SettingsRow(symbol: "link", color: .red, title: "貼上影片連結播放")
                    }
                    NavigationLink {
                        QualityView()
                    } label: {
                        SettingsRow(symbol: "rectangle.on.rectangle.angled",
                                    color: .blue, title: "預設畫質",
                                    value: "\(library.quality)p")
                    }
                } header: {
                    sectionHeader("播放")
                }

                Section {
                    NavigationLink {
                        StoredListView(
                            title: "收藏",
                            videos: library.favorites,
                            emptySymbol: "heart",
                            emptyMessage: "在播放頁按「收藏」，影片就會出現在這裡。"
                        )
                    } label: {
                        SettingsRow(symbol: "heart.fill", color: .pink, title: "收藏")
                    }
                    NavigationLink {
                        StoredListView(
                            title: "觀看紀錄",
                            videos: library.history,
                            emptySymbol: "clock.arrow.circlepath",
                            emptyMessage: "你看過的影片會自動記錄在這裡。",
                            onClear: { library.clearHistory() }
                        )
                    } label: {
                        SettingsRow(symbol: "clock.arrow.circlepath",
                                    color: .orange, title: "觀看紀錄")
                    }
                } header: {
                    sectionHeader("我的")
                }

                Section {
                    HStack {
                        SettingsRow(symbol: "play.rectangle.fill", color: .red,
                                    title: "YouTube", value: "搜尋・分類")
                        Spacer()
                    }
                    HStack {
                        SettingsRow(symbol: "music.note", color: .black,
                                    title: "抖音", value: "熱搜榜・連結播放")
                        Spacer()
                    }
                    HStack {
                        SettingsRow(symbol: "tv.fill",
                                    color: Color(red: 0.98, green: 0.45, blue: 0.62),
                                    title: "Bilibili", value: "熱門・搜尋")
                        Spacer()
                    }
                } header: {
                    sectionHeader("手錶平台")
                }

                Section {
                    HStack {
                        SettingsRow(symbol: "person.crop.circle.fill",
                                    color: .gray, title: "帳號", value: "免登入")
                        Spacer()
                    }
                    NavigationLink {
                        HelpView()
                    } label: {
                        SettingsRow(symbol: "applewatch", color: .green, title: "手錶安裝說明")
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        SettingsRow(symbol: "info.circle.fill",
                                    color: .indigo, title: "關於 WatchYT")
                    }
                } header: {
                    sectionHeader("說明")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("WatchYT")
            .navigationBarTitleDisplayMode(.large)
        }
        .preferredColorScheme(.dark)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.secondaryText)
            .textCase(nil)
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
                .frame(width: 30, height: 30)
                .background(color, in: RoundedRectangle(cornerRadius: 7))
            Text(title)
                .foregroundStyle(.white)
            if let value {
                Spacer()
                Text(value)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.vertical, 2)
    }
}

struct PasteLinkView: View {
    @State private var linkText = ""
    @State private var linkError: String?
    @State private var linkVideo: VideoItem?

    var body: some View {
        List {
            Section {
                TextField("YouTube／抖音／Bilibili 連結", text: $linkText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit(playLink)
                Button {
                    playLink()
                } label: {
                    Label("播放這個連結", systemImage: "play.fill")
                }
                .disabled(linkText.trimmingCharacters(in: .whitespaces).isEmpty)
                if let linkError {
                    Text(linkError)
                        .font(.footnote)
                        .foregroundStyle(Theme.accent)
                }
            } footer: {
                Text("YouTube（一般影片、Shorts、直播）、抖音、Bilibili 連結都可以，整段分享文字貼上來也行。")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("貼上連結播放")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $linkVideo) { video in
            PlayerView(video: video)
        }
    }

    private func playLink() {
        guard let item = VideoLinkParser.makeVideoItem(from: linkText) else {
            linkError = "看不懂這個連結，請貼上完整的 YouTube、抖音或 Bilibili 影片連結。"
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
                                .foregroundStyle(.white)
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
                Text("手錶螢幕本身不到 720p，480p 通常最順；720p 畫面更銳利，但比較耗電和流量。部分影片只有較低畫質的整合串流時，會自動用能播的最高畫質。")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("預設畫質")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HelpView: View {
    var body: some View {
        List {
            Section("在 Apple Watch 上看") {
                helpRow(symbol: "applewatch",
                        title: "手錶 App 跟著一起裝",
                        message: "WatchYT 的手錶版就包在這個 App 裡。用 SideStore 裝好 iPhone 版之後，打開 iPhone 的「Watch」App →「我的手錶」，往下找到 WatchYT，按「安裝」就會裝到手錶上。")
                helpRow(symbol: "exclamationmark.triangle.fill",
                        title: "手錶版裝不上去時",
                        message: "原版 SideStore 不一定會幫手錶版簽名，可能出現進度跑完又變回「安裝」的情況。那不是 WatchYT 壞掉，是安裝工具的限制，需要換能簽手錶版的安裝方式。")
                helpRow(symbol: "wifi",
                        title: "手錶需要網路",
                        message: "播放時手錶要連得到網路：帶著 iPhone 在身邊，或手錶自己連 Wi-Fi／行動網路都可以。")
                helpRow(symbol: "speaker.wave.2.fill",
                        title: "聲音",
                        message: "建議戴 AirPods 或藍牙耳機，聲音會清楚很多；轉動數位錶冠可以調音量。")
            }
            Section("簽名期限") {
                helpRow(symbol: "calendar.badge.clock",
                        title: "每 7 天重新簽一次",
                        message: "免費 Apple ID 簽的 App 7 天後會過期打不開。在期限前打開 SideStore 按「Refresh All」重新整理，續命 iPhone 版。")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("手錶安裝說明")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func helpRow(symbol: String, title: String, message: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.vertical, 4)
    }
}

struct AboutView: View {
    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "版本 \(version) (\(build))"
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("WatchYT")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text(versionText)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                Text("自己做的免費 YouTube 播放器，免登入、無訂閱、無廣告。不是 YouTube 官方 App；年齡限制、地區限制或需要登入的影片沒辦法播放。")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("關於 WatchYT")
        .navigationBarTitleDisplayMode(.inline)
    }
}
