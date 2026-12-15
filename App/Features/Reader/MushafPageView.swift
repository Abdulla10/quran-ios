import SwiftUI

/// صفحة كاملة من مصحف المدينة النبوية (15 سطراً) كما وردت في ملف المجمع.
struct MushafPageView: View {
    let page: Int
    let store: QuranStore
    let highlighted: Set<Int>
    var onTap: (Int) -> Void
    var onLongPress: (Int) -> Void

    private static let referenceSize: CGFloat = 20
    private static let linesPerPage: CGFloat = 15

    /// أكبر حجم خط يجعل أطول سطر يتسع لعرض الصفحة، وألا يتجاوز ارتفاع السطر
    static func fontSize(for lines: [PageLine], width: CGFloat, rowHeight: CGFloat) -> CGFloat {
        let widths = lines.filter { $0.kind == .text }.map { MushafLineUIView.naturalWidth($0.text, fontSize: referenceSize) }
        guard let maxW = widths.max(), maxW > 0 else { return min(rowHeight / 2, 24) }
        let byWidth = referenceSize * width / maxW * 0.985
        let byHeight = rowHeight / 1.75
        return max(10, min(byWidth, byHeight))
    }

    var body: some View {
        GeometryReader { geo in
            let lines = store.lines(page: page)
            let horizontal: CGFloat = geo.size.width > 600 ? 40 : 14
            let width = geo.size.width - horizontal * 2
            let footerHeight: CGFloat = 26
            let rowH = max(18, (geo.size.height - footerHeight - 8) / Self.linesPerPage)
            let fs = Self.fontSize(for: lines, width: width, rowHeight: rowH)
            let firstPages = page <= 2
            VStack(spacing: 0) {
                if firstPages { Spacer(minLength: 0) }
                ForEach(lines) { ln in
                    lineView(ln, fontSize: fs, width: width, firstPages: firstPages)
                        .frame(width: width, height: rowH)
                }
                Spacer(minLength: 0)
                footer
                    .frame(height: footerHeight)
            }
            .padding(.horizontal, horizontal)
            .padding(.top, 4)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.qBackground)
        .accessibilityIdentifier("mushaf-page-\(page)")
    }

    @ViewBuilder
    private func lineView(_ ln: PageLine, fontSize fs: CGFloat, width: CGFloat, firstPages: Bool) -> some View {
        switch ln.kind {
        case .header:
            SuraHeaderFrame(title: ln.text, fontSize: fs * 0.95)
                .padding(.vertical, 2)
        case .basmala:
            MushafLineView(line: ln, fontSize: fs, justify: false, highlighted: [], onTap: { _ in }, onLongPress: { _ in })
        case .text:
            let natural = MushafLineUIView.naturalWidth(ln.text, fontSize: fs)
            MushafLineView(line: ln, fontSize: fs, justify: !firstPages && natural > width * 0.62,
                           highlighted: highlighted, onTap: onTap, onLongPress: onLongPress)
        }
    }

    private var footer: some View {
        let first = store.lines(page: page).first { $0.kind == .text }?.firstAyahID.flatMap { store.ayah(id: $0) }
        return HStack {
            if let a = first {
                Text("الجزء \(ArabicNumber.string(a.juz))")
            }
            Spacer()
            Text(ArabicNumber.string(page))
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .overlay(Capsule().stroke(Color.qGold, lineWidth: 0.8))
            Spacer()
            if let a = first, let s = store.sura(a.sura) {
                Text(s.name)
            }
        }
        .font(.caption)
        .foregroundColor(.qSecondary)
    }
}
