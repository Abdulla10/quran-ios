import SwiftUI

/// صفحة من مصحف المدينة النبوية. على الآيفون تملأ الشاشة، وعلى الآيباد تُعرض بنسبة الصفحة الأصلية.
struct MushafPageView: View {
    let page: Int
    let store: QuranStore
    let highlighted: Set<Int>
    var inSpread = false
    var onTap: (Int) -> Void
    var onLongPress: (Int) -> Void

    /// مقاس الصفحة داخل المساحة المتاحة
    static func pageSize(in container: CGSize, inSpread: Bool) -> (size: CGSize, card: Bool) {
        let landscapePhone = container.width > container.height && container.height < 500
        if landscapePhone {
            // آيفون أفقي: الصفحة بعرض الشاشة مع تمرير عمودي
            let w = container.width
            return (CGSize(width: w, height: w / MushafMetrics.pageAspect), false)
        }
        if !inSpread && container.width < 600 {
            return (container, false)
        }
        let h = container.height - 20
        let w = min(container.width - (inSpread ? 10 : 40), h * MushafMetrics.pageAspect)
        return (CGSize(width: w, height: h), true)
    }

    private var footer: PageFooter {
        let first = store.lines(page: page).first { $0.kind == .text }?.firstAyahID.flatMap { store.ayah(id: $0) }
        return PageFooter(juz: first.map { "الجزء \(ArabicNumber.string($0.juz))" } ?? "",
                          suraName: store.suras(onPage: page).map(\.name).joined(separator: " · "),
                          pageNumber: ArabicNumber.string(page))
    }

    var body: some View {
        GeometryReader { geo in
            let fit = Self.pageSize(in: geo.size, inSpread: inSpread)
            let size = fit.size
            let card = fit.card
            let canvas = MushafCanvas(page: page, lines: store.lines(page: page), footer: footer, size: size,
                                      highlighted: highlighted, onTap: onTap, onLongPress: onLongPress)
                .frame(width: size.width, height: size.height)
                .background(
                    RoundedRectangle(cornerRadius: card ? 10 : 0, style: .continuous)
                        .fill(Color.qPageSurface)
                        .shadow(color: .black.opacity(card ? 0.16 : 0), radius: 10, y: 3)
                )
            Group {
                if size.height > geo.size.height + 1 {
                    ScrollView(.vertical, showsIndicators: false) { canvas }
                } else {
                    canvas.position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }
        }
        .background(Color.qBackground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mushaf-page-\(page)")
    }
}
