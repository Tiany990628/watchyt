import SwiftUI

struct VideoRow: View {
    let video: VideoItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: video.thumbnailURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        ZStack {
                            Theme.card
                            Image(systemName: "play.rectangle.fill")
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .frame(width: thumbnailWidth, height: thumbnailWidth * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                if video.isLive {
                    Text(L("直播"))
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Theme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(4)
                } else if !video.durationText.isEmpty {
                    Text(video.durationText)
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.75))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(4)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(titleFont)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !video.channel.isEmpty {
                    Text(video.channel)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(video.title)，\(video.channel)\(video.isLive ? "，直播中" : "")")
    }

    private var thumbnailWidth: CGFloat {
        #if os(watchOS)
        return 72
        #else
        return 128
        #endif
    }

    private var titleFont: Font {
        #if os(watchOS)
        return .footnote.weight(.semibold)
        #else
        return .subheadline.weight(.semibold)
        #endif
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 48, height: 48)
                .background(Theme.graphite, in: Circle())
                .overlay(Circle().strokeBorder(Theme.tileBorder, lineWidth: 1))
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
    }
}

struct ErrorStateView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .font(.title2)
                .foregroundStyle(Theme.accent)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Button {
                retry()
            } label: {
                Label(L("再試一次"), systemImage: "arrow.clockwise")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.chrome)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 16)
    }
}

/// Search results for a query, used by categories and free-text search on both platforms.
struct ResultsView: View {
    let title: String
    let query: String

    @State private var videos: [VideoItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selected: VideoItem?

    var body: some View {
        List {
            if isLoading {
                LoadingRowsView()
                    .listRowBackground(Theme.background)
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) { Task { await load() } }
                    .listRowBackground(Theme.background)
            } else if videos.isEmpty {
                EmptyStateView(symbol: "magnifyingglass",
                               title: L("找不到影片"),
                               message: L("換個關鍵字再搜尋看看。"))
                    .listRowBackground(Theme.background)
            } else {
                ForEach(videos) { video in
                    Button { if selected == nil { selected = video } } label: {
                        VideoRow(video: video)
                    }
                    .buttonStyle(PressableStyle())
                    .listRowBackground(Theme.background)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(title)
        .navigationDestination(item: $selected) { video in
            PlayerView(video: video)
        }
        .task(id: query) { await load() }
        #if os(iOS)
        .refreshable { await load() }
        #endif
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            videos = try await YouTubeService.search(query: query)
        } catch {
            errorMessage = error.localizedDescription
            videos = []
        }
        isLoading = false
    }
}

/// A stored list (favorites / history) with empty state.
struct StoredListView: View {
    let title: String
    let emptySymbol: String
    let emptyMessage: String
    var onClear: (() -> Void)?
    // Snapshot taken once on entry. The live library arrays must not feed
    // this list: PlayerView records history shortly after appearing, and
    // mutating/reordering the list underneath an active push made SwiftUI
    // push a second copy of this page on top of the player.
    @State private var videos: [VideoItem]
    @State private var selected: VideoItem?

    init(title: String, videos: [VideoItem], emptySymbol: String,
         emptyMessage: String, onClear: (() -> Void)? = nil) {
        self.title = title
        self.emptySymbol = emptySymbol
        self.emptyMessage = emptyMessage
        self.onClear = onClear
        _videos = State(initialValue: videos)
    }

    private var rowBackground: Color {
#if os(iOS)
        return Color(.secondarySystemGroupedBackground)
#else
        return Theme.background
#endif
    }

    var body: some View {
        Group {
#if os(iOS)
        ScrollView {
            VStack(spacing: 24) {
                CardSection {
                    if videos.isEmpty {
                        EmptyStateView(symbol: emptySymbol, title: L("還沒有內容"), message: emptyMessage)
                            .cardRow(separator: false, separatorLeading: 12)
                    } else {
                        ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                            Button { if selected == nil { selected = video } } label: {
                                VideoRow(video: video)
                            }
                            .buttonStyle(PressableStyle())
                            .cardRow(separator: index != videos.count - 1 || onClear != nil,
                                     separatorLeading: 152)
                        }
                        if let onClear {
                            Button(role: .destructive) {
                                videos = []
                                onClear()
                            } label: {
                                Label(L("清除全部"), systemImage: "trash")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                            .cardRow(separator: false, separatorLeading: 12)
                        }
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .background(Color(.systemGroupedBackground))
#else
        List {
            if videos.isEmpty {
                EmptyStateView(symbol: emptySymbol, title: L("還沒有內容"), message: emptyMessage)
                    .listRowBackground(rowBackground)
            } else {
                ForEach(videos) { video in
                    Button { if selected == nil { selected = video } } label: {
                        VideoRow(video: video)
                    }
                    .buttonStyle(PressableStyle())
                    .listRowBackground(rowBackground)
                }
                if let onClear {
                    Button(role: .destructive) {
                        videos = []
                        onClear()
                    } label: {
                        Label(L("清除全部"), systemImage: "trash")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(rowBackground)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
#endif
        }
        .navigationTitle(title)
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .navigationDestination(item: $selected) { video in
            PlayerView(video: video)
        }
    }
}

/// Skeleton rows while loading: reserves the final row height so content
/// does not jump when results land (layout-shift rule).
struct LoadingRowsView: View {
    var body: some View {
        VStack(spacing: 16) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Theme.card)
                        .frame(width: thumbWidth, height: thumbWidth * 9 / 16)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).fill(Theme.card)
                            .frame(height: 12)
                        RoundedRectangle(cornerRadius: 4).fill(Theme.card)
                            .frame(width: 90, height: 12)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("載入中…"))
    }

    private var thumbWidth: CGFloat {
        #if os(watchOS)
        return 72
        #else
        return 128
        #endif
    }
}
