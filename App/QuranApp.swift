import SwiftUI

@main
struct QuranApp: App {
    @StateObject private var app = AppState()
    @StateObject private var audio = AudioPlayer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(audio)
        }
    }
}
