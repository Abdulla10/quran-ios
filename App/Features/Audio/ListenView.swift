import SwiftUI

// MARK: - شاشة الاستماع

struct ListenView: View {
    @EnvironmentObject var audio: AudioPlayer
    @EnvironmentObject var downloader: AudioDownloader
    @StateObject private var playlists = PlaylistStore()
    let store: QuranStore
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if let s = audio.lastSession, audio.current == nil {
                        ResumeCard(title: audio.describe(s, store: store), reciter: Reciter.find(s.reciterID).name) {
                            audio.resume(store: store)
                        }
                    }
                    ReciterPicker()
                    HStack(spacing: 12) {
                        NavigationLink { PlaylistsView(store: store, playlists: playlists) } label: {
                            QuickLink(title: "قوائم الاستماع", subtitle: "\(ArabicNumber.string(playlists.playlists.count)) قائمة", icon: "music.note.list")
                        }
                        .accessibilityIdentifier("playlists-link")
                        NavigationLink { DownloadsView(store: store) } label: {
                            QuickLink(title: "التنزيلات", subtitle: AudioDownloader.format(downloader.totalBytesAll()), icon: "arrow.down.circle")
                        }
                        .accessibilityIdentifier("downloads-link")
                    }
                    .buttonStyle(.plain)
                    if let e = audio.errorMessage {
                        Label(e, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundColor(.red)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading).qCard()
                    }
                    SectionTitle(text: "السور")
                    VStack(spacing: 0) {
                        ForEach(filtered) { s in
                            SuraListenRow(sura: s, store: store)
                            if s.id != filtered.last?.id { Divider().padding(.leading, 64) }
                        }
                        if filtered.isEmpty {
                            Text("لا توجد سورة بهذا الاسم").foregroundColor(.qSecondary).padding(24)
                        }
                    }
                    .qCard()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(Color.qBackground.ignoresSafeArea())
            .searchable(text: $query, prompt: "ابحث عن سورة")
            .navigationTitle("الاستماع")
        }
    }

    private var filtered: [SuraInfo] {
        let q = SearchNormalizer.normalize(query)
        if q.isEmpty { return store.suras }
        if let n = Int(SearchNormalizer.westernDigits(query)), (1...114).contains(n) { return [store.suras[n - 1]] }
        return store.suras.filter { SearchNormalizer.normalize($0.name).contains(q) }
    }
}

struct ResumeCard: View {
    let title: String
    let reciter: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "play.fill")
                    .font(.title3).foregroundColor(.qEmerald)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color.qGold))
                VStack(alignment: .leading, spacing: 4) {
                    Text("استكمال الاستماع").font(.caption.weight(.semibold)).foregroundColor(.qGold)
                    Text(title).font(.headline).foregroundColor(.white).lineLimit(2)
                    Text(reciter).font(.caption).foregroundColor(.white.opacity(0.8))
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color.qEmerald, Color.qEmerald.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.qGold.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("resume-listening")
    }
}

struct QuickLink: View {
    let title: String
    let subtitle: String
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.title3).foregroundColor(.qPrimary).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundColor(.qText)
                Text(subtitle).font(.caption).foregroundColor(.qSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.left").font(.caption).foregroundColor(.qSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 64)
        .qCard()
    }
}

