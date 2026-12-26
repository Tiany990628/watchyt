import SwiftUI

@main
struct WatchYTWatchApp: App {
    @StateObject private var library = LibraryStore()
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.current.rawValue

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .id(appLanguage)
                .environmentObject(library)
                .tint(Theme.accent)
        }
    }
}
