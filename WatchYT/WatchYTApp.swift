import SwiftUI
import AVFoundation

@main
struct WatchYTApp: App {
    @StateObject private var library = LibraryStore()
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.current.rawValue
    init() { MediaCache.configure() } // replay cache; no background refresh registered

    // Audio session activates only during playback (PlayerModel), not at
    // launch, so it does not hold the audio route / drain battery idle.

    var body: some Scene {
        WindowGroup {
            ContentView()
                .id(appLanguage)
                .environmentObject(library)
                .preferredColorScheme(.dark)
                .tint(Theme.chrome)
        }
    }
}
