import SwiftUI

/// عنصر ذكر: إما آيات مرجعها في النص الرسمي (يُجلب نصها من قاعدة المصحف دون كتابة يدوية)،
/// أو نص مأثور مستورد من ملف adhkar.json موثق المصدر.
struct DhikrItem: Identifiable, Hashable, Codable {
    var id: String { (quran.map { "\($0.sura):\($0.from)-\($0.to)" } ?? "") + (text ?? "") }
    struct QuranRange: Hashable, Codable { let sura: Int; let from: Int; let to: Int }
    let quran: QuranRange?
    let text: String?
    let count: Int
    let source: String?
    /// فضل الذكر وتخريجه (للأذكار المأثورة المستوردة من ملف موثق)
    var virtue: String? = nil
    var reference: String? = nil
    /// ما يُقال قبل الآيات (مثل الاستعاذة) كما في الكتاب
    var prefix: String? = nil
    /// شرح كلمة من حاشية الكتاب
    var gloss: String? = nil
    /// ما يقوله في المساء كما في حاشية الكتاب
    var eveningNote: String? = nil
    /// ملاحظة على العدد (مثل: مرة واحدة عند الكسل)
    var countNote: String? = nil
    /// رقم الذكر في كتاب حصن المسلم
    var sourceNo: Int? = nil
}

struct DhikrCategory: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let items: [DhikrItem]
}

enum AdhkarCatalog {
    private static func q(_ sura: Int, _ from: Int, _ to: Int? = nil, count: Int = 1, note: String) -> DhikrItem {
        DhikrItem(quran: .init(sura: sura, from: from, to: to ?? from), text: nil, count: count, source: note)
    }

    /// الأذكار القرآنية بالمراجع فقط؛ النص يُعرض من المصحف الرسمي
    static let quranic: [DhikrCategory] = [
        DhikrCategory(id: "morning", title: "أذكار الصباح", items: [
            q(2, 255, note: "آية الكرسي"),
            q(112, 1, 4, count: 3, note: "سورة الإخلاص — ثلاث مرات"),
            q(113, 1, 5, count: 3, note: "سورة الفلق — ثلاث مرات"),
            q(114, 1, 6, count: 3, note: "سورة الناس — ثلاث مرات"),
        ]),
        DhikrCategory(id: "evening", title: "أذكار المساء", items: [
            q(2, 255, note: "آية الكرسي"),
            q(2, 285, 286, note: "خواتيم سورة البقرة"),
            q(112, 1, 4, count: 3, note: "سورة الإخلاص — ثلاث مرات"),
            q(113, 1, 5, count: 3, note: "سورة الفلق — ثلاث مرات"),
            q(114, 1, 6, count: 3, note: "سورة الناس — ثلاث مرات"),
        ]),
        DhikrCategory(id: "sleep", title: "أذكار النوم", items: [
            q(2, 255, note: "آية الكرسي"),
            q(2, 285, 286, note: "خواتيم سورة البقرة"),
            q(112, 1, 4, count: 3, note: "سورة الإخلاص"),
            q(113, 1, 5, count: 3, note: "سورة الفلق"),
            q(114, 1, 6, count: 3, note: "سورة الناس"),
            q(67, 1, 30, note: "سورة الملك"),
        ]),
        DhikrCategory(id: "duas", title: "أدعية قرآنية", items: [
            q(1, 1, 7, note: "سورة الفاتحة"),
            q(2, 201, note: "البقرة ٢٠١"),
            q(2, 286, note: "البقرة ٢٨٦"),
            q(3, 8, note: "آل عمران ٨"),
            q(3, 193, 194, note: "آل عمران ١٩٣–١٩٤"),
            q(7, 23, note: "الأعراف ٢٣"),
            q(14, 40, 41, note: "إبراهيم ٤٠–٤١"),
            q(20, 25, 28, note: "طه ٢٥–٢٨"),
            q(25, 74, note: "الفرقان ٧٤"),
            q(59, 10, note: "الحشر ١٠"),
        ]),
    ]

    /// ملف الأذكار المستورد من كتاب حصن المسلم بواسطة tools/adhkar_import.py
    struct ImportedFile: Decodable {
        let source: String
        let corrections: [String]
        let categories: [DhikrCategory]
    }

    static let importedFile: ImportedFile? = {
        guard let url = Bundle.main.url(forResource: "adhkar", withExtension: "json", subdirectory: "QuranData"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ImportedFile.self, from: data)
    }()

    static func imported() -> [DhikrCategory] { importedFile?.categories ?? [] }

    /// الأقسام كما تظهر: أذكار الصباح والمساء من حصن المسلم كاملة، ثم الأقسام القرآنية الباقية
    static var all: [DhikrCategory] {
        let imp = imported()
        let ids = Set(imp.map(\.id))
        return imp + quranic.filter { !ids.contains($0.id) }
    }
}

