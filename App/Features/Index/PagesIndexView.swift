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
        (1...604).compactMap { p in
            guard let first = ayat(page: p).first else { return nil }
            let starting = suras.first { $0.startPage == p }
            guard let s = starting ?? sura(first.sura) else { return nil }
            return PageEntry(id: p, sura: s, juz: first.juz)
        }
    }
}

/// رمز مكية/مدنية مرسوم بأشكال بسيطة: الكعبة للمكية، والقبة للمدنية
struct RevelationIcon: View {
    let meccan: Bool
    var size: CGFloat = 34

    var body: some View {
        Group {
            if meccan { kaaba } else { dome }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(meccan ? "سورة مكية" : "سورة مدنية")
    }

    private var kaaba: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: w * 0.06)
                    .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.05)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.78, height: w * 0.74)
                    .offset(y: w * 0.16)
                Rectangle()
                    .fill(Color.qGold)
                    .frame(width: w * 0.78, height: w * 0.08)
                    .offset(y: w * 0.30)
                Rectangle()
                    .fill(Color.qGold.opacity(0.85))
                    .frame(width: w * 0.12, height: w * 0.26)
                    .offset(x: w * 0.18, y: w * 0.60)
            }
            .frame(width: w, height: w)
        }
    }

    private var dome: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .bottom) {
                // القاعدة
                RoundedRectangle(cornerRadius: w * 0.04)
                    .fill(Color(white: 0.88))
                    .overlay(RoundedRectangle(cornerRadius: w * 0.04).stroke(Color(white: 0.6), lineWidth: 0.6))
                    .frame(width: w * 0.78, height: w * 0.26)
                // القبة
                DomeShape()
                    .fill(LinearGradient(colors: [Color(red: 0.30, green: 0.72, blue: 0.36), Color(red: 0.05, green: 0.42, blue: 0.18)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: w * 0.62, height: w * 0.52)
                    .offset(y: -w * 0.25)
                // الهلال/القمة
                Capsule()
                    .fill(Color.qGold)
                    .frame(width: w * 0.05, height: w * 0.16)
                    .offset(y: -w * 0.76)
            }
            .frame(width: w, height: w)
        }
    }
}

private struct DomeShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY),
                   control1: CGPoint(x: r.minX, y: r.midY * 0.9),
                   control2: CGPoint(x: r.midX - r.width * 0.12, y: r.minY + r.height * 0.05))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY),
                   control1: CGPoint(x: r.midX + r.width * 0.12, y: r.minY + r.height * 0.05),
                   control2: CGPoint(x: r.maxX, y: r.midY * 0.9))
        p.closeSubpath()
        return p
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
                                .accessibilityLabel("صفحة \(e.id)، سورة \(e.sura.name)، الجزء \(e.juz)")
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
            Text("الجزء").frame(width: 56)
            Text("السورة").frame(maxWidth: .infinity)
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
            Text(ArabicNumber.string(e.juz))
                .font(.title3).foregroundColor(.white)
                .frame(width: 56)
            HStack(spacing: 10) {
                Text(e.sura.name)
                    .font(QuranFont.swiftUI(28))
                    .foregroundColor(Color(red: 0.08, green: 0.08, blue: 0.08))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 6)
                RevelationIcon(meccan: e.sura.isMeccan, size: 40)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(current ? Color(red: 0.95, green: 0.91, blue: 0.78) : Color(red: 0.996, green: 0.984, blue: 0.937))
            Text(ArabicNumber.string(e.id))
                .font(.title3.weight(current ? .bold : .regular))
                .foregroundColor(current ? .qGold : .white)
                .frame(width: 96)
        }
        .frame(height: rowHeight)
        .overlay(Rectangle().fill(Color.gray.opacity(0.45)).frame(height: 0.5), alignment: .bottom)
        .contentShape(Rectangle())
    }
}
