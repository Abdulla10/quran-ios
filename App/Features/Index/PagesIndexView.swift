import SwiftUI

/// صفحة من فهرس الصفحات: رقم الصفحة، والسورة، والجزء
struct PageEntry: Identifiable {
    let id: Int          // رقم الصفحة
    let sura: SuraInfo
    let juz: Int
}

extension QuranStore {
    /// فهرس الصفحات الـ604: إذا بدأت سورة في الصفحة تُذكر هي، وإلا فالسورة التي تبدأ بها الصفحة
    func pageEntries() -> [PageEntry] {
        var startingSura: [Int: SuraInfo] = [:]
        for s in suras where startingSura[s.startPage] == nil { startingSura[s.startPage] = s }
        return pageStarts().compactMap { first in
            guard let s = startingSura[first.page] ?? sura(first.sura) else { return nil }
            return PageEntry(id: first.page, sura: s, juz: first.juz)
        }
    }
}

/// فهرس الصفحات: كل صفحة من صفحات المصحف الـ604 في سطر، والضغط عليها يفتحها
struct PagesIndexView: View {
    @EnvironmentObject var app: AppState
    let store: QuranStore
    @State private var entries: [PageEntry] = []

    private let side = Color.qNight
    private let rowHeight: CGFloat = 66

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { e in
                            Button { app.open(page: e.id) } label: { row(e) }
                                .buttonStyle(.plain)
                                .id(e.id)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("صفحة \(e.id)، سورة \(e.sura.name) رقم \(e.sura.id)، \(e.sura.revelationName)، الجزء \(e.juz)")
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("page-row-\(e.id)")
                        }
                    }
                }
                .background(side)
                .onAppear {
                    if entries.isEmpty { entries = store.pageEntries() }
                    DispatchQueue.main.async { proxy.scrollTo(app.readerPage, anchor: .center) }
                }
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 0) {
            Text("السورة").frame(width: 56)
            Spacer().frame(maxWidth: .infinity)
            Text("الصفحة").frame(width: 96)
        }
        .font(.caption.weight(.semibold))
        .foregroundColor(.qGold)
        .frame(height: 32)
        .background(side)
    }

    private func row(_ e: PageEntry) -> some View {
        let current = e.id == app.readerPage
        return HStack(spacing: 0) {
            Text(ArabicNumber.string(e.sura.id))
                .font(.title3).foregroundColor(.white)
                .frame(width: 56)
            HStack(spacing: 10) {
                Text(e.sura.name)
                    .font(QuranFont.swiftUI(28))
                    .foregroundColor(Color(red: 0.08, green: 0.08, blue: 0.08))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 6)
                RevelationIcon.cachedImage(meccan: e.sura.isMeccan, size: 50)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(current ? Color(red: 0.95, green: 0.91, blue: 0.78) : Color(red: 0.996, green: 0.984, blue: 0.937))
            VStack(spacing: 2) {
                Text(ArabicNumber.string(e.id))
                    .font(.title3.weight(current ? .bold : .regular))
                    .foregroundColor(current ? .qGold : .white)
                Text("الجزء \(ArabicNumber.string(e.juz))")
                    .font(.caption2).foregroundColor(.white.opacity(0.75))
            }
            .frame(width: 96)
        }
        .frame(height: rowHeight)
        .overlay(Rectangle().fill(Color.gray.opacity(0.45)).frame(height: 0.5), alignment: .bottom)
        .contentShape(Rectangle())
    }
}