struct AdhkarListView: View {
    let store: QuranStore

    var body: some View {
        List {
            Section {
                ForEach(AdhkarCatalog.all) { c in
                    NavigationLink {
                        DhikrCategoryView(category: c, store: store)
                    } label: {
                        HStack {
                            Text(c.title).foregroundColor(.qText)
                            Spacer()
                            Text("\(ArabicNumber.string(c.items.count)) ذكر").font(.caption).foregroundColor(.qSecondary)
                        }
                    }
                    .accessibilityIdentifier("adhkar-\(c.id)")
                }
            } footer: {
                if let f = AdhkarCatalog.importedFile {
                    Text("المصدر: \(f.source). الآيات تُعرض من نص المصحف الرسمي.")
                }
            }
        }
        .navigationTitle("الأذكار والأدعية")
    }
}

/// الأذكار صفحة صفحة: كل ذكر في صفحة، تقلب بالسحب، والذكر اللي له عدد
/// تضغط عليه، ولما يكتمل العدد ينتقل تلقائياً للذكر التالي.
struct DhikrCategoryView: View {
    let category: DhikrCategory
    let store: QuranStore
    @EnvironmentObject var audio: AudioPlayer
    @State private var counts: [String: Int] = [:]
    @State private var page = 0
    @AppStorage("favoriteAdhkar") private var favoritesRaw = ""

    private var total: Int { category.items.count }

