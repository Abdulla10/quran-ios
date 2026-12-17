import SwiftUI

struct IndexView: View {
    @EnvironmentObject var app: AppState
    let store: QuranStore
    @ObservedObject var user: UserStore
    @State private var section = 0
    @State private var query = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $section) {
                    Text("السور").tag(0)
                    Text("الصفحات").tag(4)
                    Text("الأجزاء").tag(1)
                    Text("الأحزاب").tag(2)
                    Text("المحفوظات").tag(3)
                }
                .pickerStyle(.segmented)
                .padding()
                switch section {
                case 0: suras
                case 1: juz
                case 2: ahzab
                case 4: PagesIndexView(store: store)
                default: saved
                }
            }
            .background(Color.qBackground)
            .navigationTitle("الفهرس")
        }
    }

    private var suras: some View {
        let q = SearchNormalizer.normalize(query)
        let list = q.isEmpty ? store.suras : store.suras.filter { SearchNormalizer.normalize($0.name).contains(q) || "\($0.id)" == query }
        return ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(list) { s in
                    Button { app.open(page: s.startPage, highlight: store.ayah(sura: s.id, aya: 1)?.id) } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                EightPointStar().stroke(Color.qGold, lineWidth: 1.2).frame(width: 40, height: 40)
                                Text(ArabicNumber.string(s.id)).font(.footnote.weight(.bold)).foregroundColor(.qPrimary)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.name).font(QuranFont.swiftUI(22)).foregroundColor(.qText)
                                Text("\(s.revelationName) · \(ArabicNumber.string(s.ayahCount)) آية").font(.caption).foregroundColor(.qSecondary)
                            }
                            Spacer()
                            RevelationIcon(meccan: s.isMeccan, size: 30)
                            Text("ص \(ArabicNumber.string(s.startPage))").font(.caption).foregroundColor(.qSecondary)
                        }
                        .qCard()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sura-\(s.id)")
                }
            }
            .padding(.horizontal)
        }
        .searchable(text: $query, prompt: "اسم السورة أو رقمها")
    }

    private var juz: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(store.juzList()) { j in
                    Button { app.open(page: j.start.page, highlight: j.start.id) } label: {
                        VStack(spacing: 6) {
                            Text("الجزء \(ArabicNumber.string(j.id))").font(.headline).foregroundColor(.qPrimary)
                            Text("\(store.sura(j.start.sura)?.name ?? "") \(ArabicNumber.string(j.start.aya))")
                                .font(.subheadline).foregroundColor(.qText)
                            Text("صفحة \(ArabicNumber.string(j.start.page))").font(.caption).foregroundColor(.qSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .qCard()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder
    private var ahzab: some View {
        if store.quartersComplete { fullAhzab } else { markedQuarters }
    }

    /// الأحزاب الستون بأرباعها الـ240 (بعد التحقق المتقاطع مع علامات ۞ الرسمية)
    private var fullAhzab: some View {
        let quarters = store.quarterStarts()
        let names = ["", "ربع الحزب", "نصف الحزب", "ثلاثة أرباع الحزب"]
        return List {
            ForEach(0..<(quarters.count / 4), id: \.self) { h in
                Section("الحزب \(ArabicNumber.string(h + 1)) — الجزء \(ArabicNumber.string(h / 2 + 1))") {
                    ForEach(0..<4, id: \.self) { k in
                        let a = quarters[h * 4 + k]
                        Button { app.open(ayah: a) } label: {
                            HStack {
                                Text(k == 0 ? "بداية الحزب" : names[k]).foregroundColor(.qGoldText).frame(width: 120, alignment: .leading)
                                Text("\(store.sura(a.sura)?.name ?? "") \(ArabicNumber.string(a.aya))").foregroundColor(.qText)
                                Spacer()
                                Text("ص \(ArabicNumber.string(a.page))").font(.caption).foregroundColor(.qSecondary)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    /// أرباع الأحزاب كما تظهر علاماتها ۞ في النص الرسمي، مجمّعة حسب الجزء
    private var markedQuarters: some View {
        let marks = store.rubMarks()
        let grouped = Dictionary(grouping: marks, by: \.juz)
        return List {
            if !store.quartersComplete {
                Section {
                    Text("تظهر هنا مواضع علامات أرباع الأحزاب ۞ كما وردت في ملف المجمع. الأرباع التي تبدأ مع بدايات السور لا تحمل علامة في النص، ولذلك لا يُعرض ترقيم كامل للأحزاب الستين حتى يُستورد جدول الأرباع الرسمي.")
                        .font(.footnote).foregroundColor(.qSecondary)
                }
            }
            ForEach(grouped.keys.sorted(), id: \.self) { j in
                Section("الجزء \(ArabicNumber.string(j))") {
                    ForEach(grouped[j] ?? []) { a in
                        Button { app.open(ayah: a) } label: {
                            HStack {
                                Text("۞").foregroundColor(.qGoldText)
                                Text("\(store.sura(a.sura)?.name ?? "") \(ArabicNumber.string(a.aya))").foregroundColor(.qText)
                                Spacer()
                                Text("ص \(ArabicNumber.string(a.page))").font(.caption).foregroundColor(.qSecondary)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var saved: some View {
        List {
            Section("العلامات المرجعية") {
                if user.bookmarks.isEmpty { Text("لا توجد علامات بعد").foregroundColor(.qSecondary) }
                ForEach(user.bookmarks) { b in
                    Button { app.open(page: b.page, highlight: b.ayahID) } label: {
                        VStack(alignment: .leading) {
                            Text(b.title).foregroundColor(.qText)
                            Text(b.created, style: .date).font(.caption).foregroundColor(.qSecondary)
                        }
                    }
                }
                .onDelete { idx in idx.map { user.bookmarks[$0].id }.forEach(user.removeBookmark) }
            }
            Section("المفضلة") {
                let favs = user.favorites.keys.sorted().compactMap { store.ayah(id: $0) }
                if favs.isEmpty { Text("لا توجد آيات في المفضلة").foregroundColor(.qSecondary) }
                ForEach(favs) { a in
                    Button { app.open(ayah: a) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(a.text).font(QuranFont.swiftUI(20)).foregroundColor(.qText).lineLimit(2)
                            Text("\(store.sura(a.sura)?.name ?? "") \(ArabicNumber.string(a.aya))").font(.caption).foregroundColor(.qSecondary)
                        }
                    }
                }
                .onDelete { idx in idx.map { favs[$0].id }.forEach(user.toggleFavorite) }
            }
        }
        .scrollContentBackground(.hidden)
    }
}
