import SwiftUI

/// Watch home: a platform list in the watchOS system style —
/// round colorful icon + name rows on black.
struct WatchContentView: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    YouTubeHomeView()
                } label: {
                    PlatformRow(symbol: "play.rectangle.fill", color: .red, title: "YouTube")
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                NavigationLink {
                    DouyinHomeView()
                } label: {
                    PlatformRow(symbol: "music.note", color: .black, title: L("抖音"),
                                iconBorder: true)
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                NavigationLink {
                    BilibiliHomeView()
                } label: {
                    PlatformRow(symbol: "tv.fill",
                                color: Color(red: 0.98, green: 0.45, blue: 0.62),
                                title: "Bilibili")
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                NavigationLink {
                    StoredListView(
                        title: L("收藏"),
                        videos: library.favorites,
                        emptySymbol: "heart",
                        emptyMessage: L("在播放頁按「收藏」，影片就會出現在這裡。")
                    )
                } label: {
                    PlatformRow(symbol: "heart.fill", color: Theme.accent, title: L("收藏"))
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                NavigationLink {
                    StoredListView(
                        title: L("觀看紀錄"),
                        videos: library.history,
                        emptySymbol: "clock.arrow.circlepath",
                        emptyMessage: L("你看過的影片會自動記錄在這裡。"),
                        onClear: { library.clearHistory() }
                    )
                } label: {
                    PlatformRow(symbol: "clock.fill", color: Theme.graphite, title: L("觀看紀錄"))
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                NavigationLink {
                    LanguagePickerView()
                } label: {
                    PlatformRow(symbol: "globe", color: Theme.graphite, title: L("語言"))
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 42)
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("WristPlay")
        }
    }
}

struct PlatformRow: View {
    let symbol: String
    let color: Color
    let title: String
    var iconBorder = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(color, in: Circle())
                .overlay {
                    if iconBorder {
                        Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                    }
                }
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct YouTubeHomeView: View {
    @State private var searchText = ""
    @State private var submittedQuery: String?

    var body: some View {
        List {
            Section {
                TextField(L("搜尋影片"), text: $searchText)
                    .submitLabel(.search)
                    .onSubmit {
                        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            submittedQuery = trimmed
                        }
                    }
                    .listRowBackground(Theme.card)
            }

            Section(L("分類")) {
                ForEach(Categories.all) { category in
                    NavigationLink {
                        ResultsView(title: L(category.name), query: category.query)
                    } label: {
                        Label(L(category.name), systemImage: category.symbol)
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .listRowBackground(Theme.card)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle("YouTube")
        .navigationDestination(item: $submittedQuery) { query in
            ResultsView(title: query, query: query)
        }
    }
}
