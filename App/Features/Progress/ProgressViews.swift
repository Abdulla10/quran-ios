import SwiftUI

/// خطة الحفظ ونظام مراجعة المحفوظ بالتكرار المتباعد
struct HifzView: View {
    let store: QuranStore
    @ObservedObject var user: UserStore
    @State private var sura = 1
    @State private var from = 1
    @State private var to = 1
    @State private var reviewing: HifzItem?

    var body: some View {
        let _ = user.revision
        let now = Date()
        let due = user.hifz.filter { $0.due <= now }
        let later = user.hifz.filter { $0.due > now }
        List {
            Section("إضافة محفوظ جديد") {
                Picker("السورة", selection: $sura) {
                    ForEach(store.suras) { Text("\(ArabicNumber.string($0.id)). \($0.name)").tag($0.id) }
                }
                .onChange(of: sura) { _ in from = 1; to = min(5, store.sura(sura)?.ayahCount ?? 1) }
                Stepper("من الآية \(ArabicNumber.string(from))", value: $from, in: 1...(store.sura(sura)?.ayahCount ?? 1))
                Stepper("إلى الآية \(ArabicNumber.string(to))", value: $to, in: from...(store.sura(sura)?.ayahCount ?? 1))
                Button("إضافة إلى خطة الحفظ") { user.addHifz(sura: sura, from: from, to: max(from, to)) }
            }
            Section("مستحق للمراجعة الآن (\(ArabicNumber.string(due.count)))") {
                if due.isEmpty { Text("لا توجد مراجعات مستحقة").foregroundColor(.qSecondary) }
                ForEach(due) { item in
                    Button { reviewing = item } label: { row(item) }
                }
            }
            Section("المراجعات القادمة") {
                ForEach(later) { item in row(item) }
                    .onDelete { idx in idx.map { later[$0].id }.forEach(user.removeHifz) }
            }
        }
        .navigationTitle("الحفظ والمراجعة")
        .sheet(item: $reviewing) { item in
            HifzReviewSheet(item: item, store: store) { grade in
                user.review(item, grade: grade)
                reviewing = nil
            }
        }
    }

    private func row(_ item: HifzItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(store.sura(item.sura)?.name ?? "") \(ArabicNumber.string(item.fromAya))–\(ArabicNumber.string(item.toAya))")
                .foregroundColor(.qText)
            Text("المراجعة: \(item.due.formatted(date: .abbreviated, time: .omitted)) • مرات المراجعة: \(ArabicNumber.string(item.reps))")
                .font(.caption).foregroundColor(.qSecondary)
        }
    }
}

struct HifzReviewSheet: View {
    let item: HifzItem
    let store: QuranStore
    var onGrade: (ReviewGrade) -> Void
    @State private var revealed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text("سمّع من حفظك ثم اكشف النص للتحقق").foregroundColor(.qSecondary)
                    if revealed {
                        Text(store.ayat(sura: item.sura, from: item.fromAya, to: item.toAya).map(\.text).joined(separator: " "))
                            .font(QuranFont.swiftUI(26)).lineSpacing(10).qCard()
                        HStack {
                            ForEach(ReviewGrade.allCases) { g in
                                Button(g.title) { onGrade(g) }.buttonStyle(.borderedProminent)
                                    .tint(g == .again ? Color.red : (g == .hard ? Color.orange : Color.qPrimary))
                            }
                        }
                    } else {
                        if let first = store.ayah(sura: item.sura, aya: item.fromAya) {
                            Text("البداية: \(first.text.split(separator: " ").prefix(3).joined(separator: " "))…")
                                .font(QuranFont.swiftUI(24))
                        }
                        Button("إظهار النص") { revealed = true }.buttonStyle(.borderedProminent).tint(.qPrimary)
                    }
                }
                .padding()
            }
            .navigationTitle("\(store.sura(item.sura)?.name ?? "") \(ArabicNumber.string(item.fromAya))–\(ArabicNumber.string(item.toAya))")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
