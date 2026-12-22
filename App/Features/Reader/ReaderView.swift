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
    /// المصحف يفتح بملء الشاشة مباشرة؛ لمسة على الصفحة تُظهر القوائم وأخرى تخفيها
    @AppStorage(SettingsKey.fullScreenHintShown) private var hintShown = false
    @ObservedObject private var fonts = FontDownloader.shared
    @State private var fullScreen: Bool = {
        let d = UserDefaults.standard
        // قيمة الإعداد قد تأتي نصاً ("NO") من معاملات التشغيل، لذلك تُقرأ بـ bool(forKey:)
        let start = d.object(forKey: SettingsKey.startFullScreen) == nil ? true : d.bool(forKey: SettingsKey.startFullScreen)
        return start && (d.string(forKey: SettingsKey.readerMode) ?? ReaderMode.mushaf.rawValue) == ReaderMode.mushaf.rawValue
    }()
    @State private var showGoTo = false
    /// في ملء الشاشة: لمسة على الصفحة تُظهر قوائم شفافة فوق الصفحة (الصفحة لا تتحرك ولا يتغير حجمها)
    @State private var showControls = false
    @AppStorage(SettingsKey.theme) private var themeRaw = ThemeChoice.system.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @State private var toast: String?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var mode: ReaderMode { ReaderMode(rawValue: modeRaw) ?? .mushaf }

    private var highlighted: Set<Int> {
        var s = Set<Int>()
        if let h = app.highlightedAyahID { s.insert(h) }
        if let a = audio.currentAyahID { s.insert(a) }
        return s
    }

    /// عنوان الصفحة: اسم السورة، أو اسمي السورتين إذا اشتركتا في الصفحة
    private var pageTitle: String {
        let names = store.suras(onPage: app.readerPage).map(\.name)
        return names.isEmpty ? "المصحف" : names.joined(separator: " · ")
    }

    private var currentSuraForPage: SuraInfo? {
        store.lines(page: app.readerPage).first { $0.kind == .text }?.firstAyahID
            .flatMap { store.ayah(id: $0) }.flatMap { store.sura($0.sura) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                switch mode {
                case .mushaf:
                    mushaf
                        .id(fonts.version)
                        .overlay(alignment: .top) { FontDownloadBanner(downloader: fonts).padding(.top, 6) }
                        .overlay { if fullScreen && showControls { immersiveControls.transition(.opacity) } }
                case .text: TextReaderView(store: store, user: user, sura: currentSuraForPage?.id ?? 1, onSelect: { selectedAyah = $0 })
                }
            }
            .background(Color.qBackground.ignoresSafeArea())
            .navigationTitle(pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(fullScreen ? .hidden : .visible, for: .navigationBar)
            .toolbar(fullScreen ? .hidden : .visible, for: .tabBar)
            .toolbar { if sizeClass != .regular { toolbarContent } }
            .miniPlayer(store: store, hidden: fullScreen)
            .safeAreaInset(edge: .top, spacing: 0) {
                if sizeClass == .regular && !fullScreen { iPadControls }
            }
            .overlay(alignment: .top) {
                if let toast {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Color.qPrimary.opacity(0.95), in: Capsule())
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .accessibilityIdentifier("bookmark-toast")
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
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = keepAwake
            if fullScreen && !hintShown && mode == .mushaf {
                hintShown = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    showToast("المس الصفحة لإظهار القائمة • اضغط مطوّلاً على الآية لخياراتها", seconds: 4)
                }
            }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: keepAwake) { UIApplication.shared.isIdleTimerDisabled = $0 }
        .onChange(of: app.readerPage) { p in
            app.savePosition(p)
        }
        .onChange(of: app.tab) { _ in showControls = false }
        .onChange(of: audio.currentAyahID) { id in
            guard let id, let a = store.ayah(id: id), a.page != app.readerPage, mode == .mushaf else { return }
            withAnimation { app.readerPage = a.page }
        }
    }

    private func pageView(_ p: Int, inSpread: Bool) -> some View {
        MushafPageView(page: p, store: store, highlighted: highlighted, inSpread: inSpread,
                       onTap: { _ in
                           withAnimation(.easeInOut(duration: 0.2)) {
                               if fullScreen { showControls.toggle() } else { fullScreen = true }
                           }
                       },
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
    }

    private var pageBookmark: Bookmark? {
        user.bookmarks.first { $0.page == app.readerPage }
    }

    private func toggleBookmark() {
        if let b = pageBookmark {
            user.removeBookmark(b.id)
            showToast("انشالت العلامة من هذي الصفحة")
        } else if let first = store.ayat(page: app.readerPage).first, let s = store.sura(first.sura) {
            user.addBookmark(ayah: first, title: "\(s.name) — صفحة \(ArabicNumber.string(app.readerPage))")
            showToast("انحفظت الصفحة ✓ تلقاها في الفهرس ← المحفوظات")
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func showToast(_ text: String, seconds: Double = 2.2) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            withAnimation { if toast == text { toast = nil } }
        }
    }

    /// في الآيباد (iOS 18) شريط التبويبات العلوي يغطي أزرار شريط التنقل فلا تستقبل الضغط،
    /// لذلك نعرض الأزرار في صف مستقل تحته.
    private var iPadControls: some View {
        HStack(spacing: 8) {
            Group {
                Button { showGoTo = true } label: { Image(systemName: "arrow.uturn.left.circle").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("انتقال إلى آية أو صفحة")
                Button { withAnimation { fullScreen = true } } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("ملء الشاشة")
            }
            Spacer()
            Text(pageTitle).font(.headline).foregroundColor(.qPrimary)
            Spacer()
            Button { modeRaw = (mode == .mushaf ? ReaderMode.text : .mushaf).rawValue } label: {
                Image(systemName: mode == .mushaf ? "text.alignright" : "book").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(mode == .mushaf ? "القراءة النصية" : "عرض المصحف")
            bookmarkButton
        }
        .font(.title3)
        .buttonStyle(.plain)
        .foregroundColor(.qPrimary)
        .labelStyle(.iconOnly)
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
        .background(Color.qBackground)
    }

    private var bookmarkButton: some View {
        Button { toggleBookmark() } label: {
            Image(systemName: pageBookmark == nil ? "bookmark" : "bookmark.fill")
                .foregroundColor(pageBookmark == nil ? .qPrimary : .qGold)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(pageBookmark == nil ? "إضافة علامة مرجعية للصفحة" : "إزالة العلامة المرجعية للصفحة")
        .accessibilityIdentifier("bookmark-page")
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
                fullScreen = false
            } label: { Image(systemName: mode == .mushaf ? "text.alignright" : "book") }
                .accessibilityLabel(mode == .mushaf ? "القراءة النصية" : "عرض المصحف")
            Button { toggleBookmark() } label: {
                Image(systemName: pageBookmark == nil ? "bookmark" : "bookmark.fill")
                    .foregroundColor(pageBookmark == nil ? nil : .qGold)
            }
            .accessibilityLabel(pageBookmark == nil ? "إضافة علامة مرجعية للصفحة" : "إزالة العلامة المرجعية للصفحة")
            .accessibilityIdentifier("bookmark-page")
        }
    }


    // MARK: قوائم ملء الشاشة (شفافة فوق الصفحة)

    private var pageJuz: Int? { store.ayat(page: app.readerPage).first?.juz }

    private var immersiveControls: some View {
        VStack(spacing: 0) {
            // شريط علوي: السورة · رقم الصفحة · الجزء
            HStack {
                Text(pageTitle).lineLimit(1)
                Spacer()
                Text("صفحة \(ArabicNumber.string(app.readerPage))").monospacedDigit()
                Spacer()
                Text(pageJuz.map { "الجزء \(ArabicNumber.string($0))" } ?? "")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(Color.black.opacity(0.72))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("immersive-top")

            // الوسط يبقى للصفحة: لمسة عليه تخفي القوائم
            Color.clear.contentShape(Rectangle())
                .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { showControls = false } }

            // لوحة الأزرار السفلية
            VStack(spacing: 0) {
                controlRow {
                    controlButton("الفهرس", "list.bullet.rectangle") { app.tab = .index }
                    controlButton("البحث", "magnifyingglass") { app.tab = .search }
                    controlButton("الاستماع", "headphones") { app.tab = .listen }
                }
                Divider().overlay(Color.white.opacity(0.15))
                controlRow {
                    controlButton(pageBookmark == nil ? "حفظ علامة" : "إزالة العلامة",
                                  pageBookmark == nil ? "bookmark" : "bookmark.fill",
                                  tint: pageBookmark == nil ? .white : .qGold, id: "bookmark-page") { toggleBookmark() }
                    controlButton("انتقال", "arrow.uturn.left.circle") { showGoTo = true }
                    controlButton("القراءة النصية", "text.alignright") {
                        modeRaw = ReaderMode.text.rawValue
                        fullScreen = false
                        showControls = false
                    }
                }
                Divider().overlay(Color.white.opacity(0.15))
                controlRow {
                    controlButton(colorScheme == .dark ? "الوضع النهاري" : "الوضع الليلي",
                                  colorScheme == .dark ? "sun.max" : "moon") {
                        themeRaw = (colorScheme == .dark ? ThemeChoice.light : .dark).rawValue
                    }
                    controlButton("المزيد", "ellipsis.circle") { app.tab = .more }
                    controlButton("إخفاء", "chevron.down") { showControls = false }
                }
            }
            .padding(.bottom, 4)
            .background(Color.black.opacity(0.78).ignoresSafeArea(edges: .bottom))
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func controlRow<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 0) { content() }.frame(maxWidth: .infinity)
    }

    private func controlButton(_ title: String, _ icon: String, tint: Color = .white, id: String? = nil,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.title3).foregroundColor(tint)
                Text(title).font(.footnote.weight(.medium)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id ?? title)
    }

}
