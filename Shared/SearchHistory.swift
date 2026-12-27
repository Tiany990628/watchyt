import SwiftUI

/// Recent search keywords per platform, newest first, max 10.
extension Notification.Name {
    static let searchHistoryChanged = Notification.Name("searchHistoryChanged")
}

enum SearchHistoryStore {
    static func keywords(platform: String) -> [String] {
        UserDefaults.standard.stringArray(forKey: "searchHistory.\(platform)") ?? []
    }
    static func record(platform: String, keyword: String) {
        let k = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        var list = keywords(platform: platform).filter { $0 != k }
        list.insert(k, at: 0)
        UserDefaults.standard.set(Array(list.prefix(10)), forKey: "searchHistory.\(platform)")
        NotificationCenter.default.post(name: .searchHistoryChanged, object: platform)
    }
    static func clear(platform: String) {
        UserDefaults.standard.removeObject(forKey: "searchHistory.\(platform)")
        NotificationCenter.default.post(name: .searchHistoryChanged, object: platform)
    }
}

/// List section: recent keywords, tap to search, clear button.
struct SearchHistorySection: View {
    let platform: String
    let onPick: (String) -> Void
    @State private var keywords: [String]

    init(platform: String, onPick: @escaping (String) -> Void) {
        self.platform = platform
        self.onPick = onPick
        // Load synchronously: an empty Section in a List never fires
        // onAppear, so relying on it left history permanently blank.
        _keywords = State(initialValue: SearchHistoryStore.keywords(platform: platform))
    }

    var body: some View {
            Section {
                ForEach(keywords, id: \.self) { keyword in
                    Button {
                        SearchHistoryStore.record(platform: platform, keyword: keyword)
                        keywords = SearchHistoryStore.keywords(platform: platform)
                        onPick(keyword)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(Theme.secondaryText)
                            Text(keyword)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .listRowBackground(Theme.card)
                }
                if !keywords.isEmpty { Button(role: .destructive) {
                    SearchHistoryStore.clear(platform: platform)
                    keywords = []
                } label: {
                    Label(L("清除搜尋紀錄"), systemImage: "trash")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .listRowBackground(Theme.card) }
            } header: {
                if !keywords.isEmpty { Text(L("搜尋紀錄")) }
            }
            .onAppear { keywords = SearchHistoryStore.keywords(platform: platform) }
            .onReceive(NotificationCenter.default.publisher(for: .searchHistoryChanged)) { note in
                if (note.object as? String) == platform {
                    keywords = SearchHistoryStore.keywords(platform: platform)
                }
            }
    }
}
