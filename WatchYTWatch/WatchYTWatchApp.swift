import SwiftUI

@main
struct WatchYTWatchApp: App {
    @StateObject private var library = LibraryStore()

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .environmentObject(library)
                .tint(Theme.accent)
        }
    }
}
