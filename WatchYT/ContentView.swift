import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("首頁", systemImage: "house.fill") }
            SearchView()
                .tabItem { Label("搜尋", systemImage: "magnifyingglass") }
            FavoritesTab()
                .tabItem { Label("收藏", systemImage: "heart.fill") }
            HistoryTab()
                .tabItem { Label("紀錄", systemImage: "clock.arrow.circlepath") }
            HelpView()
                .tabItem { Label("說明", systemImage: "applewatch") }
        }
    }
}

struct HomeView: View {
    @State private var selectedCategory = Categories.all[0]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Categories.all) { category in
                            Button {
                                selectedCategory = category
                            } label: {
                                Label(category.name, systemImage: category.symbol)
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(selectedCategory == category ? Theme.accent : Theme.card)
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .background(Theme.background)

                ResultsView(title: selectedCategory.name, query: selectedCategory.query)
                    .id(selectedCategory.id)
            }
            .background(Theme.background)
            .navigationTitle("WatchYT")
        }
    }
}

struct SearchView: View {
    @State private var query = ""
    @State private var submittedQuery: String?
    @State private var linkText = ""
    @State private var linkError: String?
    @State private var linkVideo: VideoItem?

    var body: some View {
        NavigationStack {
            List {
                Section("搜尋影片") {
                    HStack(spacing: 8) {
                        TextField("輸入關鍵字", text: $query)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit(submitSearch)
                        Button("搜尋", action: submitSearch)
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)
                            .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .listRowBackground(Theme.card)
                }

                Section("貼上 YouTube 連結播放") {
                    TextField("youtube.com/watch?v=… 或 youtu.be/…", text: $linkText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .listRowBackground(Theme.card)
                    Button {
                        playLink()
                    } label: {
                        Label("播放這個連結", systemImage: "play.fill")
                    }
                    .listRowBackground(Theme.card)
                    .disabled(linkText.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let linkError {
                        Text(linkError)
                            .font(.footnote)
                            .foregroundStyle(Theme.accent)
                            .listRowBackground(Theme.card)
                    }
                }

            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("搜尋")
            .navigationDestination(item: $submittedQuery) { query in
                ResultsView(title: query, query: query)
            }
            .navigationDestination(item: $linkVideo) { video in
                PlayerView(video: video)
            }
        }
    }

    private func submitSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        submittedQuery = trimmed
    }

    private func playLink() {
        guard let id = VideoLinkParser.extractVideoID(from: linkText) else {
            linkError = "看不懂這個連結，請貼上完整的 YouTube 影片連結（一般影片、Shorts 或直播都可以）。"
            return
        }
        linkError = nil
        linkVideo = VideoItem(id: id, title: "YouTube 影片", channel: "", durationText: "", isLive: false)
    }
}

struct FavoritesTab: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        NavigationStack {
            StoredListView(
                title: "收藏",
                videos: library.favorites,
                emptySymbol: "heart",
                emptyMessage: "在播放頁按「收藏」，影片就會出現在這裡。"
            )
        }
    }
}

struct HistoryTab: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        NavigationStack {
            StoredListView(
                title: "觀看紀錄",
                videos: library.history,
                emptySymbol: "clock.arrow.circlepath",
                emptyMessage: "你看過的影片會自動記錄在這裡。",
                onClear: { library.clearHistory() }
            )
        }
    }
}

struct HelpView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("在 Apple Watch 上看") {
                    helpRow(symbol: "applewatch",
                            title: "手錶 App 跟著一起裝",
                            message: "WatchYT 的手錶版就包在這個 App 裡。用 SideStore 裝好 iPhone 版之後，打開 iPhone 的「Watch」App →「我的手錶」，往下找到 WatchYT，按「安裝」就會裝到手錶上。")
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
                            message: "免費 Apple ID 簽的 App 7 天後會過期打不開。在期限前打開 SideStore 按「Refresh All」重新整理，iPhone 版和手錶版會一起續命。")
                }
                Section("關於") {
                    helpRow(symbol: "info.circle.fill",
                            title: "WatchYT",
                            message: "自己做的免費版 YouTube 播放器，不是 YouTube 官方 App。部分年齡限制、地區限制或需要登入的影片沒辦法播放。")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("說明")
        }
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
        .listRowBackground(Theme.card)
    }
}
