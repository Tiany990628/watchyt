import SwiftUI
import AVFoundation

@main
struct WatchYTApp: App {
    @StateObject private var library = LibraryStore()
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.current.rawValue

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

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
