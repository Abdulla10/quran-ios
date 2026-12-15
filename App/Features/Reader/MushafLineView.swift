import CoreText
import SwiftUI
import UIKit

/// رسم سطر واحد من سطور مصحف المدينة بخط المجمع الرسمي عبر CoreText، مع ضبط عرض السطر (Justification)
/// وتظليل الآيات. النص يُرسم كما هو دون أي تعديل، ولا يمكن تحريره أو تصحيحه إملائياً.
final class MushafLineUIView: UIView {
    var text: String = "" { didSet { rebuild() } }
    var fontSize: CGFloat = 20 { didSet { rebuild() } }
    var justify = true { didSet { setNeedsDisplay() } }
    var segments: [AyahSegment] = []
    var highlighted: Set<Int> = [] { didSet { setNeedsDisplay() } }
    var onTapAyah: ((Int) -> Void)?
    var onLongPressAyah: ((Int) -> Void)?

    private var attributed = NSAttributedString()
    private var line: CTLine?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:))))
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func rebuild() {
        let para = NSMutableParagraphStyle()
        para.baseWritingDirection = .rightToLeft
        attributed = NSAttributedString(string: text, attributes: [
            .font: QuranFont.ui(fontSize),
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            .paragraphStyle: para,
        ])
        line = CTLineCreateWithAttributedString(attributed)
        accessibilityLabel = text
        setNeedsDisplay()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        setNeedsDisplay()
    }

    /// العرض الطبيعي للسطر دون ضبط
    static func naturalWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        let a = NSAttributedString(string: text, attributes: [.font: QuranFont.ui(fontSize)])
        let l = CTLineCreateWithAttributedString(a)
        return CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
    }

    private func drawnLine() -> (CTLine, CGFloat)? {
        guard let base = line else { return nil }
        let natural = CGFloat(CTLineGetTypographicBounds(base, nil, nil, nil))
        if justify, natural < bounds.width, let j = CTLineCreateJustifiedLine(base, 1.0, Double(bounds.width)) {
            return (j, 0)
        }
        return (base, max(0, (bounds.width - natural) / 2))
    }

    private func baselineY(_ l: CTLine) -> CGFloat {
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        _ = CTLineGetTypographicBounds(l, &ascent, &descent, &leading)
        return (bounds.height - (ascent + descent)) / 2 + descent
    }

    private func xRange(of range: NSRange, in l: CTLine, offset: CGFloat) -> ClosedRange<CGFloat> {
        let a = CTLineGetOffsetForStringIndex(l, range.location, nil)
        let b = CTLineGetOffsetForStringIndex(l, range.location + range.length, nil)
        return (min(a, b) + offset)...(max(a, b) + offset)
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let drawn = drawnLine() else { return }
        let l = drawn.0, offset = drawn.1
        for seg in segments where highlighted.contains(seg.ayahID) {
            let xr = xRange(of: seg.range, in: l, offset: offset)
            let r = CGRect(x: xr.lowerBound, y: 2, width: xr.upperBound - xr.lowerBound, height: bounds.height - 4)
            ctx.setFillColor(Palette.highlight.resolvedColor(with: traitCollection).cgColor)
            ctx.fill(r.insetBy(dx: -1, dy: 0))
        }
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(Palette.text.resolvedColor(with: traitCollection).cgColor)
        ctx.textPosition = CGPoint(x: offset, y: baselineY(l))
        CTLineDraw(l, ctx)
        ctx.restoreGState()
    }

    private func ayahID(at point: CGPoint) -> Int? {
        guard let drawn = drawnLine() else { return nil }
        let l = drawn.0, offset = drawn.1
        let idx = CTLineGetStringIndexForPosition(l, CGPoint(x: point.x - offset, y: 0))
        guard idx != kCFNotFound else { return nil }
        return segments.first { NSLocationInRange(idx, $0.range) || idx == $0.range.location + $0.range.length }?.ayahID
            ?? segments.last?.ayahID
    }

    @objc private func tap(_ g: UITapGestureRecognizer) {
        if let id = ayahID(at: g.location(in: self)) { onTapAyah?(id) }
    }

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let id = ayahID(at: g.location(in: self)) else { return }
        onLongPressAyah?(id)
    }
}

struct MushafLineView: UIViewRepresentable {
    let line: PageLine
    let fontSize: CGFloat
    let justify: Bool
    let highlighted: Set<Int>
    var onTap: (Int) -> Void
    var onLongPress: (Int) -> Void

    func makeUIView(context: Context) -> MushafLineUIView { MushafLineUIView() }

    func updateUIView(_ v: MushafLineUIView, context: Context) {
        if v.text != line.text || v.fontSize != fontSize {
            v.segments = QuranStore.segments(for: line)
            v.fontSize = fontSize
            v.text = line.text
        }
        v.justify = justify
        v.highlighted = highlighted
        v.onTapAyah = onTap
        v.onLongPressAyah = onLongPress
    }
}
