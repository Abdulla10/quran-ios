import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var audio: AudioPlayer
    @AppStorage(SettingsKey.theme) private var theme = ThemeChoice.system.rawValue
    @State private var splashDone = false

    var body: some View {
        ZStack {
            content
            if !splashDone || app.outcome == nil {
                SplashView().transition(.opacity).zIndex(1)
            }
        }
        .preferredColorScheme(ThemeChoice(rawValue: theme)?.scheme)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar_AE@numbers=arab"))
        .tint(.qPrimary)
        .task {
            async let boot: Void = app.boot()
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await boot
            withAnimation(.easeInOut(duration: 0.4)) { splashDone = true }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch app.outcome {
        case .verified(let manifest, _, let store):
            if let user = app.userStore {
                MainTabs(store: store, user: user, manifest: manifest)
            } else {
                ErrorScreen(title: "تعذر فتح بيانات المستخدم", message: app.userStoreError ?? "")
            }
        case .failed(let msg, _):
            NavigationStack {
                VStack(spacing: 16) {
                    ErrorScreen(title: "تم إيقاف عرض النص القرآني", message: msg)
                    NavigationLink("عرض تقرير التدقيق") { IntegrityReportView() }
                }
            }
        case .none:
            Color.qBackground.ignoresSafeArea()
        }
    }
}

struct MainTabs: View {
    @EnvironmentObject var app: AppState
    let store: QuranStore
    @ObservedObject var user: UserStore
    let manifest: QuranManifest

    var body: some View {
        TabView(selection: $app.tab) {
            ReaderView(store: store, user: user)
                .tabItem { Label("المصحف", systemImage: "book.closed.fill") }
                .tag(AppTab.mushaf)
            IndexView(store: store, user: user)
                .tabItem { Label("الفهرس", systemImage: "list.bullet.rectangle") }
                .tag(AppTab.index)
            SearchView(store: store)
                .tabItem { Label("البحث", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            ListenView(store: store)
                .tabItem { Label("الاستماع", systemImage: "headphones") }
                .tag(AppTab.listen)
            MoreView(store: store, user: user)
                .tabItem { Label("المزيد", systemImage: "square.grid.2x2.fill") }
                .tag(AppTab.more)
        }
    }
}

struct PreviewBanner: View {
    var body: some View {
        Label("نسخة معاينة: لم يُعتمد النص بعد المراجعة البشرية", systemImage: "exclamationmark.triangle.fill")
            .font(.caption2)
            .foregroundColor(Color(UIColor(hex: 0x1C1600)))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .background(Color.qGold, ignoresSafeAreaEdges: [])
            .accessibilityElement(children: .combine)
    }
}

struct ErrorScreen: View {
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.shield.fill").font(.system(size: 54)).foregroundColor(.red)
            Text(title).font(.title3.bold())
            Text(message).multilineTextAlignment(.center).foregroundColor(.qSecondary)
        }
        .padding(30)
    }
}

struct MoreView: View {
    let store: QuranStore
    @ObservedObject var user: UserStore

    private struct Tile: Identifiable { let id: String; let icon: String; let dest: AnyView }

    var body: some View {
        let tiles: [Tile] = [
            Tile(id: "الأذكار والأدعية", icon: "sun.and.horizon", dest: AnyView(AdhkarListView(store: store))),
            Tile(id: "السبحة", icon: "circle.hexagongrid", dest: AnyView(TasbihView(user: user))),
            Tile(id: "مواقيت الصلاة", icon: "clock", dest: AnyView(PrayerTimesView())),
            Tile(id: "القبلة", icon: "location.north.line", dest: AnyView(QiblaView())),
            Tile(id: "التقويم الهجري", icon: "moon.stars", dest: AnyView(HijriCalendarView())),
            Tile(id: "الورد والإحصائيات", icon: "chart.bar.xaxis", dest: AnyView(ProgressDashboardView(user: user))),
            Tile(id: "الحفظ والمراجعة", icon: "brain.head.profile", dest: AnyView(HifzView(store: store, user: user))),
            Tile(id: "الإعدادات", icon: "gearshape", dest: AnyView(SettingsView())),
        ]
        return NavigationStack {
            ScrollView {
                ZStack(alignment: .bottom) {
                    GeometricPattern(color: .qGold.opacity(0.35)).frame(height: 120).clipped()
                    Text("القرآن الكريم").font(QuranFont.swiftUI(34)).foregroundColor(.qIvory).padding(.bottom, 22)
                }
                .frame(maxWidth: .infinity)
                .background(LinearGradient(colors: [.qEmerald, .qNight], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(tiles) { t in
                        NavigationLink { t.dest } label: {
                            VStack(spacing: 10) {
                                Image(systemName: t.icon).font(.title).foregroundColor(.qGold)
                                Text(t.id).font(.subheadline.weight(.semibold)).foregroundColor(.qText)
                            }
                            .frame(maxWidth: .infinity, minHeight: 90)
                            .qCard()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("more-\(t.icon)")
                    }
                }
                .padding()
            }
            .background(Color.qBackground)
            .navigationTitle("المزيد")
        }
    }
}

struct SplashView: View {
    @State private var spin = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [.qEmerald, .qNight], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            GeometricPattern(color: .qGold.opacity(0.18)).ignoresSafeArea()
            VStack(spacing: 22) {
                ZStack {
                    EightPointStar().stroke(Color.qGold, lineWidth: 2).frame(width: 120, height: 120)
                        .rotationEffect(.degrees(spin ? 45 : 0))
                    EightPointStar().fill(Color.qGold.opacity(0.9)).frame(width: 56, height: 56)
                }
                Text("القرآن الكريم").font(.system(size: 34, weight: .bold, design: .serif)).foregroundColor(.qIvory)
                Text("رواية حفص عن عاصم • مصحف المدينة النبوية").font(.footnote).foregroundColor(.qGold)
            }
        }
        .onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { spin = true } }
        .accessibilityIdentifier("splash")
    }
}
