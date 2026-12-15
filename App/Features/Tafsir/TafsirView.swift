import SwiftUI

/// التفسير من ملف رسمي مستورد (tafsir.sqlite) عبر tools/tafsir_import.py.
/// لا يُعرض أي تفسير ما لم يُستورد من مصدر موثوق ومرخص.
final class TafsirStore {
    static let shared = TafsirStore()
    let name: String?
    private let db: SQLiteDatabase?

    init() {
        if let url = Bundle.main.url(forResource: "tafsir", withExtension: "sqlite", subdirectory: "QuranData"),
           let d = try? SQLiteDatabase(path: url.path, readOnly: true) {
            db = d
            name = try? d.query("SELECT value FROM meta WHERE key='name'") { $0.text(0) }.first
        } else {
            db = nil
            name = nil
        }
    }

    var isAvailable: Bool { db != nil }

    func text(sura: Int, aya: Int) -> String? {
        try? db?.query("SELECT text FROM tafsir WHERE sura=? AND aya=?", [.int(sura), .int(aya)]) { $0.text(0) }.first
    }
}

struct TafsirView: View {
    let ayah: Ayah
    let reference: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(ayah.text).font(QuranFont.swiftUI(24)).foregroundColor(.qText).lineSpacing(8).qCard()
                    if let t = TafsirStore.shared.text(sura: ayah.sura, aya: ayah.aya) {
                        if let n = TafsirStore.shared.name { SectionTitle(text: n) }
                        Text(t).font(.body).foregroundColor(.qText).lineSpacing(6).textSelection(.enabled)
                    } else {
                        Label("لم يُستورد ملف تفسير في هذا الإصدار. أضف ملف التفسير الرسمي (مثل التفسير الميسر الصادر عن مجمع الملك فهد) ثم أعد البناء.",
                              systemImage: "info.circle")
                            .foregroundColor(.qSecondary)
                    }
                }
                .padding()
            }
            .background(Color.qBackground)
            .navigationTitle(reference)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
        }
    }
}
