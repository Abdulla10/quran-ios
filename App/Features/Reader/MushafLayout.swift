import CoreText
import UIKit

/// مقاييس مستخرجة من قياس فعلي لكل أسطر المصحف الـ9046 بخط المجمع (HarfBuzz):
/// أعلى حبر فوق خط الأساس 1.218em، وأدناه 0.621em، وأقصى حاجة بين سطرين متتاليين 1.784em،
/// والوسيط لأطول سطر في الصفحة 17.93em.
enum MushafMetrics {
    static let inkAboveEm: CGFloat = 1.23
    static let inkBelowEm: CGFloat = 0.63
    /// المسافة بين خطوط الأساس: أكبر من أقصى حاجة فعلية (1.784) فلا تتداخل الحركات بين الأسطر
    static let pitchEm: CGFloat = 1.88
    /// العرض المرجعي لحجم خط موحّد بين الصفحات
    static let referenceWidthEm: CGFloat = 17.9
    /// أقصى زيادة في الفراغ بين كلمتين عند ضبط السطر، لمنع التباعد المبالغ فيه
    static let maxExtraGapEm: CGFloat = 0.55
    /// تباعد أسطر صفحتي الفاتحة وأول البقرة
    static let openingPitchEm: CGFloat = 2.05
    /// نسبة عرض صفحة مصحف المدينة إلى ارتفاعها تقريباً
    static let pageAspect: CGFloat = 0.68
}

struct LaidOutLine {
    let line: PageLine
    let ctLine: CTLine
    /// بداية خط الأساس بإحداثيات UIKit (الأصل أعلى اليسار)
    let origin: CGPoint
    let width: CGFloat
    let rowRect: CGRect
    let segments: [AyahSegment]
    let fontSize: CGFloat
    /// نص العرض الفعلي (السطر الرسمي مع حروف التطويل فقط)
    var displayText: String = ""
    /// عدد حروف التطويل المضافة للمحاذاة
    var kashidaCount: Int = 0
    /// مواضع التطويل المضاف في النص الرسمي (UTF-16) وعدده
    var kashidaInserts: [Int: Int] = [:]

    /// حدود الحبر الفعلي للسطر (للاختبارات: لا قص ولا تداخل)
    var inkRect: CGRect {
        let b = CTLineGetBoundsWithOptions(ctLine, .useGlyphPathBounds)
        return CGRect(x: origin.x + b.minX, y: origin.y - b.maxY, width: b.width, height: b.height)
    }
}

struct PageFooter: Equatable {
    let juz: String
    let suraName: String
    let pageNumber: String
}

/// تخطيط صفحة كاملة: حجم الخط، مواضع الأسطر، الإطار، والتذييل. دالة نقية قابلة للاختبار.
struct MushafPageLayout {
    let page: Int
    let size: CGSize
    let fontSize: CGFloat
    let textRect: CGRect
    let frameRect: CGRect
    let footerRect: CGRect
    let lines: [LaidOutLine]
    let isOpening: Bool

    static func line(_ text: String, size: CGFloat) -> CTLine {
        let para = NSMutableParagraphStyle()
        para.baseWritingDirection = .rightToLeft
        let a = NSAttributedString(string: text, attributes: [
            .font: QuranFont.ui(size),
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            .paragraphStyle: para,
        ])
        return CTLineCreateWithAttributedString(a)
    }

