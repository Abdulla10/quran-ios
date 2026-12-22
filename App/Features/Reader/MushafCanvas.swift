import CoreText
import SwiftUI
import UIKit

/// يرسم صفحة المصحف كاملة في لوحة واحدة عبر CoreText (لا قص للحركات عند حدود الأسطر)،
/// مع الإطار الزخرفي وعناوين السور والتذييل وتظليل الآيات. النص يُرسم كما هو دون أي تعديل.
final class MushafCanvasView: UIView {
    /// سماكة الحد الإضافي ليلاً نسبةً لحجم الخط (صغيرة حتى لا تتلاصق الحروف والحركات)
    static let nightStrokeEm: CGFloat = 0.022
    var layout: MushafPageLayout? { didSet { rebuildAccessibility(); setNeedsDisplay() } }
    var footer: PageFooter? { didSet { setNeedsDisplay() } }
    var highlighted: Set<Int> = [] { didSet { if oldValue != highlighted { setNeedsDisplay() } } }
    var onTapAyah: ((Int) -> Void)?
    var layoutVersion = -1
    var onLongPressAyah: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:))))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        setNeedsDisplay()
    }

    // MARK: الرسم
    override func draw(_ rect: CGRect) {
        guard let L = layout, let ctx = UIGraphicsGetCurrentContext() else { return }
        let tc = traitCollection
        // التظليل خلف النص فلا يخفي أي حركة
        let gold = Palette.frame.resolvedColor(with: tc)
        let hlFill = Palette.highlight.resolvedColor(with: tc).cgColor
        let hlStroke = gold.withAlphaComponent(0.55).cgColor
        for id in highlighted {
            for r in L.highlightRects(for: id) {
                let p = UIBezierPath(roundedRect: r.insetBy(dx: -2, dy: 0), cornerRadius: min(8, r.height * 0.18)).cgPath
                ctx.addPath(p); ctx.setFillColor(hlFill); ctx.fillPath()
                ctx.addPath(p); ctx.setStrokeColor(hlStroke); ctx.setLineWidth(0.8); ctx.strokePath()
            }
        }
        // الصفحة نفسها (الإطار والنص والتذييل) صورة جاهزة: تُرسم مرة وتُحفظ، والصفحات المجاورة تُجهَّز مسبقاً في الخلفية
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let image = MushafPageCache.image(layout: L, footer: footer, style: tc.userInterfaceStyle, scale: scale)
        image.draw(in: CGRect(origin: .zero, size: L.size))
    }

    /// رسم محتوى الصفحة كاملاً عدا التظليل (آمن خارج الخيط الرئيسي)
    static func renderContent(_ ctx: CGContext, _ L: MushafPageLayout, _ footer: PageFooter?, _ tc: UITraitCollection) {
        let gold = Palette.frame.resolvedColor(with: tc)
        let textColor = Palette.quranText.resolvedColor(with: tc)

        drawPageFrame(tc, ctx, L.frameRect, gold, ornate: L.isOpening)

        for ll in L.lines where ll.line.kind == .header {
            let textWidth = CGFloat(CTLineGetTypographicBounds(ll.ctLine, nil, nil, nil))
            drawSuraHeader(tc, ctx, ll.rowRect.insetBy(dx: 0, dy: ll.rowRect.height * 0.09), gold, textWidth: textWidth)
        }

        ctx.textMatrix = .identity
        ctx.setFillColor(textColor.cgColor)
        // ليلاً: الحروف الرفيعة تبهت على الخلفية الداكنة، فنضيف حداً رفيعاً بلون النص نفسه يثخّن الخط قليلاً
        let night = tc.userInterfaceStyle == .dark
        if night {
            ctx.setTextDrawingMode(.fillStroke)
            ctx.setStrokeColor(textColor.cgColor)
            ctx.setLineJoin(.round)
        }
        for ll in L.lines {
            ctx.saveGState()
            if night { ctx.setLineWidth(max(0.4, ll.fontSize * Self.nightStrokeEm)) }
            ctx.translateBy(x: ll.origin.x, y: ll.origin.y)
            ctx.scaleBy(x: 1, y: -1)
            ctx.textPosition = .zero
            CTLineDraw(ll.ctLine, ctx)
            ctx.restoreGState()
        }
        ctx.setTextDrawingMode(.fill)

        if let footer { drawFooter(tc, ctx, L.footerRect, footer, gold) }
    }

    private static func star(center c: CGPoint, radius r: CGFloat) -> UIBezierPath {
        let p = UIBezierPath()
        for k in 0..<16 {
            let a = Double(k) * .pi / 8 - .pi / 2
            let rr = k % 2 == 0 ? r : r * 0.72
            let pt = CGPoint(x: c.x + CGFloat(cos(a)) * rr, y: c.y + CGFloat(sin(a)) * rr)
            if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.close()
        return p
    }

    private static func drawPageFrame(_ tc: UITraitCollection, _ ctx: CGContext, _ r: CGRect, _ gold: UIColor, ornate: Bool) {
        let radius: CGFloat = ornate ? min(r.width, r.height) * 0.06 : 4
        ctx.saveGState()
        gold.withAlphaComponent(0.9).setStroke()
        let outer = UIBezierPath(roundedRect: r, cornerRadius: radius)
        outer.lineWidth = ornate ? 1.6 : 1.1
        outer.stroke()
        gold.withAlphaComponent(0.45).setStroke()
        let inner = UIBezierPath(roundedRect: r.insetBy(dx: 3.5, dy: 3.5), cornerRadius: max(0, radius - 3))
        inner.lineWidth = 0.6
        inner.stroke()
        // نجوم صغيرة في الزوايا
        gold.withAlphaComponent(0.85).setFill()
        let s: CGFloat = ornate ? 6 : 3.2
        let d: CGFloat = ornate ? radius * 0.55 : 0
        for c in [CGPoint(x: r.minX + d, y: r.minY + d), CGPoint(x: r.maxX - d, y: r.minY + d),
                  CGPoint(x: r.minX + d, y: r.maxY - d), CGPoint(x: r.maxX - d, y: r.maxY - d)] {
            star(center: c, radius: s).fill()
        }
        if ornate {
            for c in [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.midX, y: r.maxY)] {
                Palette.pageSurface.resolvedColor(with: tc).setFill()
                star(center: c, radius: 9).fill()
                gold.setStroke()
                let st = star(center: c, radius: 9); st.lineWidth = 1; st.stroke()
            }
        }
        ctx.restoreGState()
    }

    /// زخرفة اسم السورة: إطار بنهايتين مدببتين، ولوحة وسطى صافية للاسم، وشريط نجوم على الجانبين.
    /// اللوحة الوسطى تُحسب من عرض الاسم الفعلي فلا تتداخل الزخرفة مع النص.
    private static func drawSuraHeader(_ tc: UITraitCollection, _ ctx: CGContext, _ r: CGRect, _ gold: UIColor, textWidth: CGFloat) {
        let surface = Palette.pageSurface.resolvedColor(with: tc)
        let h = r.height
        let tip = h * 0.38
        func cartouche(_ rr: CGRect, _ t: CGFloat) -> UIBezierPath {
            let p = UIBezierPath()
            p.move(to: CGPoint(x: rr.minX, y: rr.midY))
            p.addLine(to: CGPoint(x: rr.minX + t, y: rr.minY))
            p.addLine(to: CGPoint(x: rr.maxX - t, y: rr.minY))
            p.addLine(to: CGPoint(x: rr.maxX, y: rr.midY))
            p.addLine(to: CGPoint(x: rr.maxX - t, y: rr.maxY))
            p.addLine(to: CGPoint(x: rr.minX + t, y: rr.maxY))
            p.close()
            return p
        }
        ctx.saveGState()
        // الإطار الخارجي
        let outer = cartouche(r, tip)
        gold.withAlphaComponent(0.13).setFill(); outer.fill()
        gold.setStroke(); outer.lineWidth = 1.3; outer.stroke()
        let inner = cartouche(r.insetBy(dx: 3.5, dy: 3), tip * 0.85)
        gold.withAlphaComponent(0.55).setStroke(); inner.lineWidth = 0.6; inner.stroke()

        // اللوحة الوسطى للاسم
        let panelW = min(r.width - 2 * h, max(textWidth + h * 1.1, r.width * 0.42))
        let panel = CGRect(x: r.midX - panelW / 2, y: r.minY + h * 0.14, width: panelW, height: h * 0.72)
        let pp = cartouche(panel, panel.height * 0.32)
        surface.setFill(); pp.fill()
        gold.setStroke(); pp.lineWidth = 1; pp.stroke()

        // شريط النجوم على الجانبين
        let sr = h * 0.15
        let step = sr * 3.1
        gold.withAlphaComponent(0.85).setFill()
        for (from, to) in [(r.minX + tip + sr * 1.6, panel.minX - sr * 1.6), (panel.maxX + sr * 1.6, r.maxX - tip - sr * 1.6)] where to > from {
            let n = max(1, Int((to - from) / step) + 1)
            let gap = n > 1 ? (to - from) / CGFloat(n - 1) : 0
            for k in 0..<n {
                let x = n > 1 ? from + CGFloat(k) * gap : (from + to) / 2
                let st = star(center: CGPoint(x: x, y: r.midY), radius: k % 2 == 0 ? sr : sr * 0.6)
                st.fill()
            }
        }
        // نجمتا الطرفين
        gold.setFill()
        star(center: CGPoint(x: r.minX + tip * 0.55, y: r.midY), radius: h * 0.12).fill()
        star(center: CGPoint(x: r.maxX - tip * 0.55, y: r.midY), radius: h * 0.12).fill()
        ctx.restoreGState()
    }

    private static func drawFooter(_ tc: UITraitCollection, _ ctx: CGContext, _ r: CGRect, _ f: PageFooter, _ gold: UIColor) {
        let secondary = Palette.secondaryText.resolvedColor(with: tc)
        let size = max(10, min(14, r.height * 0.34))
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: secondary]
        // رقم الصفحة داخل نجمة ثمانية
        let c = CGPoint(x: r.midX, y: r.midY)
        let rad = r.height * 0.42
        Palette.pageSurface.resolvedColor(with: tc).setFill()
        star(center: c, radius: rad).fill()
        gold.setStroke()
        let s = star(center: c, radius: rad); s.lineWidth = 1; s.stroke()
        let num = NSAttributedString(string: f.pageNumber, attributes: [
            .font: UIFont.systemFont(ofSize: size * 0.95, weight: .semibold), .foregroundColor: Palette.text.resolvedColor(with: tc)])
        let ns = num.size()
        num.draw(at: CGPoint(x: c.x - ns.width / 2, y: c.y - ns.height / 2))
        let juz = NSAttributedString(string: f.juz, attributes: attrs)
        let js = juz.size()
        juz.draw(at: CGPoint(x: r.maxX - js.width - 6, y: r.midY - js.height / 2))
        let sura = NSAttributedString(string: f.suraName, attributes: attrs)
        let ss = sura.size()
        sura.draw(at: CGPoint(x: r.minX + 6, y: r.midY - ss.height / 2))
    }

    // MARK: اللمس
    @objc private func tap(_ g: UITapGestureRecognizer) {
        // لمسة في أي مكان من الصفحة (يُمرَّر رقم الآية إن وُجدت، وإلا ٠)
        onTapAyah?(layout?.ayahID(at: g.location(in: self)) ?? 0)
    }

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let id = layout?.ayahID(at: g.location(in: self)) else { return }
        onLongPressAyah?(id)
    }

    // MARK: إمكانية الوصول (VoiceOver): عنصر لكل سطر
    private func rebuildAccessibility() {
        guard let L = layout else { accessibilityElements = nil; return }
        accessibilityElements = L.lines.map { ll in
            let e = UIAccessibilityElement(accessibilityContainer: self)
            e.accessibilityLabel = ll.line.text
            e.accessibilityTraits = ll.line.kind == .header ? .header : .staticText
            e.accessibilityFrameInContainerSpace = ll.rowRect
            e.accessibilityIdentifier = "mushaf-line-\(L.page)-\(ll.line.line)"
            return e
        }
    }
}

struct MushafCanvas: UIViewRepresentable {
    let page: Int
    let lines: [PageLine]
    let footer: PageFooter
    let size: CGSize
    let highlighted: Set<Int>
    var onTap: (Int) -> Void
    var onLongPress: (Int) -> Void
    var store: QuranStore? = nil

    func makeUIView(context: Context) -> MushafCanvasView { MushafCanvasView() }

    func updateUIView(_ v: MushafCanvasView, context: Context) {
        if v.layout?.page != page || v.layout?.size != size || v.layoutVersion != MushafPageCache.version {
            v.layoutVersion = MushafPageCache.version
            v.layout = MushafPageCache.layout(page: page, lines: lines, size: size)
        }
        if let store {
            MushafPageCache.prefetch(around: page, size: size, store: store,
                                     style: v.traitCollection.userInterfaceStyle, scale: UIScreen.main.scale)
        }
        if v.footer != footer { v.footer = footer }
        v.highlighted = highlighted
        v.onTapAyah = onTap
        v.onLongPressAyah = onLongPress
    }
}