    var body: some View {
        VStack(spacing: 0) {
            progressLine
            TabView(selection: $page) {
                ForEach(Array(category.items.enumerated()), id: \.offset) { i, item in
                    DhikrPage(item: item, store: store, done: counts[item.id, default: 0]) { count(item, at: i) }
                        .tag(i)
                }
                FinishedPage(title: category.title) {
                    counts = [:]
                    withAnimation { page = 0 }
                }
                .tag(total)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut(duration: 0.35), value: page)
            if page < total { bottomBar(category.items[page], index: page) }
        }
        .background(Color.qBackground.ignoresSafeArea())
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var progressLine: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.qGold.opacity(0.18))
                Rectangle().fill(Color.qGold)
                    .frame(width: g.size.width * CGFloat(min(page + 1, total)) / CGFloat(max(total, 1)))
            }
        }
        .frame(height: 3)
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityHidden(true)
    }

    // MARK: الشريط السفلي: المفضلة، الإعادة، العداد، الاستماع، المشاركة

    private func bottomBar(_ item: DhikrItem, index: Int) -> some View {
        let done = counts[item.id, default: 0]
        let fav = favorites.contains(item.id)
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(ArabicNumber.string(index + 1)) | \(ArabicNumber.string(total))")
                .font(.caption2.monospacedDigit()).foregroundColor(.qSecondary)
                .padding(.horizontal, 22)
                .accessibilityIdentifier("dhikr-page-label")
            HStack(spacing: 4) {
                barButton(fav ? "star.fill" : "star", fav ? "إزالة من المفضلة" : "إضافة للمفضلة", tint: fav ? .qGold : .qText) {
                    toggleFavorite(item)
                }
                if done > 0 {
                    barButton("arrow.counterclockwise", "إعادة العد") { counts[item.id] = 0 }
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
                Spacer()
                counterButton(item, done: done, index: index)
                Spacer()
                if let r = item.quran {
                    let playing = audio.isPlaying && audio.current.map { $0.sura == r.sura && (r.from...r.to).contains($0.aya) } == true
                    barButton(playing ? "pause.fill" : "play.fill", playing ? "إيقاف التلاوة" : "استماع") {
                        if playing { audio.togglePause() } else { audio.play(sura: r.sura, from: r.from, to: r.to, store: store, repeatEach: 1) }
                    }
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
                ShareLink(item: shareText(item)) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.qText).frame(width: 44, height: 44)
                }
                .accessibilityLabel("مشاركة")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.qCard))
            .overlay(Capsule().stroke(Color.qFrame.opacity(0.35), lineWidth: 0.8))
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 8)
    }

    private func counterButton(_ item: DhikrItem, done: Int, index: Int) -> some View {
        let finished = done >= item.count
        return Button { count(item, at: index) } label: {
            ZStack {
                Circle().fill(finished ? Color.qGold : Color.qEmerald)
                Circle().trim(from: 0, to: CGFloat(min(done, item.count)) / CGFloat(max(item.count, 1)))
                    .stroke(Color.qGold, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(2.5)
                if finished {
                    Image(systemName: "checkmark").font(.title3.weight(.bold)).foregroundColor(.qNight)
                } else {
                    Text(ArabicNumber.string(item.count - done))
                        .font(.system(size: 22, weight: .bold)).foregroundColor(.white)
                }
            }
            .frame(width: 58, height: 58)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(finished ? "اكتمل" : "عدّ، متبقي \(item.count - done)")
        .accessibilityIdentifier("dhikr-counter")
    }

    private func barButton(_ icon: String, _ label: String, tint: Color = .qText, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .foregroundColor(tint).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var favorites: Set<String> { Set(favoritesRaw.split(separator: "\n").map(String.init)) }

    private func toggleFavorite(_ item: DhikrItem) {
        var f = favorites
        if f.contains(item.id) { f.remove(item.id) } else { f.insert(item.id) }
        favoritesRaw = f.sorted().joined(separator: "\n")
    }

    private func shareText(_ item: DhikrItem) -> String {
        var parts: [String] = []
        if let r = item.quran {
            parts.append(store.ayat(sura: r.sura, from: r.from, to: r.to).map(\.textWithoutEndMark).joined(separator: " "))
            parts.append("«\(store.sura(r.sura)?.name ?? "")»")
        } else if let t = item.text { parts.append(t) }
        if let v = item.virtue { parts.append(v) }
        return parts.joined(separator: "\n")
    }

    private func count(_ item: DhikrItem, at i: Int) {
        let done = counts[item.id, default: 0]
        guard done < item.count else { advance(from: i); return }
        counts[item.id] = done + 1
        if done + 1 >= item.count {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { advance(from: i) }
        } else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func advance(from i: Int) {
        guard page == i else { return }   // المستخدم انتقل بنفسه
        withAnimation { page = min(i + 1, total) }
    }
}

/// عدد المرات بالكلمات كما يُكتب في كتب الأذكار
enum TimesWord {
    static func text(_ n: Int) -> String {
        switch n {
        case 1: return "مرة واحدة"
        case 2: return "مرتان"
        case 3: return "ثلاث مرات"
        case 4: return "أربع مرات"
        case 7: return "سبع مرات"
        case 10: return "عشر مرات"
        case 33: return "ثلاث وثلاثون مرة"
        case 100: return "مائة مرة"
        default: return "\(ArabicNumber.string(n)) مرات"
        }
    }
}

private struct DhikrPage: View {
    let item: DhikrItem
    let store: QuranStore
    let done: Int
    let onTap: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let p = item.prefix {
                    Text(p).font(.headline).foregroundColor(.qSecondary)
                }
                if let r = item.quran {
                    if r.from == 1, let s = store.sura(r.sura), s.hasBasmala {
                        Text(store.basmala)
                            .font(QuranFont.swiftUI(22))
                            .foregroundColor(.qGoldText)
                    }
                    Text(store.ayat(sura: r.sura, from: r.from, to: r.to).map(\.text).joined(separator: " "))
                        .font(QuranFont.swiftUI(25))
                        .lineSpacing(16)
                        .foregroundColor(.qText)
                        .multilineTextAlignment(.leading)
                    Text("«\(store.sura(r.sura)?.name ?? "")»")
                        .font(.headline).foregroundColor(.qGoldText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                } else if let t = item.text {
                    Text(t).font(.system(size: 22)).lineSpacing(10).foregroundColor(.qText)
                }
                if let g = item.gloss {
                    Text(g).font(.footnote).foregroundColor(.qSecondary)
                }
                if let e = item.eveningNote {
                    Text(e).font(.subheadline).foregroundColor(.qPrimary)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.qPrimary.opacity(0.08)))
                }
                if let v = item.virtue {
                    Text(v).font(.body).lineSpacing(6).foregroundColor(.qGoldText)
                }
                if let ref = item.reference {
                    Text(ref).font(.caption).foregroundColor(.qSecondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                Divider()
                Text(TimesWord.text(item.count) + (item.countNote.map { " — \($0)" } ?? ""))
                    .font(.subheadline.weight(.semibold)).foregroundColor(.qSecondary)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 30)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }
}

private struct FinishedPage: View {
    let title: String
    let restart: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle().fill(Color.qEmerald)
                EightPointStar().stroke(Color.qGold, lineWidth: 2).padding(22)
                Image(systemName: "checkmark").font(.system(size: 40, weight: .bold)).foregroundColor(.qGold)
            }
            .frame(width: 130, height: 130)
            .accessibilityHidden(true)
            Text("أتممت \(title)").font(.title2.weight(.bold)).foregroundColor(.qText)
            Text("تقبّل الله منك").font(.headline).foregroundColor(.qGoldText)
            HStack(spacing: 12) {
                Button("من البداية", action: restart)
                    .buttonStyle(.bordered).tint(.qPrimary)
                Button("رجوع") { dismiss() }
                    .buttonStyle(.borderedProminent).tint(.qPrimary)
                    .accessibilityIdentifier("dhikr-done")
            }
            .controlSize(.large)
            Spacer()
        }
        .padding()
    }
}