/// اختيار القارئ: بطاقات أفقية واضحة بدلاً من قائمة منسدلة
struct ReciterPicker: View {
    @EnvironmentObject var audio: AudioPlayer

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "القارئ")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Reciter.all) { r in
                        let selected = r == audio.reciter
                        Button { audio.changeReciter(r) } label: {
                            VStack(spacing: 8) {
                                Text(String(r.name.prefix(1)))
                                    .font(.title2.weight(.bold))
                                    .foregroundColor(selected ? .qEmerald : .white)
                                    .frame(width: 56, height: 56)
                                    .background(Circle().fill(selected ? Color.qGold : Color.qEmerald))
                                    .overlay(Circle().stroke(Color.qGold, lineWidth: selected ? 3 : 0).padding(-4))
                                Text(r.name)
                                    .font(.caption.weight(selected ? .bold : .regular))
                                    .foregroundColor(.qText)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .frame(width: 92, height: 34, alignment: .top)
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(r.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }
}

struct SuraNumberBadge: View {
    let number: Int
    var body: some View {
        ZStack {
            EightPointStar().stroke(Color.qGoldText, lineWidth: 1.2)
            Text(ArabicNumber.string(number)).font(.caption.weight(.bold)).foregroundColor(.qText)
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

struct SuraListenRow: View {
    @EnvironmentObject var audio: AudioPlayer
    @EnvironmentObject var downloader: AudioDownloader
    let sura: SuraInfo
    let store: QuranStore

    var body: some View {
        let k = AudioDownloader.key(audio.reciter, sura.id)
        let downloaded = downloader.downloadedCount(reciter: audio.reciter, sura: sura.id, ayahCount: sura.ayahCount)
        let complete = downloaded == sura.ayahCount
        let isCurrent = audio.current?.sura == sura.id && !(audio.current?.isBasmala ?? false)
        HStack(spacing: 12) {
            SuraNumberBadge(number: sura.id)
            VStack(alignment: .leading, spacing: 3) {
                Text("سورة \(sura.name)").font(.body.weight(.semibold)).foregroundColor(isCurrent ? .qPrimary : .qText)
                Text("\(ArabicNumber.string(sura.ayahCount)) آية\(complete ? " · محمّلة " + AudioDownloader.format(downloader.bytes(reciter: audio.reciter, sura: sura.id)) : "")")
                    .font(.caption).foregroundColor(.qSecondary)
                if let f = downloader.failures[k] { Text(f).font(.caption2).foregroundColor(.red) }
            }
            Spacer(minLength: 4)
            downloadControl(k: k, complete: complete)
            Button {
                if isCurrent { audio.togglePause() } else { audio.play(sura: sura.id, from: 1, to: sura.ayahCount, store: store) }
            } label: {
                Image(systemName: isCurrent && audio.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 30)).foregroundColor(.qPrimary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isCurrent && audio.isPlaying ? "إيقاف مؤقت" : "تشغيل سورة \(sura.name)")
            .accessibilityIdentifier("play-sura-\(sura.id)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isCurrent ? Color.qGold.opacity(0.10) : Color.clear)
    }

    @ViewBuilder
    private func downloadControl(k: String, complete: Bool) -> some View {
        if downloader.isDownloading(reciter: audio.reciter, sura: sura.id) {
            Button { downloader.cancel(reciter: audio.reciter, sura: sura.id) } label: {
                ZStack {
                    Circle().stroke(Color.qSecondary.opacity(0.3), lineWidth: 3)
                    Circle().trim(from: 0, to: downloader.progress[k] ?? 0)
                        .stroke(Color.qPrimary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "stop.fill").font(.system(size: 9)).foregroundColor(.qPrimary)
                }
                .frame(width: 26, height: 26)
                .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("إلغاء التحميل، \(Int((downloader.progress[k] ?? 0) * 100)) بالمئة")
        } else if complete {
            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundColor(.qGoldText)
                .frame(width: 44, height: 44)
                .accessibilityLabel("محمّلة للاستماع دون إنترنت")
        } else {
            Button { downloader.start(reciter: audio.reciter, sura: sura.id, ayahCount: sura.ayahCount) } label: {
                Image(systemName: "arrow.down.circle").font(.title3).foregroundColor(.qPrimary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("تحميل سورة \(sura.name)")
        }
    }
}

// MARK: - المشغل المصغر (يظهر في كل الشاشات)

struct NowPlayingBar: View {
    @EnvironmentObject var audio: AudioPlayer
    let store: QuranStore
    @State private var showFull = false

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                Rectangle().fill(Color.qGold)
                    .frame(width: g.size.width * progress)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 2.5)
            .background(Color.qGold.opacity(0.2))
            HStack(spacing: 6) {
                Button { showFull = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "waveform")
                            .font(.headline).foregroundColor(.qGold)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.qEmerald))
                            .symbolEffectIfAvailable(audio.isPlaying)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(nowTitle).font(.subheadline.weight(.semibold)).foregroundColor(.qText).lineLimit(1)
                            Text(audio.isBuffering ? "جارٍ التحميل…" : audio.reciter.name).font(.caption).foregroundColor(.qSecondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("فتح المشغل: \(nowTitle)")
                .accessibilityIdentifier("mini-player")
                Button { audio.previous() } label: { icon("forward.end.fill") }
                    .accessibilityLabel("الآية السابقة")
                Button { audio.togglePause() } label: { icon(audio.isPlaying ? "pause.fill" : "play.fill", size: 22) }
                    .accessibilityLabel(audio.isPlaying ? "إيقاف مؤقت" : "استئناف")
                    .accessibilityIdentifier("mini-toggle")
                Button { audio.next() } label: { icon("backward.end.fill") }
                    .accessibilityLabel("الآية التالية")
                Button { audio.stop() } label: { icon("xmark", size: 14) }
                    .accessibilityLabel("إيقاف التلاوة")
            }
            .foregroundColor(.qPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(Color.qCard)
        .overlay(Rectangle().fill(Color.qFrame.opacity(0.4)).frame(height: 0.5), alignment: .bottom)
        .sheet(isPresented: $showFull) {
            FullPlayerView(store: store).presentationDragIndicator(.visible)
        }
    }

    private var progress: CGFloat { audio.total > 0 ? CGFloat(audio.position) / CGFloat(audio.total) : 0 }

    private var nowTitle: String {
        guard let c = audio.current else { return "" }
        return c.isBasmala ? "البسملة" : "سورة \(store.sura(c.sura)?.name ?? "") — الآية \(ArabicNumber.string(c.aya))"
    }

    private func icon(_ name: String, size: CGFloat = 17) -> some View {
        Image(systemName: name).font(.system(size: size, weight: .semibold))
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }
}

extension View {
    @ViewBuilder
    func symbolEffectIfAvailable(_ active: Bool) -> some View {
        if #available(iOS 17.0, *) {
            self.symbolEffect(.variableColor.iterative, isActive: active)
        } else {
            self
        }
    }
}

/// يضيف المشغل المصغر أسفل أي شاشة عند وجود تلاوة
struct MiniPlayerInset: ViewModifier {
    @EnvironmentObject var audio: AudioPlayer
    let store: QuranStore
    var hidden = false

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if audio.current != nil && !hidden {
                NowPlayingBar(store: store).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

extension View {
    func miniPlayer(store: QuranStore, hidden: Bool = false) -> some View {
        modifier(MiniPlayerInset(store: store, hidden: hidden))
    }
}

// MARK: - واجهة التشغيل الكاملة

struct FullPlayerView: View {
    @EnvironmentObject var audio: AudioPlayer
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let store: QuranStore
    @State private var scrubbing: Double?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    artwork
                    VStack(spacing: 6) {
                        Text(heading).font(.title2.weight(.bold)).foregroundColor(.qText).multilineTextAlignment(.center)
                        Text(audio.reciter.name).font(.subheadline).foregroundColor(.qSecondary)
                        if audio.total > 0 {
                            Text("الآية \(ArabicNumber.string(audio.position)) من \(ArabicNumber.string(audio.total))")
                                .font(.caption.weight(.semibold)).foregroundColor(.qGoldText)
                                .accessibilityIdentifier("player-position")
                        }
                    }
                    if let id = audio.currentAyahID, let a = store.ayah(id: id) {
                        Text(a.text)
                            .font(QuranFont.swiftUI(24))
                            .foregroundColor(.qText)
                            .multilineTextAlignment(.center)
                            .lineSpacing(14)
                            .padding(16)
                            .frame(maxWidth: .infinity)
                            .qCard()
                            .accessibilityLabel("نص الآية الجارية")
                    }
                    timeline
                    controls
                    if let e = audio.errorMessage {
                        Label(e, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundColor(.red)
                    }
                    options
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(Color.qBackground.ignoresSafeArea())
            .navigationTitle("التلاوة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if let id = audio.currentAyahID, let a = store.ayah(id: id) { app.open(ayah: a); dismiss() }
                    } label: { Label("افتح في المصحف", systemImage: "book") }
                    .disabled(audio.currentAyahID == nil)
                }
            }
        }
    }

    private var heading: String {
        guard let c = audio.current else { return audio.title }
        return c.isBasmala ? "البسملة" : "سورة \(store.sura(c.sura)?.name ?? "")"
    }

    private var artwork: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color.qEmerald, Color.qEmerald.opacity(0.8)], startPoint: .top, endPoint: .bottom))
            GeometricPattern().opacity(0.18).clipShape(Circle())
            EightPointStar().stroke(Color.qGold, lineWidth: 2).padding(26)
            VStack(spacing: 4) {
                Image(systemName: audio.isBuffering ? "hourglass" : "waveform")
                    .font(.system(size: 34, weight: .semibold)).foregroundColor(.qGold)
                    .symbolEffectIfAvailable(audio.isPlaying && !audio.isBuffering)
                if let c = audio.current, !c.isBasmala {
                    Text(ArabicNumber.string(c.aya)).font(.headline).foregroundColor(.white)
                }
            }
        }
        .frame(width: 180, height: 180)
        .overlay(Circle().stroke(Color.qGold, lineWidth: 2))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
        .accessibilityHidden(true)
    }

    private var timeline: some View {
        VStack(spacing: 4) {
            Slider(value: Binding(get: { scrubbing ?? (audio.duration > 0 ? audio.elapsed / audio.duration : 0) },
                                  set: { scrubbing = $0 }),
                   in: 0...1,
                   onEditingChanged: { editing in
                       if !editing, let s = scrubbing { audio.seek(fraction: s); scrubbing = nil }
                   })
                .tint(.qGold)
                .disabled(audio.duration <= 0)
                .accessibilityLabel("موضع التلاوة داخل الآية")
            HStack {
                Text(ArabicNumber.time(audio.elapsed))
                Spacer()
                Text(audio.duration > 0 ? ArabicNumber.time(audio.duration) : "—")
            }
            .font(.caption.monospacedDigit()).foregroundColor(.qSecondary)
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private var controls: some View {
        HStack(spacing: 34) {
            Button { audio.next() } label: { Image(systemName: "backward.end.fill").font(.title) }
                .accessibilityLabel("الآية التالية")
            Button { audio.togglePause() } label: {
                Image(systemName: audio.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 68))
            }
            .accessibilityLabel(audio.isPlaying ? "إيقاف مؤقت" : "استئناف")
            .accessibilityIdentifier("player-toggle")
            Button { audio.previous() } label: { Image(systemName: "forward.end.fill").font(.title) }
                .accessibilityLabel("الآية السابقة")
        }
        .foregroundColor(.qPrimary)
        .environment(\.layoutDirection, .leftToRight)
    }

    private var options: some View {
        VStack(spacing: 0) {
            optionRow(icon: "speedometer", title: "سرعة التلاوة") {
                Menu {
                    ForEach(AudioPlayer.rates, id: \.self) { r in
                        Button { audio.rate = r } label: {
                            if r == audio.rate { Label(rateText(r), systemImage: "checkmark") } else { Text(rateText(r)) }
                        }
                    }
                } label: { pill(rateText(audio.rate)) }
                .accessibilityIdentifier("rate-menu")
            }
            Divider()
            optionRow(icon: "repeat.1", title: "تكرار كل آية") {
                Stepper(value: $audio.repeatCount, in: 1...20) { pill("\(ArabicNumber.string(audio.repeatCount)) مرة") }
                    .fixedSize()
            }
            Divider()
            optionRow(icon: "repeat", title: "تكرار السورة أو المقطع") {
                Menu {
                    Button("بدون تكرار") { audio.rangeRepeat = 1 }
                    ForEach([2, 3, 5, 10], id: \.self) { n in Button("\(ArabicNumber.string(n)) مرات") { audio.rangeRepeat = n } }
                    Button("بلا توقف") { audio.rangeRepeat = 0 }
                } label: {
                    pill(audio.rangeRepeat == 0 ? "بلا توقف" : audio.rangeRepeat == 1 ? "بدون" : "\(ArabicNumber.string(audio.rangeRepeat)) مرات")
                }
            }
            Divider()
            optionRow(icon: "moon.zzz", title: "مؤقت الإيقاف") {
                Menu {
                    Button("إيقاف المؤقت") { audio.setSleepTimer(.off) }
                    ForEach(AudioPlayer.sleepChoices, id: \.self) { m in
                        Button("بعد \(ArabicNumber.string(m)) دقيقة") { audio.setSleepTimer(.minutes(m)) }
                    }
                    Button("عند نهاية السورة") { audio.setSleepTimer(.endOfSura) }
                } label: { pill(sleepText) }
                .accessibilityIdentifier("sleep-menu")
            }
            Divider()
            optionRow(icon: "person.wave.2", title: "القارئ") {
                Menu {
                    ForEach(Reciter.all) { r in
                        Button { audio.changeReciter(r) } label: {
                            if r == audio.reciter { Label(r.name, systemImage: "checkmark") } else { Text(r.name) }
                        }
                    }
                } label: { pill(audio.reciter.name) }
            }
        }
        .qCard()
    }

    private var sleepText: String {
        switch audio.sleepTimer {
        case .off: return "متوقف"
        case .endOfSura: return "نهاية السورة"
        case .minutes: return ArabicNumber.time(audio.sleepRemaining ?? 0)
        }
    }

    private func rateText(_ r: Float) -> String {
        switch r {
        case 0.75: return "٠٫٧٥×"
        case 1.25: return "١٫٢٥×"
        case 1.5: return "١٫٥×"
        default: return "عادية"
        }
    }

    private func optionRow<C: View>(icon: String, title: String, @ViewBuilder trailing: () -> C) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundColor(.qGoldText).frame(width: 26)
            Text(title).foregroundColor(.qText)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
    }

    private func pill(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundColor(.qPrimary).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(Color.qPrimary.opacity(0.1)))
            .frame(minHeight: 44)
    }
}

