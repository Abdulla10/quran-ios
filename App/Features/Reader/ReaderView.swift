import SwiftUI

enum ReaderMode: String { case mushaf, text }

struct ReaderView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var audio: AudioPlayer
    let store: QuranStore
    @ObservedObject var user: UserStore

    @AppStorage(SettingsKey.readerMode) private var modeRaw = ReaderMode.mushaf.rawValue
    @AppStorage(SettingsKey.keepAwake) private var keepAwake = true
    @State private var selectedAyah: Ayah?
    @State private var fullScreen = false
    @State private var showGoTo = false
    @State private var logTask: Task<Void, Never>?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var mode: ReaderMode { ReaderMode(rawValue: modeRaw) ?? .mushaf }

    private var highlighted: Set<Int> {
        var s = Set<Int>()
        if let h = app.highlightedAyahID { s.insert(h) }
        if let a = audio.currentAyahID { s.insert(a) }
        return s
    }

    private var currentSuraForPage: SuraInfo? {
        store.lines(page: app.readerPage).first { $0.kind == .text }?.firstAyahID
            .flatMap { store.ayah(id: $0) }.flatMap { store.sura($0.sura) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                switch mode {
                case .mushaf: mushaf
                case .text: TextReaderView(store: store, user: user, sura: currentSuraForPage?.id ?? 1, onSelect: { selectedAyah = $0 })
                }
                // تنبيه المراجعة البشرية يبقى ظاهراً حتى يُعتمد النص فعلياً
                if let m = app.manifest, !m.isApproved, !fullScreen { PreviewBanner() }
            }
            .background(Color.qBackground.ignoresSafeArea())
            .navigationTitle(currentSuraForPage?.name ?? "المصحف")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(fullScreen ? .hidden : .visible, for: .navigationBar)
            .toolbar(fullScreen ? .hidden : .visible, for: .tabBar)
            .statusBarHidden(fullScreen)
            .toolbar { toolbarContent }
            .overlay(alignment: .bottomLeading) {
                if fullScreen {
                    Button { withAnimation { fullScreen = false } } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .padding(10).background(.ultraThinMaterial, in: Circle())
                    }
                    .padding()
                    .accessibilityLabel("الخروج من ملء الشاشة")
                }
            }
            .sheet(item: $selectedAyah) { a in
                AyahActionsSheet(ayah: a, store: store, user: user)
                    .presentationDetents(sizeClass == .regular ? [.large] : [.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showGoTo) {
                GoToView(store: store) { page, ayahID in
                    app.open(page: page, highlight: ayahID)
                    showGoTo = false
                }
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = keepAwake; scheduleLog(app.readerPage) }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; logTask?.cancel() }
        .onChange(of: keepAwake) { UIApplication.shared.isIdleTimerDisabled = $0 }
        .onChange(of: app.readerPage) { p in
            app.savePosition(p)
            scheduleLog(p)
        }
        .onChange(of: audio.currentAyahID) { id in
            guard let id, let a = store.ayah(id: id), a.page != app.readerPage, mode == .mushaf else { return }
            withAnimation { app.readerPage = a.page }
        }
    }

    private func pageView(_ p: Int, inSpread: Bool) -> some View {
        MushafPageView(page: p, store: store, highlighted: highlighted, inSpread: inSpread,
                       onTap: { id in app.highlightedAyahID = id; selectedAyah = store.ayah(id: id) },
                       onLongPress: { id in app.highlightedAyahID = id; selectedAyah = store.ayah(id: id) })
    }

    /// صفحتان متقابلتان في الآيباد الأفقي: الفردية يميناً والزوجية يساراً كما في المصحف المطبوع
    private var spreadSelection: Binding<Int> {
        Binding(get: { (app.readerPage - 1) / 2 }, set: { app.readerPage = $0 * 2 + 1 })
    }

    static func usesSpread(_ size: CGSize) -> Bool {
        size.width > size.height && size.width >= 900 && size.height >= 500
    }

    private var mushaf: some View {
        GeometryReader { geo in
            Group {
                if Self.usesSpread(geo.size) {
                    TabView(selection: spreadSelection) {
                        ForEach(0..<(QuranStore.pageCount / 2), id: \.self) { s in
                            HStack(spacing: 0) {
                                pageView(s * 2 + 1, inSpread: true)
                                pageView(s * 2 + 2, inSpread: true)
                            }
                            .tag(s)
                        }
                    }
                } else {
                    TabView(selection: $app.readerPage) {
                        ForEach(1...QuranStore.pageCount, id: \.self) { p in
                            pageView(p, inSpread: false).tag(p)
                        }
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(Color.qBackground)
        .ignoresSafeArea(edges: fullScreen ? .all : [])
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarLeading) {
            Button { showGoTo = true } label: { Image(systemName: "arrow.uturn.left.circle") }
                .accessibilityLabel("انتقال إلى آية أو صفحة")
            Button { withAnimation { fullScreen = true } } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                .accessibilityLabel("ملء الشاشة")
        }
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            Button {
                modeRaw = (mode == .mushaf ? ReaderMode.text : .mushaf).rawValue
            } label: { Image(systemName: mode == .mushaf ? "text.alignright" : "book") }
                .accessibilityLabel(mode == .mushaf ? "القراءة النصية" : "عرض المصحف")
            Button {
                if let first = store.ayat(page: app.readerPage).first, let s = store.sura(first.sura) {
                    user.addBookmark(ayah: first, title: "\(s.name) — صفحة \(ArabicNumber.string(app.readerPage))")
                }
            } label: { Image(systemName: "bookmark") }
                .accessibilityLabel("إضافة علامة مرجعية للصفحة")
        }
    }

    /// تسجيل الصفحة كمقروءة بعد بقاء القارئ عليها 4 ثوانٍ على الأقل
    private func scheduleLog(_ page: Int) {
        logTask?.cancel()
        logTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, app.readerPage == page else { return }
            user.logPageRead(page)
        }
    }
}
