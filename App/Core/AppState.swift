import SwiftUI

enum AppTab: Hashable { case mushaf, index, search, listen, more }

enum ThemeChoice: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "حسب النظام"
        case .light: return "نهاري"
        case .dark: return "ليلي"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum SettingsKey {
    static let theme = "theme"
    static let lastPage = "lastPage"
    static let readerMode = "readerMode"
    static let textFontSize = "textFontSize"
    static let keepAwake = "keepAwake"
    static let startFullScreen = "startFullScreen"
    static let fullScreenHintShown = "fullScreenHintShown"
    static let reminderOn = "reminderOn"
    static let reminderHour = "reminderHour"
    static let reminderMinute = "reminderMinute"
    static let reciter = "reciter"
    static let repeatCount = "repeatCount"
    static let rangeRepeat = "rangeRepeat"
    static let playbackRate = "playbackRate"
    static let lastListening = "lastListening"
    static let playlists = "playlists"
    static let dailyGoal = "dailyGoalPages"
    static let weeklyGoal = "weeklyGoalPages"
    static let monthlyGoal = "monthlyGoalPages"
    static let hijriAdjust = "hijriAdjust"
    static let prayerMethod = "prayerMethod"
    static let asrMethod = "asrMethod"
}

/// حالة التطبيق والتنقل بين الشاشات
@MainActor
final class AppState: ObservableObject {
    @Published var tab: AppTab = .mushaf
    @Published var readerPage: Int
    @Published var highlightedAyahID: Int?
    @Published var showPlayer = false
    @Published var outcome: IntegrityOutcome?
    @Published var userStore: UserStore?
    @Published var userStoreError: String?

    var store: QuranStore? {
        if case .verified(_, _, let s) = outcome { return s }
        return nil
    }

    var manifest: QuranManifest? {
        if case .verified(let m, _, _) = outcome { return m }
        return nil
    }

    init() {
        let saved = UserDefaults.standard.integer(forKey: SettingsKey.lastPage)
        readerPage = (1...QuranStore.pageCount).contains(saved) ? saved : 1
    }

    func boot() async {
        let result = await Task.detached(priority: .userInitiated) { IntegrityEngine.verify() }.value
        if case .verified(let m, _, _) = result { QuranFont.postscriptName = m.font.postscriptName }
        do { userStore = try UserStore() } catch { userStoreError = error.localizedDescription }
        outcome = result
        // تجهيز الفهارس في الخلفية حتى تفتح فوراً
        if case .verified(_, _, let store) = result {
            // خطوط صفحات المصحف تُنزَّل أول مرة فقط ثم تعمل بلا إنترنت
            FontDownloader.shared.startIfNeeded()
            Task.detached(priority: .utility) {
                _ = store.pageStarts()
                _ = store.juzList()
                _ = store.rubMarks()
                _ = store.quarterStarts()
            }
        }
    }

    func open(page: Int, highlight ayahID: Int? = nil) {
        readerPage = min(max(page, 1), QuranStore.pageCount)
        highlightedAyahID = ayahID
        tab = .mushaf
    }

    func open(ayah: Ayah) { open(page: ayah.page, highlight: ayah.id) }

    func savePosition(_ page: Int) {
        UserDefaults.standard.set(page, forKey: SettingsKey.lastPage)
    }
}