// MARK: - التنزيلات

struct DownloadsView: View {
    @EnvironmentObject var audio: AudioPlayer
    @EnvironmentObject var downloader: AudioDownloader
    let store: QuranStore
    @State private var reciter: Reciter?
    @State private var confirmDeleteAll = false

    private var r: Reciter { reciter ?? audio.reciter }

    var body: some View {
        let _ = downloader.revision
        let items = downloader.downloadedSuras(reciter: r, store: store)
        List {
            Section {
                Picker("القارئ", selection: Binding(get: { r }, set: { reciter = $0 })) {
                    ForEach(Reciter.all) { Text($0.name).tag($0) }
                }
                LabeledContent("حجم تلاوات هذا القارئ", value: AudioDownloader.format(downloader.totalBytes(reciter: r)))
                LabeledContent("حجم كل التنزيلات", value: AudioDownloader.format(downloader.totalBytesAll()))
            } footer: {
                Text("السور المحمّلة تعمل دون إنترنت. لتحميل سورة اضغط سهم التحميل بجانبها في شاشة الاستماع.")
            }
            if !downloader.activeKeys.isEmpty {
                Section("جارٍ التحميل") {
                    ForEach(downloader.activeKeys, id: \.self) { k in
                        let parts = k.split(separator: "|")
                        let rec = Reciter.find(String(parts.first ?? ""))
                        let sura = Int(parts.last ?? "") ?? 1
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("سورة \(store.sura(sura)?.name ?? "")").foregroundColor(.qText)
                                Text(rec.name).font(.caption).foregroundColor(.qSecondary)
                                ProgressView(value: downloader.progress[k] ?? 0).tint(.qPrimary)
                            }
                            Button("إلغاء", role: .destructive) { downloader.cancel(reciter: rec, sura: sura) }
                                .buttonStyle(.borderless)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                }
            }
            Section("السور المحمّلة (\(ArabicNumber.string(items.count)))") {
                if items.isEmpty {
                    Text("لا توجد سور محمّلة لهذا القارئ بعد").foregroundColor(.qSecondary)
                }
                ForEach(items) { it in
                    HStack {
                        SuraNumberBadge(number: it.sura.id)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("سورة \(it.sura.name)").foregroundColor(.qText)
                            Text(it.count == it.sura.ayahCount ? "كاملة" : "ناقصة: \(ArabicNumber.string(it.count)) من \(ArabicNumber.string(it.sura.ayahCount)) آية")
                                .font(.caption).foregroundColor(it.count == it.sura.ayahCount ? .qSecondary : .orange)
                        }
                        Spacer()
                        Text(AudioDownloader.format(it.bytes)).font(.caption).foregroundColor(.qSecondary)
                    }
                    .swipeActions {
                        Button("حذف", role: .destructive) { downloader.delete(reciter: r, sura: it.sura.id, ayahCount: it.sura.ayahCount) }
                    }
                    .contextMenu {
                        if it.count < it.sura.ayahCount {
                            Button("إكمال التحميل") { downloader.start(reciter: r, sura: it.sura.id, ayahCount: it.sura.ayahCount) }
                        }
                        Button("حذف", role: .destructive) { downloader.delete(reciter: r, sura: it.sura.id, ayahCount: it.sura.ayahCount) }
                    }
                }
            }
            if !items.isEmpty {
                Section {
                    Button("حذف كل تلاوات \(r.name)", role: .destructive) { confirmDeleteAll = true }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.qBackground.ignoresSafeArea())
        .navigationTitle("التنزيلات")
        .confirmationDialog("حذف كل تلاوات \(r.name) المحمّلة؟", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("حذف", role: .destructive) { downloader.deleteAll(reciter: r) }
        } message: {
            Text("ستحتاج إلى الإنترنت للاستماع إليها مرة أخرى.")
        }
    }
}

// MARK: - قوائم الاستماع

struct PlaylistsView: View {
    @EnvironmentObject var audio: AudioPlayer
    let store: QuranStore
    @ObservedObject var playlists: PlaylistStore
    @State private var editing: Playlist?