    static func width(_ l: CTLine) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
    }

    /// النص دون المسافة الأخيرة في السطر (لا يُغيّر أي حرف، ويُعرض السطر كاملاً)
    static func trimmed(_ s: String) -> String {
        var t = s
        while t.hasSuffix(" ") { t.removeLast() }
        return t
    }

    static func make(page: Int, lines: [PageLine], size: CGSize) -> MushafPageLayout {
        let M = MushafMetrics.self
        let isOpening = page <= 2
        let compact = size.width < 500
        let outer = max(6, size.width * (compact ? 0.018 : 0.03))
        let footerH = min(44, max(26, size.height * 0.045))
        let pad = max(8, size.width * (compact ? 0.03 : 0.04))   // هامش داخلي أوسع قليلاً بين النص والإطار
        var frame = CGRect(x: outer, y: outer, width: size.width - outer * 2, height: size.height - outer - footerH)
        var text = frame.insetBy(dx: pad, dy: pad * 0.8)

        // حجم الخط الموحّد لهذا المقاس
        let ref: CGFloat = 100
        let normalFs = min(text.width / M.referenceWidthEm, text.height / 15 / M.pitchEm)
        let textLines = lines.filter { $0.kind == .text }
        let pageMaxEm = textLines.map { width(line(trimmed($0.text), size: ref)) / ref }.max() ?? M.referenceWidthEm

        var fs: CGFloat
        var pitch: CGFloat
        var top: CGFloat
        var box: CGRect
        if isOpening {
            let boxW = text.width * 0.80
            let n = CGFloat(max(lines.count, 1))
            fs = min(boxW / pageMaxEm, (text.height * 0.9) / (n * M.openingPitchEm), normalFs * 1.08)
            pitch = fs * M.openingPitchEm
            let blockH = pitch * n
            box = CGRect(x: text.midX - boxW / 2, y: text.midY - blockH / 2, width: boxW, height: blockH)
            top = box.minY
        } else {
            fs = min(text.width / max(pageMaxEm, M.referenceWidthEm), text.height / 15 / M.pitchEm)
            pitch = text.height / 15
            // عرض كتلة النص يطابق أطول سطر فعلياً، فتتقارب الإطارات من النص دون فراغات جانبية كبيرة
            let blockW = min(text.width, fs * max(pageMaxEm, M.referenceWidthEm))
            box = CGRect(x: text.midX - blockW / 2, y: text.minY, width: blockW, height: text.height)
            top = text.minY
            if blockW < text.width - 1 {
                let dx = (text.width - blockW) / 2
                frame = frame.insetBy(dx: dx, dy: 0)
                text = text.insetBy(dx: dx, dy: 0)
            }
        }

        var out: [LaidOutLine] = []
        for (i, ln) in lines.enumerated() {
            let row = CGRect(x: box.minX, y: top + pitch * CGFloat(i), width: box.width, height: pitch)
            let baseline = row.minY + (pitch - (M.inkAboveEm + M.inkBelowEm) * fs) / 2 + M.inkAboveEm * fs
            let t = trimmed(ln.text)
            let len = (t as NSString).length
            let segs = QuranStore.segments(for: ln).compactMap { s -> AyahSegment? in
                let end = min(NSMaxRange(s.range), len)
                return end > s.range.location ? AyahSegment(ayahID: s.ayahID, range: NSRange(location: s.range.location, length: end - s.range.location)) : nil
            }
            switch ln.kind {
            case .header:
                var hs = fs * 0.8
                var l = line(t, size: hs)
                if width(l) > row.width * 0.62 { hs *= row.width * 0.62 / width(l); l = line(t, size: hs) }
                let w = width(l)
                let y = row.midY + (1.172 - 0.586) / 2 * hs
                out.append(LaidOutLine(line: ln, ctLine: l, origin: CGPoint(x: row.midX - w / 2, y: y), width: w,
                                       rowRect: row, segments: [], fontSize: hs))
            case .basmala:
                let l = line(t, size: fs)
                let w = width(l)
                out.append(LaidOutLine(line: ln, ctLine: l, origin: CGPoint(x: row.midX - w / 2, y: baseline), width: w,
                                       rowRect: row, segments: [], fontSize: fs))
            case .text:
                if isOpening {
                    let l = line(t, size: fs)
                    let w = width(l)
                    out.append(LaidOutLine(line: ln, ctLine: l, origin: CGPoint(x: row.midX - w / 2, y: baseline), width: w,
                                           rowRect: row, segments: segs, fontSize: fs, displayText: t))
                    break
                }
                let r = KashidaJustifier.justify(t, fontSize: fs, target: row.width,
                                                 makeLine: { line($0, size: fs) }, widthOf: { width($0) })
                let mapped = segs.map { s -> AyahSegment in
                    let a = KashidaJustifier.map(s.range.location, inserts: r.inserts)
                    let b = KashidaJustifier.map(NSMaxRange(s.range), inserts: r.inserts)
                    return AyahSegment(ayahID: s.ayahID, range: NSRange(location: a, length: b - a))
                }
                out.append(LaidOutLine(line: ln, ctLine: r.line, origin: CGPoint(x: row.midX - r.width / 2, y: baseline), width: r.width,
                                       rowRect: row, segments: mapped, fontSize: fs, displayText: r.display,
                                       kashidaCount: r.inserts.values.reduce(0, +), kashidaInserts: r.inserts))
            }
        }

        if isOpening {
            frame = box.insetBy(dx: -pad * 1.2, dy: -pad * 1.0)
        }
        let footer = CGRect(x: frame.minX, y: size.height - footerH, width: frame.width, height: footerH)
        return MushafPageLayout(page: page, size: size, fontSize: fs, textRect: text, frameRect: frame,
                                footerRect: footer, lines: out, isOpening: isOpening)
    }

    /// السطر والآية عند نقطة معينة
    func ayahID(at p: CGPoint) -> Int? {
        guard let ll = lines.first(where: { $0.line.kind == .text && $0.rowRect.minY <= p.y && p.y < $0.rowRect.maxY }) else { return nil }
        let idx = CTLineGetStringIndexForPosition(ll.ctLine, CGPoint(x: p.x - ll.origin.x, y: 0))
        guard idx != kCFNotFound else { return ll.segments.first?.ayahID }
        return ll.segments.first { NSLocationInRange(idx, $0.range) }?.ayahID
            ?? (idx <= (ll.segments.first?.range.location ?? 0) ? ll.segments.first?.ayahID : ll.segments.last?.ayahID)
    }

    /// مستطيلات تظليل آية في كل سطر تظهر فيه
    func highlightRects(for ayahID: Int) -> [CGRect] {
        lines.flatMap { ll -> [CGRect] in
            ll.segments.filter { $0.ayahID == ayahID }.map { seg in
                let a = CTLineGetOffsetForStringIndex(ll.ctLine, seg.range.location, nil)
                let b = CTLineGetOffsetForStringIndex(ll.ctLine, NSMaxRange(seg.range), nil)
                let x0 = ll.origin.x + min(a, b), x1 = ll.origin.x + max(a, b)
                return CGRect(x: x0, y: ll.rowRect.minY + 1, width: x1 - x0, height: ll.rowRect.height - 2)
            }
        }
    }
}
