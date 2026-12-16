import CoreText
import SwiftUI
import UIKit

/// يرسم صفحة المصحف كاملة في لوحة واحدة عبر CoreText (لا قص للحركات عند حدود الأسطر)،
/// مع الإطار الزخرفي وعناوين السور والتذييل وتظليل الآيات. النص يُرسم كما هو دون أي تعديل.
final class MushafCanvasView: UIView {
    var layout: MushafPageLayout? { didSet { rebuildAccessibility(); setNeedsDisplay() } }
    var footer: PageFooter? { didSet { setNeedsDisplay() } }
    var highlighted: Set<Int> = [] { didSet { if oldValue != highlighted { setNeedsDisplay() } } }
    var onTapAyah: ((Int) -> Void)?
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
        let gold = Palette.frame.resolvedColor(with: tc)
        let textColor = Palette.quranText.resolvedColor(with: tc)

        drawPageFrame(ctx, L.frameRect, gold, ornate: L.isOpening)

        // التظليل خلف النص فلا يخفي أي حركة
        let hlFill = Palette.highlight.resolvedColor(with: tc).cgColor
        let hlStroke = gold.withAlphaComponent(0.55).cgColor
        for id in highlighted {
            for r in L.highlightRects(for: id) {
                let p = UIBezierPath(roundedRect: r.insetBy(dx: -2, dy: 0), cornerRadius: min(8, r.height * 0.18)).cgPath
                ctx.addPath(p); ctx.setFillColor(hlFill); ctx.fillPath()
                ctx.addPath(p); ctx.setStrokeColor(hlStroke); ctx.setLineWidth(0.8); ctx.strokePath()
            }
        }

        for ll in L.lines where ll.line.kind == .header {
            drawSuraHeader(ctx, ll.rowRect.insetBy(dx: 0, dy: ll.rowRect.height * 0.09), gold)
        }

        ctx.textMatrix = .identity
        ctx.setFillColor(textColor.cgColor)
        for ll in L.lines {
            ctx.saveGState()
            ctx.translateBy(x: ll.origin.x, y: ll.origin.y)
            ctx.scaleBy(x: 1, y: -1)
            ctx.textPosition = .zero
            CTLineDraw(ll.ctLine, ctx)
            ctx.restoreGState()
        }

        if let footer { drawFooter(ctx, L.footerRect, footer, gold) }
    }

    private func star(center c: CGPoint, radius r: CGFloat) -> UIBezierPath {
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

    private func drawPageFrame(_ ctx: CGContext, _ r: CGRect, _ gold: UIColor, ornate: Bool) {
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
                Palette.pageSurface.resolvedColor(with: traitCollection).setFill()
                star(center: c, radius: 9).fill()
                gold.setStroke()
                let st = star(center: c, radius: 9); st.lineWidth = 1; st.stroke()
            }
        }
        ctx.restoreGState()
    }

    private func drawSuraHeader(_ ctx: CGContext, _ r: CGRect, _ gold: UIColor) {
        let radius = r.height * 0.22
        gold.withAlphaComponent(0.08).setFill()
        UIBezierPath(roundedRect: r, cornerRadius: radius).fill()
        gold.setStroke()
        let o = UIBezierPath(roundedRect: r, cornerRadius: radius); o.lineWidth = 1.3; o.stroke()
        gold.withAlphaComponent(0.55).setStroke()
        let i = UIBezierPath(roundedRect: r.insetBy(dx: 3, dy: 3), cornerRadius: max(0, radius - 3)); i.lineWidth = 0.6; i.stroke()
        gold.setFill()
        let sr = r.height * 0.2
        star(center: CGPoint(x: r.minX + r.height * 0.5, y: r.midY), radius: sr).fill()
        star(center: CGPoint(x: r.maxX - r.height * 0.5, y: r.midY), radius: sr).fill()
    }

    private func drawFooter(_ ctx: CGContext, _ r: CGRect, _ f: PageFooter, _ gold: UIColor) {
        let tc = traitCollection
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
        if let id = layout?.ayahID(at: g.location(in: self)) { onTapAyah?(id) }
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

    func makeUIView(context: Context) -> MushafCanvasView { MushafCanvasView() }

    func updateUIView(_ v: MushafCanvasView, context: Context) {
        if v.layout?.page != page || v.layout?.size != size {
            v.layout = MushafPageLayout.make(page: page, lines: lines, size: size)
        }
        if v.footer != footer { v.footer = footer }
        v.highlighted = highlighted
        v.onTapAyah = onTap
        v.onLongPressAyah = onLongPress
    }
}
