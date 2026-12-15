import SwiftUI

struct SearchView: View {
    @EnvironmentObject var app: AppState
    let store: QuranStore
    @State private var query = ""
    @State private var results: [Ayah] = []
    @State private var total = 0
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                if !query.isEmpty {
                    Section {
                        Text(total > results.count
                             ? "\(ArabicNumber.string(total)) نتيجة (يُعرض أول \(ArabicNumber.string(results.count)))"
                             : "\(ArabicNumber.string(total)) نتيجة")
                            .font(.footnote).foregroundColor(.qSecondary)
                    }
                }
                ForEach(results) { a in
                    Button { app.open(ayah: a) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(a.text).font(QuranFont.swiftUI(22)).foregroundColor(.qText).lineSpacing(6)
                            Text("\(store.sura(a.sura)?.name ?? "") — الآية \(ArabicNumber.string(a.aya)) — صفحة \(ArabicNumber.string(a.page))")
                                .font(.caption).foregroundColor(.qSecondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.qBackground)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "ابحث بكلمة أو جزء من آية")
            .onChange(of: query) { q in
                searchTask?.cancel()
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled else { return }
                    let found = await Task.detached { (store.search(q), store.searchCount(q)) }.value
                    guard !Task.isCancelled else { return }
                    results = found.0
                    total = found.1
                }
            }
            .overlay {
                if query.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").font(.largeTitle).foregroundColor(.qGold)
                        Text("البحث يتجاهل التشكيل وأشكال الهمزة.\nبعض الكلمات مكتوبة بالرسم العثماني، مثل «الصلوة».")
                            .multilineTextAlignment(.center).font(.footnote).foregroundColor(.qSecondary)
                    }
                    .padding()
                }
            }
            .navigationTitle("البحث")
        }
    }
}
