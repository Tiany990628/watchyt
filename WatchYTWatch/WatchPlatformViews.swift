import SwiftUI

// MARK: - Bilibili: 熱門 + 搜尋

struct BilibiliHomeView: View {
    @State private var videos: [VideoItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selected: VideoItem?

    var body: some View {
        List {
            // Search history lives on the search page, not on the
            // platform page: it only appears after tapping 搜尋 Bilibili.
            Section {
                NavigationLink {
                    BilibiliSearchPageView()
                } label: {
                    Label(L("搜尋 Bilibili"), systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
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

/// Search page reached by tapping 搜尋 Bilibili: input row on top,
/// recent searches below. The field only appears after tapping the
/// input row, so the keyboard never covers the history on entry.
struct BilibiliSearchPageView: View {
    @State private var searchText = ""
    @State private var submittedQuery: String?
    @State private var showSearchField = false

    var body: some View {
        List {
            Section {
                if showSearchField {
                    TextField(L("搜尋 Bilibili"), text: $searchText)
                        .submitLabel(.search)
                        .onSubmit { submitSearch() }
                        .listRowBackground(Theme.card)
                    Button { submitSearch() } label: {
                        Label(L("搜尋"), systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.chrome)
                    .listRowBackground(Color.black)
                } else {
                    Button { showSearchField = true } label: {
                        Label(L("搜尋 Bilibili"), systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .listRowBackground(Theme.card)
                }
            }

            SearchHistorySection(platform: "bilibili") { keyword in
                if submittedQuery == nil { submittedQuery = keyword }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L("搜尋 Bilibili"))
        .navigationDestination(item: $submittedQuery) { query in
            BilibiliSearchView(query: query)
        }
        .onDisappear { showSearchField = false }
    }

    private func submitSearch() {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, submittedQuery == nil {
            SearchHistoryStore.record(platform: "bilibili", keyword: trimmed)
            submittedQuery = trimmed
        }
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

/// Douyin opens straight into the full-screen vertical feed, like the
/// real app: first video auto-plays, swipe / crown for the next one.
/// Search and hot search live on overlay buttons, not a list first.
struct DouyinHomeView: View {
    @State private var videos: [VideoItem] = []
    @State private var feedID = UUID()
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showSearch = false
    @State private var showSearchField = false
    @State private var showHot = false
    @State private var searchText = ""
    @State private var hotWords: [DouyinHotWord] = []
    @State private var isLoadingHot = false
    @State private var controlsVisible = true
    @State private var controlsTask: Task<Void, Never>?
    @State private var hotError: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if isLoading {
                VStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text(L("載入影片中…"))
                        .font(.footnote).foregroundStyle(.white)
                }
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) { Task { await loadFeed() } }
                    .padding(.horizontal, 8)
            } else {
                DouyinFeedPagerView(videos: videos, startIndex: 0)
                    .id(feedID)
                    .ignoresSafeArea()
            }
            if controlsVisible { overlayButtons }
        }
        .simultaneousGesture(TapGesture().onEnded {
            withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = true }
            scheduleControlsHide()
        })
        .onAppear { scheduleControlsHide() }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("")
        .task { await loadFeed() }
        .sheet(isPresented: $showSearch) { searchSheet }
        .sheet(isPresented: $showHot) { hotSheet }
    }

    private var overlayButtons: some View {
        VStack {
            HStack(spacing: 8) {
                Spacer()
                Button { showHot = true; Task { await loadHot() } } label: {
                    Image(systemName: "flame.fill")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(.black.opacity(0.35), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("熱搜"))
                Button { showSearch = true } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(.black.opacity(0.35), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("搜尋抖音"))
            }
            .padding(.horizontal, 6)
            Spacer()
        }
    }

    private func scheduleControlsHide() {
        controlsTask?.cancel()
        controlsTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.25)) { controlsVisible = false }
            }
        }
    }

    private var searchSheet: some View {
        // History only inside this sheet (after tapping the search
        // button), below the input row. The field only appears after
        // tapping the input row, so the keyboard never covers history.
        List {
            Section {
                if showSearchField {
                    VStack(spacing: 12) {
                        TextField(L("搜尋抖音"), text: $searchText)
                            .submitLabel(.search)
                            .onSubmit { submitSearch(searchText) }
                        Button {
                            submitSearch(searchText)
                        } label: {
                            Label(L("搜尋"), systemImage: "magnifyingglass")
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.chrome)
                    }
                } else {
                    Button { showSearchField = true } label: {
                        Label(L("搜尋抖音"), systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .listRowBackground(Theme.card)

            SearchHistorySection(platform: "douyin") { keyword in
                submitSearch(keyword)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L("搜尋抖音"))
        .onDisappear { showSearchField = false }
    }

    private var hotSheet: some View {
        List {
            if isLoadingHot {
                LoadingRowsView().listRowBackground(Color.black)
            } else if let hotError {
                ErrorStateView(message: hotError) { Task { await loadHot() } }
                    .listRowBackground(Color.black)
            } else {
                ForEach(hotWords) { hot in
                    Button { submitSearch(hot.word) } label: {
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
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .listRowBackground(Color.black)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L("熱搜榜"))
    }

    private func submitSearch(_ raw: String) {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        SearchHistoryStore.record(platform: "douyin", keyword: query)
        showSearch = false
        showHot = false
        Task { await loadSearch(query) }
    }

    private func loadFeed() async {
        isLoading = true
        errorMessage = nil
        do {
            videos = try await DouyinService.feed(count: 10)
            feedID = UUID()
        } catch {
            errorMessage = error.localizedDescription
            videos = []
        }
        isLoading = false
    }

    private func loadSearch(_ query: String) async {
        isLoading = true
        errorMessage = nil
        do {
            let results = try await DouyinService.search(keyword: query)
            if results.isEmpty {
                errorMessage = L("推薦裡找不到相關影片，換個關鍵字試試。")
            } else {
                videos = results
                feedID = UUID()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadHot() async {
        guard hotWords.isEmpty, !isLoadingHot else { return }
        isLoadingHot = true
        hotError = nil
        do {
            hotWords = try await DouyinService.hotList()
        } catch {
            hotError = error.localizedDescription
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
                            if abs(i - index) <= 1, let thumb = video.thumbnailURL {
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
        .navigationTitle("")
        .onChange(of: index) { _, newIndex in
            if newIndex >= videos.count - 1 { Task { await loadMore() } } // no neighbour prefetch: fetch only at end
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
