import SwiftUI

/// Watch home: a platform list in the watchOS system style —
/// round graphite icon + name rows on black (glyph shape, not colour).
struct WatchContentView: View {
    @EnvironmentObject private var library: LibraryStore

    private var versionText: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return "WristPlay \(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    YouTubeHomeView()
                } label: {
                    PlatformRow(symbol: "play.rectangle.fill", title: "YouTube")
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                NavigationLink {
                    DouyinHomeView()
                } label: {
                    PlatformRow(symbol: "music.note", title: L("抖音"))
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                NavigationLink {
                    BilibiliHomeView()
                } label: {
                    PlatformRow(symbol: "tv.fill", title: "Bilibili")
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
                    PlatformRow(symbol: "heart.fill", title: L("收藏"))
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
                    PlatformRow(symbol: "clock.fill", title: L("觀看紀錄"))
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                NavigationLink {
                    QualityPickerView()
                } label: {
                    PlatformRow(symbol: "rectangle.stack.fill", title: L("預設畫質"), value: "\(library.quality)p")
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                NavigationLink {
                    LanguagePickerView()
                } label: {
                    PlatformRow(symbol: "globe", title: L("語言"))
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Color.black)

                Text(versionText)
                    .font(.caption2)
                    .foregroundStyle(.gray)
                    .frame(maxWidth: .infinity, alignment: .center)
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
    let title: String
    var value: String? = nil

    private var glyphSize: CGFloat {
        switch symbol {
        case "tv.fill": return 14
        case "music.note", "globe": return 17
        default: return 16
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: glyphSize, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.graphite, in: Circle())
                .overlay(Circle().strokeBorder(Theme.tileBorder, lineWidth: 1))
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let value {
                Text(value)
                    .font(.body)
                    .foregroundStyle(.gray)
            }
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct YouTubeHomeView: View {
    var body: some View {
        List {
            // Search history lives on the search page, not on the
            // platform page: it only appears after tapping 搜尋影片.
            Section {
                NavigationLink {
                    YouTubeSearchPageView()
                } label: {
                    Label(L("搜尋影片"), systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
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
    }
}

/// Search page reached by tapping 搜尋影片: input row on top, recent
/// searches below. The field only appears after tapping the input row,
/// so the keyboard never covers the history on entry.
struct YouTubeSearchPageView: View {
    @State private var searchText = ""
    @State private var submittedQuery: String?
    @State private var showSearchField = false

    var body: some View {
        List {
            Section {
                if showSearchField {
                    TextField(L("搜尋影片"), text: $searchText)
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
                        Label(L("搜尋影片"), systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .listRowBackground(Theme.card)
                }
            }

            SearchHistorySection(platform: "youtube") { keyword in
                if submittedQuery == nil { submittedQuery = keyword }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L("搜尋影片"))
        .navigationDestination(item: $submittedQuery) { query in
            ResultsView(title: query, query: query)
        }
        .onDisappear { showSearchField = false }
    }

    private func submitSearch() {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, submittedQuery == nil {
            SearchHistoryStore.record(platform: "youtube", keyword: trimmed)
            submittedQuery = trimmed
        }
    }
}


struct QualityPickerView: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        List {
            ForEach([360, 480, 720], id: \.self) { quality in
                Button {
                    library.quality = quality
                } label: {
                    HStack {
                        Text("\(quality)p")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        if library.quality == quality {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Theme.chrome)
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(L("預設畫質"))
    }
}
