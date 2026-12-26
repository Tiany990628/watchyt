import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var searchText = ""
    @State private var submittedQuery: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("搜尋影片", text: $searchText)
                        .submitLabel(.search)
                        .onSubmit {
                            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                submittedQuery = trimmed
                            }
                        }
                        .listRowBackground(Theme.card)
                }

                Section("分類") {
                    ForEach(Categories.all) { category in
                        NavigationLink {
                            ResultsView(title: category.name, query: category.query)
                        } label: {
                            Label(category.name, systemImage: category.symbol)
                                .font(.body.weight(.semibold))
                        }
                        .listRowBackground(Theme.card)
                    }
                }

                Section("我的") {
                    NavigationLink {
                        StoredListView(
                            title: "收藏",
                            videos: library.favorites,
                            emptySymbol: "heart",
                            emptyMessage: "在播放頁按「收藏」，影片就會出現在這裡。"
                        )
                    } label: {
                        Label("收藏", systemImage: "heart.fill")
                    }
                    .listRowBackground(Theme.card)

                    NavigationLink {
                        StoredListView(
                            title: "觀看紀錄",
                            videos: library.history,
                            emptySymbol: "clock.arrow.circlepath",
                            emptyMessage: "你看過的影片會自動記錄在這裡。",
                            onClear: { library.clearHistory() }
                        )
                    } label: {
                        Label("觀看紀錄", systemImage: "clock.arrow.circlepath")
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("WatchYT")
            .navigationDestination(item: $submittedQuery) { query in
                ResultsView(title: query, query: query)
            }
        }
    }
}
