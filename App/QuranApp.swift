import SwiftUI
import UIKit

@main
struct QuranApp: App {
    @StateObject private var app = AppState()
    @StateObject private var audio = AudioPlayer()
    @StateObject private var downloader = AudioDownloader()

    init() {
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = Palette.card
        tab.shadowColor = Palette.frame.withAlphaComponent(0.35)
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(audio)
                .environmentObject(downloader)
        }
    }
}
