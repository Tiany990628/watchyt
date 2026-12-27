import Foundation

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var favorites: [VideoItem] = []
    @Published private(set) var history: [VideoItem] = []
    @Published var quality: Int {
        didSet { UserDefaults.standard.set(quality, forKey: "quality") }
    }

    private let favoritesKey = "favorites.v1"
    private let historyKey = "history.v1"

    init() {
        let savedQuality = UserDefaults.standard.integer(forKey: "quality")
        #if os(watchOS)
        // Battery: watch defaults to 360p (display is small); user can raise on home.
        quality = [360, 480, 720].contains(savedQuality) ? savedQuality : 360
#else
        quality = [360, 480, 720].contains(savedQuality) ? savedQuality : 480
#endif
        favorites = Self.load(key: favoritesKey)
        history = Self.load(key: historyKey)
    }

    func isFavorite(_ video: VideoItem) -> Bool {
        favorites.contains { $0.identityKey == video.identityKey }
    }

    func toggleFavorite(_ video: VideoItem) {
        if isFavorite(video) {
            favorites.removeAll { $0.identityKey == video.identityKey }
        } else {
            favorites.insert(video, at: 0)
        }
        save(favorites, key: favoritesKey)
    }

    func recordHistory(_ video: VideoItem) {
        history.removeAll { $0.identityKey == video.identityKey }
        history.insert(video, at: 0)
        if history.count > 60 { history = Array(history.prefix(60)) }
        save(history, key: historyKey)
    }

    func clearHistory() {
        history = []
        save(history, key: historyKey)
    }

    private func save(_ items: [VideoItem], key: String) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load(key: String) -> [VideoItem] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([VideoItem].self, from: data) else {
            return []
        }
        return items
    }
}
