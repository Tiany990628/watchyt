import SwiftUI

// MARK: - Bilibili: 熱門 + 搜尋

struct BilibiliHomeView: View {
    @State private var searchText = ""
    @State private var submittedQuery: String?
    @State private var videos: [VideoItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selected: VideoItem?

    var body: some View {
        List {
            Section {
                TextField(L("搜尋 Bilibili"), text: $searchText)
                    .submitLabel(.search)
                    .onSubmit {
                        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty, submittedQuery == nil {
                            submittedQuery = trimmed
                        }
                    }
                    .listRowBackground(Theme.card)
            }

            Section(L("熱門")) {
                if isLoading {
                    LoadingRowsView()
                        .listRowBackground(Color.black)
                } else if let errorMessage {
                    ErrorStateView(message: errorMessage) { Task { await load() } }
                        .listRowBackground(Color.black)
                } else {
                    ForEach(videos) { video in
                        Button { if selected == nil { selected = video } } label: {
                            VideoRow(video: video)
                        }
                        .buttonStyle(PressableStyle())
                        .listRowBackground(Color.black)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("Bilibili")
        .navigationDestination(item: $selected) { video in
            PlayerView(video: video)
        }
        .navigationDestination(item: $submittedQuery) { query in
            BilibiliSearchView(query: query)
        }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            videos = try await BilibiliService.popular()
        } catch {
            errorMessage = error.localizedDescription
            videos = []
        }
        isLoading = false
    }
}

struct BilibiliSearchView: View {
    let query: String

    @State private var videos: [VideoItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selected: VideoItem?

    var body: some View {
        List {
            if isLoading {
                LoadingRowsView()
                    .listRowBackground(Color.black)
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) { Task { await load() } }
                    .listRowBackground(Color.black)
            } else if videos.isEmpty {
                EmptyStateView(symbol: "magnifyingglass",
                               title: L("找不到影片"),
                               message: L("換個關鍵字再搜尋看看。"))
                    .listRowBackground(Color.black)
            } else {
                ForEach(videos) { video in
                    Button { if selected == nil { selected = video } } label: {
                        VideoRow(video: video)
                    }
                    .buttonStyle(PressableStyle())
                    .listRowBackground(Color.black)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(query)
        .navigationDestination(item: $selected) { video in
            PlayerView(video: video)
        }
        .task(id: query) { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            videos = try await BilibiliService.search(keyword: query)
        } catch {
            errorMessage = error.localizedDescription
            videos = []
        }
        isLoading = false
    }
}

// MARK: - 抖音：推薦 + 熱搜榜
// 推薦 feed 由使用者自己的 YOINK 後端做請求簽名；搜尋被登入牆擋住，不做假的。
// 貼連結播放只在 iPhone 版（手錶上貼連結不實際）。

struct DouyinHomeView: View {
    private enum Tab: CaseIterable {
        case feed
        case hot

        var title: String {
            switch self {
            case .feed: return L("推薦")
            case .hot: return L("熱搜")
            }
        }
    }

    @State private var tab: Tab = .feed
    @State private var feedVideos: [VideoItem] = []
    @State private var isLoadingFeed = true
    @State private var feedError: String?
    @State private var hotWords: [DouyinHotWord] = []
    @State private var isLoadingHot = true
    @State private var hotError: String?
    @State private var hotLoaded = false
    @State private var pagerIndex = 0
    @State private var showPager = false
    @State private var searchText = ""
    @State private var submittedQuery: String?

    var body: some View {
        List {
            Section {
                TextField(L("搜尋抖音"), text: $searchText)
                    .submitLabel(.search)
                    .onSubmit {
                        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty, submittedQuery == nil { submittedQuery = trimmed }
                    }
                    .listRowBackground(Theme.card)
            }
            Section {
                // Segmented picker style is unavailable on watchOS.
                HStack(spacing: 8) {
                    ForEach(Tab.allCases, id: \.self) { value in
                        Button {
                            withAnimation(.spring(duration: 0.3, bounce: 0)) { tab = value }
                        } label: {
                            Text(value.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(tab == value ? .black : .white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                                .padding(.vertical, 6)
                                .background(tab == value ? Color.white : Theme.card,
                                            in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .listRowBackground(Color.black)
            }

            if tab == .feed {
                feedSection
            } else {
                hotSection
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L("抖音"))
        .navigationDestination(isPresented: $showPager) {
            DouyinFeedPagerView(videos: feedVideos, startIndex: pagerIndex)
        }
        .navigationDestination(item: $submittedQuery) { query in
            DouyinSearchView(query: query)
        }
        .task { await loadFeed() }
        .onChange(of: tab) { _, newTab in
            if newTab == .hot, !hotLoaded {
                Task { await loadHot() }
            }
        }
    }

    @ViewBuilder
    private var feedSection: some View {
        Section(L("推薦")) {
            if isLoadingFeed {
                LoadingRowsView()
                    .listRowBackground(Color.black)
            } else if let feedError {
                ErrorStateView(message: feedError) { Task { await loadFeed() } }
                    .listRowBackground(Color.black)
            } else {
                ForEach(Array(feedVideos.enumerated()), id: \.element.id) { index, video in
                    Button { if !showPager { pagerIndex = index; showPager = true } } label: {
                        VideoRow(video: video)
                    }
                    .buttonStyle(PressableStyle())
                    .listRowBackground(Color.black)
                }
                Button {
                    Task { await loadFeed() }
                } label: {
                    Label(L("換一批"), systemImage: "arrow.clockwise")
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .listRowBackground(Theme.card)
            }
        }
    }

    @ViewBuilder
    private var hotSection: some View {
        Section(L("熱搜榜")) {
            if isLoadingHot {
                LoadingRowsView()
                    .listRowBackground(Color.black)
            } else if let hotError {
                ErrorStateView(message: hotError) { Task { await loadHot() } }
                    .listRowBackground(Color.black)
            } else {
                ForEach(hotWords) { hot in
                    NavigationLink {
                        DouyinHotDetailView(hot: hot)
                    } label: {
                        HStack(spacing: 8) {
                            Text("\(hot.rank)")
                                .font(.body.weight(.bold).monospacedDigit())
                                .foregroundStyle(hot.rank <= 3 ? Theme.accent : Theme.secondaryText)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hot.word)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Text(hot.hotText)
                                    .font(.caption2)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 2)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .listRowBackground(Color.black)
                }
            }
        }
    }

    private func loadFeed() async {
        isLoadingFeed = true
        feedError = nil
        do {
            feedVideos = try await DouyinService.feed(count: 10)
        } catch {
            feedError = error.localizedDescription
            feedVideos = []
        }
        isLoadingFeed = false
    }

    private func loadHot() async {
        isLoadingHot = true
        hotError = nil
        do {
            hotWords = try await DouyinService.hotList()
            hotLoaded = true
        } catch {
            hotError = error.localizedDescription
            hotWords = []
        }
        isLoadingHot = false
    }
}

struct DouyinHotDetailView: View {
    let hot: DouyinHotWord

    var body: some View {
        List {
            Section {
                if let cover = hot.cover, let url = URL(string: cover) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            Theme.card
                        }
                    }
                    .frame(height: 90)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .listRowBackground(Color.black)
                }
                Text(hot.word)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .listRowBackground(Color.black)
                Text(L10nFormat.hotRank(rank: hot.rank, hotText: hot.hotText))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Color.black)
                Text(L("熱搜還不能直接點開看影片；回「推薦」分頁有可以直接播放的影片。"))
                    .font(.caption2)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Color.black)
            }

        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L("熱搜"))
    }
}


/// Vertical swipe feed: crown / swipe up-down, current page auto-plays,
/// neighbours show thumbnails only so one player runs at a time.
struct DouyinFeedPagerView: View {
    @State private var videos: [VideoItem]
    @State private var index: Int
    @State private var loadingMore = false

    init(videos: [VideoItem], startIndex: Int) {
        _videos = State(initialValue: videos)
        _index = State(initialValue: min(startIndex, max(videos.count - 1, 0)))
    }

    var body: some View {
        TabView(selection: $index) {
            ForEach(Array(videos.enumerated()), id: \.element.id) { i, video in
                Group {
                    if i == index {
                        PlayerView(video: video)
                    } else {
                        ZStack {
                            Color.black.ignoresSafeArea()
                            if let thumb = video.thumbnailURL {
                                AsyncImage(url: thumb) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: { Color.black }
                                .ignoresSafeArea()
                                .opacity(0.6)
                            }
                            VStack {
                                Spacer()
                                Text(video.title)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 12)
                            }
                        }
                    }
                }
                .tag(i)
            }
        }
        .tabViewStyle(.verticalPage)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(L("抖音"))
        .onChange(of: index) { _, newIndex in
            if newIndex >= videos.count - 2 { Task { await loadMore() } }
        }
    }

    private func loadMore() async {
        guard !loadingMore else { return }
        loadingMore = true
        if let more = try? await DouyinService.feed(count: 10) {
            let known = Set(videos.map(\.id))
            videos += more.filter { !known.contains($0.id) }
        }
        loadingMore = false
    }
}

struct DouyinSearchView: View {
    let query: String
    @State private var videos: [VideoItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var pagerIndex = 0
    @State private var showPager = false

    var body: some View {
        List {
            if isLoading {
                LoadingRowsView().listRowBackground(Color.black)
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) { Task { await load() } }
                    .listRowBackground(Color.black)
            } else {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    Button { if !showPager { pagerIndex = index; showPager = true } } label: {
                        VideoRow(video: video)
                    }
                    .buttonStyle(PressableStyle())
                    .listRowBackground(Color.black)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(query)
        .navigationDestination(isPresented: $showPager) {
            DouyinFeedPagerView(videos: videos, startIndex: pagerIndex)
        }
        .task(id: query) { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            videos = try await DouyinService.search(keyword: query)
        } catch {
            errorMessage = error.localizedDescription
            videos = []
        }
        isLoading = false
    }
}
