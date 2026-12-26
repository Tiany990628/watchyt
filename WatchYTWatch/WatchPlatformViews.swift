import SwiftUI

// MARK: - Bilibili: 熱門 + 搜尋

struct BilibiliHomeView: View {
    @State private var searchText = ""
    @State private var submittedQuery: String?
    @State private var videos: [VideoItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                TextField("搜尋 Bilibili", text: $searchText)
                    .submitLabel(.search)
                    .onSubmit {
                        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            submittedQuery = trimmed
                        }
                    }
                    .listRowBackground(Theme.card)
            }

            Section("熱門") {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("載入中…")
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .listRowBackground(Color.black)
                } else if let errorMessage {
                    ErrorStateView(message: errorMessage) { Task { await load() } }
                        .listRowBackground(Color.black)
                } else {
                    ForEach(videos) { video in
                        NavigationLink(value: video) {
                            VideoRow(video: video)
                        }
                        .listRowBackground(Color.black)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("Bilibili")
        .navigationDestination(for: VideoItem.self) { video in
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

    var body: some View {
        List {
            if isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("載入中…")
                        .foregroundStyle(Theme.secondaryText)
                }
                .listRowBackground(Color.black)
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) { Task { await load() } }
                    .listRowBackground(Color.black)
            } else if videos.isEmpty {
                EmptyStateView(symbol: "magnifyingglass",
                               title: "找不到影片",
                               message: "換個關鍵字再搜尋看看。")
                    .listRowBackground(Color.black)
            } else {
                ForEach(videos) { video in
                    NavigationLink(value: video) {
                        VideoRow(video: video)
                    }
                    .listRowBackground(Color.black)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(query)
        .navigationDestination(for: VideoItem.self) { video in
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

// MARK: - 抖音：熱搜榜
// 抖音影片搜尋/推薦流需要請求簽名，這版不做假的；熱搜榜是真的。
// 貼連結播放只在 iPhone 版（手錶上貼連結不實際）。

struct DouyinHomeView: View {
    @State private var hotWords: [DouyinHotWord] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Text("抖音搜尋需要簽名，這版先看熱搜榜；想看的影片可以在 iPhone 版貼連結播放。")
                    .font(.caption2)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Color.black)
            }

            Section("熱搜榜") {
                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("載入中…")
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .listRowBackground(Color.black)
                } else if let errorMessage {
                    ErrorStateView(message: errorMessage) { Task { await load() } }
                        .listRowBackground(Color.black)
                } else {
                    ForEach(hotWords) { hot in
                        NavigationLink {
                            DouyinHotDetailView(hot: hot)
                        } label: {
                            HStack(spacing: 8) {
                                Text("\(hot.rank)")
                                    .font(.body.weight(.bold))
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
                        }
                        .listRowBackground(Color.black)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("抖音")
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            hotWords = try await DouyinService.hotList()
        } catch {
            errorMessage = error.localizedDescription
            hotWords = []
        }
        isLoading = false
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
                Text("熱搜第 \(hot.rank) 名・\(hot.hotText)")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Color.black)
                Text("抖音搜尋需要請求簽名，這版還不能直接點熱搜看影片。想看的影片可以在 iPhone 版貼連結播放。")
                    .font(.caption2)
                    .foregroundStyle(Theme.secondaryText)
                    .listRowBackground(Color.black)
            }

        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("熱搜")
    }
}