    var body: some View {
        List {
            if playlists.playlists.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "music.note.list").font(.largeTitle).foregroundColor(.qGoldText)
                    Text("لا توجد قوائم بعد").font(.headline).foregroundColor(.qText)
                    Text("اصنع قائمة من السور التي تحب سماعها متتالية، مثل سور الصباح أو سور الحفظ.")
                        .font(.subheadline).foregroundColor(.qSecondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .listRowBackground(Color.clear)
            }
            ForEach(playlists.playlists) { p in
                HStack(spacing: 12) {
                    Button {
                        audio.play(segments: PlaylistStore.segments(p, store: store), title: p.name, store: store)
                    } label: {
                        Image(systemName: "play.circle.fill").font(.system(size: 30)).foregroundColor(.qPrimary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("تشغيل قائمة \(p.name)")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.name).font(.body.weight(.semibold)).foregroundColor(.qText)
                        Text(p.suras.compactMap { store.sura($0)?.name }.joined(separator: "، "))
                            .font(.caption).foregroundColor(.qSecondary).lineLimit(2)
                    }
                    Spacer()
                    Button { editing = p } label: {
                        Image(systemName: "pencil").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("تعديل قائمة \(p.name)")
                }
                .swipeActions { Button("حذف", role: .destructive) { playlists.delete(p.id) } }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.qBackground.ignoresSafeArea())
        .navigationTitle("قوائم الاستماع")
        .toolbar {
            Button { editing = Playlist(name: "", suras: []) } label: { Label("قائمة جديدة", systemImage: "plus") }
                .accessibilityIdentifier("new-playlist")
        }
        .sheet(item: $editing) { p in
            PlaylistEditor(store: store, playlist: p) { playlists.save($0) }
        }
    }
}

struct PlaylistEditor: View {
    @Environment(\.dismiss) private var dismiss
    let store: QuranStore
    @State var playlist: Playlist
    let onSave: (Playlist) -> Void
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("اسم القائمة", text: $playlist.name)
                        .accessibilityIdentifier("playlist-name")
                }
                if !playlist.suras.isEmpty {
                    Section("ترتيب التشغيل") {
                        ForEach(playlist.suras, id: \.self) { s in
                            Text("\(ArabicNumber.string(s)). سورة \(store.sura(s)?.name ?? "")")
                        }
                        .onMove { playlist.suras.move(fromOffsets: $0, toOffset: $1) }
                        .onDelete { playlist.suras.remove(atOffsets: $0) }
                    }
                }
                Section("اختر السور") {
                    ForEach(filtered) { s in
                        let on = playlist.suras.contains(s.id)
                        Button {
                            if on { playlist.suras.removeAll { $0 == s.id } } else { playlist.suras.append(s.id) }
                        } label: {
                            HStack {
                                Text("\(ArabicNumber.string(s.id)). سورة \(s.name)").foregroundColor(.qText)
                                Spacer()
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(on ? .qPrimary : .qSecondary)
                            }
                        }
                        .accessibilityIdentifier("pick-sura-\(s.id)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .searchable(text: $query, prompt: "ابحث عن سورة")
            .environment(\.editMode, .constant(playlist.suras.count > 1 ? .active : .inactive))
            .navigationTitle(playlist.name.isEmpty ? "قائمة جديدة" : playlist.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") { onSave(playlist); dismiss() }
                        .disabled(playlist.name.trimmingCharacters(in: .whitespaces).isEmpty || playlist.suras.isEmpty)
                        .accessibilityIdentifier("save-playlist")
                }
            }
        }
    }

    private var filtered: [SuraInfo] {
        let q = SearchNormalizer.normalize(query)
        return q.isEmpty ? store.suras : store.suras.filter { SearchNormalizer.normalize($0.name).contains(q) }
    }
}
