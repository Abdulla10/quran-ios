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

    /// أذكار وأدعية مأثورة من ملف موثق (يُضاف إلى App/Resources/QuranData/adhkar.json بعد مراجعته)
    static func imported() -> [DhikrCategory] {
        guard let url = Bundle.main.url(forResource: "adhkar", withExtension: "json", subdirectory: "QuranData"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([DhikrCategory].self, from: data)) ?? []
    }
}

struct AdhkarListView: View {
    let store: QuranStore
    private let imported = AdhkarCatalog.imported()

    var body: some View {
        List {
            Section("من القرآن الكريم") {
                ForEach(AdhkarCatalog.quranic) { c in
                    NavigationLink(c.title) { DhikrCategoryView(category: c, store: store) }
                }
            }
            Section {
                if imported.isEmpty {
                    Text("الأذكار والأدعية المأثورة من السنة تُضاف من ملف موثق المصدر (مثل حصن المسلم) بعد مراجعته، ولا تُكتب يدوياً داخل التطبيق.")
                        .font(.footnote).foregroundColor(.qSecondary)
                }
                ForEach(imported) { c in
                    NavigationLink(c.title) { DhikrCategoryView(category: c, store: store) }
                }
            } header: { Text("من السنة النبوية") }
        }
        .navigationTitle("الأذكار والأدعية")
    }
}

/// الأذكار صفحة صفحة: كل ذكر في صفحة، تقلب بالسحب، والذكر اللي له عدد
/// تضغط عليه، ولما يكتمل العدد ينتقل تلقائياً للذكر التالي.
struct DhikrCategoryView: View {
    let category: DhikrCategory
    let store: QuranStore
    @State private var counts: [String: Int] = [:]
    @State private var page = 0

    private var total: Int { category.items.count }

    var body: some View {
        VStack(spacing: 0) {
            header
            TabView(selection: $page) {
                ForEach(Array(category.items.enumerated()), id: \.offset) { i, item in
                    DhikrPage(item: item, store: store, done: counts[item.id, default: 0]) {
                        count(item, at: i)
                    }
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
        }
        .background(Color.qBackground.ignoresSafeArea())
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack {
                Text(page < total ? "\(ArabicNumber.string(page + 1)) من \(ArabicNumber.string(total))" : "تم بحمد الله")
                    .font(.subheadline.weight(.semibold)).foregroundColor(.qSecondary)
                    .accessibilityIdentifier("dhikr-page-label")
                Spacer()
                Text("اسحب للانتقال").font(.caption).foregroundColor(.qSecondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.qGold.opacity(0.2))
                    Capsule().fill(Color.qGold).frame(width: g.size.width * CGFloat(min(page, total)) / CGFloat(max(total, 1)))
                }
            }
            .frame(height: 5)
            .environment(\.layoutDirection, .rightToLeft)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 4)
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

private struct DhikrPage: View {
    let item: DhikrItem
    let store: QuranStore
    let done: Int
    let onTap: () -> Void

    private var finished: Bool { done >= item.count }

    var body: some View {
        VStack(spacing: 14) {
            ScrollView {
                VStack(spacing: 12) {
                    if let s = item.source {
                        Text(s).font(.headline).foregroundColor(.qGoldText)
                    }
                    VStack(spacing: 10) {
                        if let r = item.quran {
                            if r.from == 1, let s = store.sura(r.sura), s.hasBasmala {
                                Text(store.basmala).font(QuranFont.swiftUI(22)).frame(maxWidth: .infinity)
                            }
                            Text(store.ayat(sura: r.sura, from: r.from, to: r.to).map(\.text).joined(separator: " "))
                                .font(QuranFont.swiftUI(26)).lineSpacing(14)
                                .multilineTextAlignment(.center)
                        } else if let t = item.text {
                            Text(t).font(.title3).lineSpacing(10).multilineTextAlignment(.center)
                        }
                    }
                    .foregroundColor(.qText)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .qCard()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
            .onTapGesture { onTap() }
            counter
                .padding(.bottom, 18)
        }
    }

    private var counter: some View {
        Button(action: onTap) {
            ZStack {
                Circle().fill(finished ? Color.qGold : Color.qEmerald)
                Circle().trim(from: 0, to: CGFloat(min(done, item.count)) / CGFloat(max(item.count, 1)))
                    .stroke(Color.qGold, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(4)
                VStack(spacing: 2) {
                    if finished {
                        Image(systemName: "checkmark").font(.title.weight(.bold))
                    } else if item.count > 1 {
                        Text(ArabicNumber.string(item.count - done)).font(.system(size: 34, weight: .bold))
                        Text("متبقي").font(.caption2)
                    } else {
                        Text("التالي").font(.headline)
                    }
                }
                .foregroundColor(finished ? .qNight : .white)
            }
            .frame(width: 96, height: 96)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(finished ? "اكتمل، الانتقال للتالي" : item.count > 1 ? "عدّ، متبقي \(item.count - done)" : "التالي")
        .accessibilityIdentifier("dhikr-counter")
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
