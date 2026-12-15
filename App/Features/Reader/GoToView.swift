import SwiftUI

struct GoToView: View {
    let store: QuranStore
    var onGo: (_ page: Int, _ ayahID: Int?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sura = 1
    @State private var aya = 1
    @State private var page = 1

    var body: some View {
        NavigationStack {
            Form {
                Section("الانتقال إلى آية") {
                    Picker("السورة", selection: $sura) {
                        ForEach(store.suras) { s in Text("\(ArabicNumber.string(s.id)). \(s.name)").tag(s.id) }
                    }
                    .onChange(of: sura) { _ in aya = 1 }
                    Stepper("الآية: \(ArabicNumber.string(aya))", value: $aya, in: 1...(store.sura(sura)?.ayahCount ?? 1))
                    Button("انتقال إلى الآية") {
                        if let a = store.ayah(sura: sura, aya: aya) { onGo(a.page, a.id) }
                    }
                    .accessibilityIdentifier("goto-ayah")
                }
                Section("الانتقال إلى صفحة") {
                    Stepper("الصفحة: \(ArabicNumber.string(page))", value: $page, in: 1...QuranStore.pageCount)
                    Button("انتقال إلى الصفحة") { onGo(page, nil) }
                }
            }
            .navigationTitle("انتقال")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
        }
    }
}
