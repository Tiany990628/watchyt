import SwiftUI

@main
struct WatchYTWatchApp: App {
    @StateObject private var library = LibraryStore()
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.current.rawValue
    init() { MediaCache.configure() } // replay cache; no background refresh registered

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .id(appLanguage)
                .environmentObject(library)
                .tint(Theme.chrome)
        }
    }
}
