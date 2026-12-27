import SwiftUI

/// iPhone companion: a settings-style home, like other watch video apps.
/// Browsing/searching happens on the watch; the phone handles default
/// quality, favorites/history, language, and help.
/// Layout: concentric grouped cards (card radius 19 = padding 12 + icon
/// radius 7), card margin 16 aligned with the large title, section headers
/// at 28 aligned with the icon edge.
struct ContentView: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    CardSection(header: L("我的")) {
                        NavigationLink {
                            StoredListView(
                                title: L("收藏"),
                                videos: library.favorites,
                                emptySymbol: "heart",
                                emptyMessage: L("在播放頁按「收藏」，影片就會出現在這裡。")
                            )
                        } label: {
                            SettingsRow(symbol: "heart.fill", color: Theme.accent,
                                        title: L("收藏"),
                                        value: library.favorites.isEmpty ? nil : "\(library.favorites.count)",
                                        chevron: true)
                        }
                        .buttonStyle(PressableStyle())
                        .cardRow()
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
                                        color: Theme.graphite, title: L("觀看紀錄"),
                                        value: library.history.isEmpty ? nil : "\(library.history.count)",
                                        chevron: true)
                        }
                        .buttonStyle(PressableStyle())
                        .cardRow(separator: false)
                    }

                    CardSection(header: L("播放")) {
                        NavigationLink {
                            QualityView()
                        } label: {
                            SettingsRow(symbol: "rectangle.on.rectangle.angled",
                                        color: Theme.graphite, title: L("預設畫質"),
                                        value: "\(library.quality)p", chevron: true)
                        }
                        .buttonStyle(PressableStyle())
                        .cardRow(separator: false)
                    }

                    CardSection(header: L("手錶平台")) {
                        SettingsRow(symbol: "play.rectangle.fill", color: .red,
                                    title: "YouTube")
                            .cardRow()
                        SettingsRow(symbol: "music.note", color: .black,
                                    title: L("抖音"))
                            .cardRow()
                        SettingsRow(symbol: "tv.fill",
                                    color: Color(red: 0.98, green: 0.45, blue: 0.62),
                                    title: "Bilibili")
                            .cardRow(separator: false)
                    }

                    CardSection(header: L("說明")) {
                        NavigationLink {
                            LanguagePickerView()
                        } label: {
                            SettingsRow(symbol: "globe", color: Theme.graphite, title: L("語言"),
                                        value: AppLanguage.current.displayName,
                                        chevron: true)
                        }
                        .buttonStyle(PressableStyle())
                        .cardRow()
                        NavigationLink {
                            HelpView()
                        } label: {
                            SettingsRow(symbol: "applewatch", color: Theme.graphite,
                                        title: L("使用說明"), chevron: true)
                        }
                        .buttonStyle(PressableStyle())
                        .cardRow()
                        NavigationLink {
                            AboutView()
                        } label: {
                            SettingsRow(symbol: "info.circle.fill",
                                        color: Theme.graphite, title: L("關於 WristPlay"),
                                        chevron: true)
                        }
                        .buttonStyle(PressableStyle())
                        .cardRow(separator: false)
                    }
                }
                .padding(.vertical, 16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("WristPlay")
            .navigationBarTitleDisplayMode(.large)
        }
        .preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Colored rounded-square icon (29pt, radius 7) + title + optional value.
struct SettingsRow: View {
    let symbol: String
    let color: Color
    let title: String
    var value: String?
    var chevron: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(color, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.tileBorder, lineWidth: 1))
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct QualityView: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                CardSection(footer: L("手錶螢幕本身不到 720p，480p 通常最順；720p 畫面更銳利，但比較耗電和流量。部分影片只有較低畫質的整合串流時，會自動用能播的最高畫質。")) {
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
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        .cardRow(separator: quality != 720, separatorLeading: 12)
                        .animation(.spring(duration: 0.3, bounce: 0), value: library.quality)
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(L("預設畫質"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HelpView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                CardSection(header: L("在 Apple Watch 上看")) {
                    helpRow(symbol: "applewatch",
                            title: L("安裝手錶版"),
                            message: L("打開 iPhone 的「Watch」App，進入「我的手錶」，往下找到 WristPlay，按「安裝」即可將手錶版裝到 Apple Watch。"),
                            separator: true)
                    helpRow(symbol: "wifi",
                            title: L("手錶需要網路"),
                            message: L("播放時手錶要連得到網路：帶著 iPhone 在身邊，或手錶自己連 Wi-Fi／行動網路都可以。"),
                            separator: true)
                    helpRow(symbol: "speaker.wave.2.fill",
                            title: L("聲音"),
                            message: L("建議戴 AirPods 或藍牙耳機，聲音會清楚很多；轉動數位錶冠可以調音量。"),
                            separator: true)
                    helpRow(symbol: "rectangle.on.rectangle.angled",
                            title: L("畫質與流量"),
                            message: L("手錶播放預設 480p 已高於手錶螢幕解析度；720p 更銳利，但較耗電與流量，可在預設畫質中調整。"),
                            separator: false)
                }
            }
            .padding(.vertical, 16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(L("使用說明"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func helpRow(symbol: String, title: String, message: String,
                         separator: Bool) -> some View {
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
            Spacer(minLength: 0)
        }
        .cardRow(separator: separator, separatorLeading: 52)
    }
}

struct AboutView: View {
    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "\(L("版本")) \(version) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                CardSection {
                    HStack(spacing: 12) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 29, height: 29)
                            .background(Theme.graphite, in: RoundedRectangle(cornerRadius: 7))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("WristPlay")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(versionText)
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        Spacer(minLength: 0)
                    }
                    .cardRow(separator: false, separatorLeading: 53)
                }
                CardSection {
                    Text(L("WristPlay 讓你在 Apple Watch 上觀看 YouTube、抖音與 Bilibili 影片：搜尋、分類瀏覽、推薦與熱搜、收藏與觀看紀錄，全螢幕播放，支援 360p／480p／720p 畫質。iPhone 版提供預設畫質與語言設定。"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardRow(separatorLeading: 12)
                    Text(L("部分影片受年齡、地區或版權限制，可能無法播放。"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardRow(separator: false, separatorLeading: 12)
                }
            }
            .padding(.vertical, 16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(L("關於 WristPlay"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
