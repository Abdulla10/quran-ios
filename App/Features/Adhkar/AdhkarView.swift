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

struct DhikrCategoryView: View {
    let category: DhikrCategory
    let store: QuranStore
    @State private var counts: [String: Int] = [:]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(category.items) { item in card(item) }
            }
            .padding()
        }
        .background(Color.qBackground)
        .navigationTitle(category.title)
    }

    private func card(_ item: DhikrItem) -> some View {
        let done = counts[item.id, default: 0]
        let finished = done >= item.count
        return VStack(alignment: .leading, spacing: 10) {
            if let r = item.quran {
                if r.from == 1, let s = store.sura(r.sura), s.hasBasmala {
                    Text(store.basmala).font(QuranFont.swiftUI(22)).frame(maxWidth: .infinity)
                }
                Text(store.ayat(sura: r.sura, from: r.from, to: r.to).map(\.text).joined(separator: " "))
                    .font(QuranFont.swiftUI(24)).lineSpacing(10)
            } else if let t = item.text {
                Text(t).font(.title3).lineSpacing(8)
            }
            HStack {
                if let s = item.source { Text(s).font(.caption).foregroundColor(.qSecondary) }
                Spacer()
                Button {
                    if !finished {
                        counts[item.id] = done + 1
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                } label: {
                    Text(finished ? "✓" : "\(ArabicNumber.string(done)) / \(ArabicNumber.string(item.count))")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Capsule().fill(finished ? Color.qGold : Color.qPrimary))
                        .foregroundColor(.white)
                }
            }
        }
        .foregroundColor(.qText)
        .qCard()
        .opacity(finished ? 0.7 : 1)
    }
}
