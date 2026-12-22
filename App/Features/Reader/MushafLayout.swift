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

/// مقاييس خطوط الصفحات (QCF4) مقيسة على كل أسطر المصحف (tools/qcf4_import.py وفحص الحبر نقطةً نقطة):
/// - أعلى حبر فوق خط الأساس 1.576em وأدناه 1.008em.
/// - الأسطر في المطبوع متداخلة رأسياً دون تلامس: عند تباعد 1.85em لا يلمس حرفٌ حرفاً في أي صفحة، فنستخدم 1.9em.
/// - أطول سطر في الصفحة بوسيط 16.6em و٩٥٪ من الصفحات ≤ 17.07em: العرض المرجعي 17.0em يوحّد الحجم لمعظم الصفحات.
enum PageFontMetrics {
    static let inkTopEm: CGFloat = 1.58
    static let inkBottomEm: CGFloat = 1.01
    static let pitchEm: CGFloat = 1.9
    static let referenceWidthEm: CGFloat = 17.0
    static let openingPitchEm: CGFloat = 2.1
    /// سطر أقصر من هذه النسبة من عرض الصفحة يُعرض في الوسط كما في المطبوع (آخر السور القصيرة)
    static let shortLineRatio: CGFloat = 0.93
    /// أقصى تكبير لخط صفحة أضيق من العرض المرجعي
    static let maxPageScale: CGFloat = 1.03
    /// أقصى تباعد بين الأسطر عند توزيعها على ارتفاع الصفحة
    static let maxPitchEm: CGFloat = 2.4
    /// أقل مسافة بين حبر النص والإطار الخارجي (خط الإطار الداخلي على 3.5 نقطة)
    static let inkFrameGap: CGFloat = 4.5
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
    /// ما يُرسم فعلاً: السطر الرسمي نفسه، أو رموز كلماته في خط الصفحة
    var displayText: String = ""
    /// مرسوم بخط الصفحة الرسمي (QCF4)؟
    var usesPageFont: Bool = false
    /// عدد الكلمات والعلامات المرسومة (لخط الصفحة)
    var glyphCount: Int = 0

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

    /// سطر بخط الصفحة: رموز الكلمات بينها مسافة، باتجاه من اليمين إلى اليسار مفروض بخاصية الاتجاه
    /// (رموز الخط في المنطقة الخاصة من يونيكود اتجاهها الافتراضي يسار-يمين). لا يُضاف أي حرف للنص.
    static func pageFontLine(_ glyphs: [Character], font: CTFont) -> CTLine {
        let text = glyphs.map(String.init).joined(separator: " ")
        let dir = [NSNumber(value: NSWritingDirection.rightToLeft.rawValue | NSWritingDirectionFormatType.override.rawValue)]
        let a = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            .writingDirection: dir,
        ])
        return CTLineCreateWithAttributedString(a)
    }

    /// مقاطع الآيات في سطر خط الصفحة: الرمز رقم i يبدأ عند الموضع 2i (رمز ثم مسافة)
    static func pageFontSegments(_ l: PageFonts.Line) -> [AyahSegment] {
        var out: [AyahSegment] = []
        var i = 0
        for r in l.runs {
            let start = i * 2
            let end = (i + r.count) * 2 - 1
            out.append(AyahSegment(ayahID: r.ayahID, range: NSRange(location: start, length: end - start)))
            i += r.count
        }
        return out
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

    static func make(page: Int, lines: [PageLine], size: CGSize, pageFonts: PageFonts? = .shared) -> MushafPageLayout {
        // خط الصفحة الرسمي إن توفر وسلم، وإلا الخط القرآني الرسمي بفراغات معتدلة
        if let pf = pageFonts, let qp = pf.page(page),
           lines.filter({ $0.kind == .text }).allSatisfy({ qp.lines[$0.line] != nil }),
           pf.font(for: page, size: 100) != nil {
            return makeWithPageFont(page: page, lines: lines, size: size, pf: pf, qp: qp)
        }
        return makeWithUnicodeFont(page: page, lines: lines, size: size)
    }

    /// إطار الصفحة ومساحة النص (مشترك بين الطريقتين)
    private static func frames(_ size: CGSize) -> (frame: CGRect, text: CGRect, pad: CGFloat, footerH: CGFloat) {
        let compact = size.width < 500
        // على الآيفون هوامش رفيعة ليكبر الخط قدر الإمكان (الإطار الذهبي باقٍ، والنص لا يلمسه — مفحوص في الاختبارات)
        let outer = compact ? max(3, size.width * 0.008) : max(6, size.width * 0.03)
        let footerH = min(44, max(26, size.height * 0.045))
        let pad = compact ? max(6.5, size.width * 0.017) : max(8, size.width * 0.04)
        let frame = CGRect(x: outer, y: outer, width: size.width - outer * 2, height: size.height - outer - footerH)
        return (frame, frame.insetBy(dx: pad, dy: pad * 0.8), pad, footerH)
    }

    private static func segments(_ ln: PageLine, length: Int) -> [AyahSegment] {
        QuranStore.segments(for: ln).compactMap { s -> AyahSegment? in
            let end = min(NSMaxRange(s.range), length)
            return end > s.range.location ? AyahSegment(ayahID: s.ayahID, range: NSRange(location: s.range.location, length: end - s.range.location)) : nil
        }
    }

    /// رأس السورة والبسملة بالخط القرآني الرسمي داخل صف معيّن
    private static func ornamentLine(_ ln: PageLine, row: CGRect, fs: CGFloat) -> LaidOutLine {
        let M = MushafMetrics.self
        let t = trimmed(ln.text)
        if ln.kind == .header {
            var hs = fs * 0.8
            var l = line(t, size: hs)
            if width(l) > row.width * 0.62 { hs *= row.width * 0.62 / width(l); l = line(t, size: hs) }
            let w = width(l)
            let y = row.midY + (1.172 - 0.586) / 2 * hs
            return LaidOutLine(line: ln, ctLine: l, origin: CGPoint(x: row.midX - w / 2, y: y), width: w,
                               rowRect: row, segments: [], fontSize: hs, displayText: t)
        }
        var bs = fs
        var l = line(t, size: bs)
        if width(l) > row.width * 0.6 { bs *= row.width * 0.6 / width(l); l = line(t, size: bs) }
        let w = width(l)
        let baseline = row.minY + (row.height - (M.inkAboveEm + M.inkBelowEm) * bs) / 2 + M.inkAboveEm * bs
        return LaidOutLine(line: ln, ctLine: l, origin: CGPoint(x: row.midX - w / 2, y: baseline), width: w,
                           rowRect: row, segments: [], fontSize: bs, displayText: t)
    }

    // MARK: خط الصفحة الرسمي (QCF4)

    private static func makeWithPageFont(page: Int, lines: [PageLine], size: CGSize, pf: PageFonts, qp: PageFonts.Page) -> MushafPageLayout {
        let P = PageFontMetrics.self
        let isOpening = page <= 2
        var (frame, text, pad, footerH) = frames(size)
        // عرض أطول سطر في الصفحة بوحدة em (يُقاس بالخط نفسه)
        let refFont = pf.font(for: page, size: 100)!
        let textLines = lines.filter { $0.kind == .text }
        let natural: [Int: CGFloat] = Dictionary(uniqueKeysWithValues: textLines.map {
            ($0.line, width(pageFontLine(qp.lines[$0.line]!.glyphs, font: refFont)) / 100)
        })
        let pageMaxEm = natural.values.max() ?? P.referenceWidthEm

        var fs: CGFloat
        var pitch: CGFloat
        var firstBaseline: CGFloat
        var blockW: CGFloat
        if isOpening {
            let n = CGFloat(lines.count)
            blockW = text.width * 0.80
            let normal = min(text.width / P.referenceWidthEm, text.height / (14 * P.pitchEm + P.inkTopEm + P.inkBottomEm))
            fs = min(blockW / pageMaxEm, text.height * 0.9 / ((n - 1) * P.openingPitchEm + P.inkTopEm + P.inkBottomEm), normal * 1.08)
            pitch = fs * P.openingPitchEm
            let blockH = (n - 1) * pitch + (P.inkTopEm + P.inkBottomEm) * fs
            firstBaseline = text.midY - blockH / 2 + P.inkTopEm * fs
        } else {
            // حجم موحّد: عرض مرجعي واحد لكل الصفحات، و١٥ سطراً بتباعد ثابت تتسع للحبر كاملاً.
            // الصفحة الأضيق من المرجع يُكبَّر خطها حتى ٣٪ فقط بدل توسيع الفراغات (أقصى زيادة بين كلمتين ≈ 0.15em)
            let fsWidth = text.width / P.referenceWidthEm
            let fsHeight = text.height / (14 * P.pitchEm + P.inkTopEm + P.inkBottomEm)
            let grow = pageMaxEm < P.referenceWidthEm ? min(P.referenceWidthEm / pageMaxEm, P.maxPageScale) : P.referenceWidthEm / pageMaxEm
            fs = min(fsWidth * grow, fsHeight)
            // إذا كان العرض هو الذي حدّ الخط (الجوال بملء الشاشة) توزَّع الأسطر على ارتفاع الصفحة كله
            // بدل ترك فراغ فوق النص وتحته — كما في المصحف المطبوع. لا يزيد التباعد عن 2.4em.
            pitch = min(max(fs * P.pitchEm, (text.height - (P.inkTopEm + P.inkBottomEm) * fs) / 14), fs * P.maxPitchEm)
            let blockH = 14 * pitch + (P.inkTopEm + P.inkBottomEm) * fs
            firstBaseline = text.minY + (text.height - blockH) / 2 + P.inkTopEm * fs
            blockW = min(text.width, fs * max(pageMaxEm, P.referenceWidthEm / P.maxPageScale))
            if blockW < text.width - 1 {
                let dx = (text.width - blockW) / 2
                frame = frame.insetBy(dx: dx, dy: 0)
                text = text.insetBy(dx: dx, dy: 0)
            }
        }
        let font = pf.font(for: page, size: fs)!
        let boxX = text.midX - blockW / 2
        var out: [LaidOutLine] = []
        for (i, ln) in lines.enumerated() {
            let baseline = firstBaseline + pitch * CGFloat(i)
            // صف السطر: يتوسط حول منتصف ارتفاع الحروف (للتظليل واللمس ورؤوس السور)
            let row = CGRect(x: boxX, y: baseline - 0.30 * fs - pitch / 2, width: blockW, height: pitch)
            guard ln.kind == .text, let gl = qp.lines[ln.line] else {
                out.append(ornamentLine(ln, row: row, fs: fs * 0.95))
                continue
            }
            let base = pageFontLine(gl.glyphs, font: font)
            var l = base
            var w = width(l)
            let short = isOpening || (natural[ln.line] ?? 0) < pageMaxEm * P.shortLineRatio
            func justify(_ target: CGFloat) {
                l = base; w = width(base)
                if !short, w < target - 0.5, let j = CTLineCreateJustifiedLine(base, 1.0, Double(target)) {
                    // الفرق صغير جداً (الكلمات مرسومة بعرضها المطبوع): يوزَّع على المسافات بين الكلمات
                    l = j
                    w = width(j)
                }
            }
            justify(blockW)
            var x0 = row.midX - w / 2
            if !isOpening {
                // بعض الكلمات في طرف السطر يمتد حبرها خارج عرضها (ذيل حرف أو علامة):
                // يُضيَّق السطر أو يُزاح قليلاً حتى لا يلمس الحبر خط الإطار الذهبي
                let lo = frame.minX + P.inkFrameGap, hi = frame.maxX - P.inkFrameGap
                var b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
                let overL = max(0, lo - (x0 + b.minX)), overR = max(0, (x0 + b.maxX) - hi)
                if overL + overR > 0 {
                    justify(blockW - overL - overR)
                    b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
                    x0 = row.midX - w / 2
                    if x0 + b.minX < lo { x0 = lo - b.minX }
                    if x0 + b.maxX > hi { x0 = hi - b.maxX }
                }
            }
            out.append(LaidOutLine(line: ln, ctLine: l, origin: CGPoint(x: x0, y: baseline), width: w,
                                   rowRect: row, segments: pageFontSegments(gl), fontSize: fs,
                                   displayText: gl.glyphs.map(String.init).joined(separator: " "),
                                   usesPageFont: true, glyphCount: gl.glyphs.count))
        }
        if isOpening {
            let top = (out.first?.inkRect.minY ?? text.minY) - pad
            let bottom = (out.last?.inkRect.maxY ?? text.maxY) + pad
            frame = CGRect(x: boxX - pad * 1.2, y: top, width: blockW + pad * 2.4, height: bottom - top)
        }
        let footer = CGRect(x: frame.minX, y: size.height - footerH, width: frame.width, height: footerH)
        return MushafPageLayout(page: page, size: size, fontSize: fs, textRect: text, frameRect: frame,
                                footerRect: footer, lines: out, isOpening: isOpening)
    }

    // MARK: الخط القرآني الرسمي (احتياطي إن تعذر خط الصفحة): فراغات معتدلة فقط، بلا أي تطويل

    private static func makeWithUnicodeFont(page: Int, lines: [PageLine], size: CGSize) -> MushafPageLayout {
        let M = MushafMetrics.self
        let isOpening = page <= 2
        var (frame, text, pad, footerH) = frames(size)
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
            guard ln.kind == .text else {
                out.append(ornamentLine(ln, row: row, fs: fs))
                continue
            }
            let baseline = row.minY + (pitch - (M.inkAboveEm + M.inkBelowEm) * fs) / 2 + M.inkAboveEm * fs
            let t = trimmed(ln.text)
            var l = line(t, size: fs)
            var w = width(l)
            let spaces = CGFloat(t.filter { $0 == " " }.count)
            if !isOpening, spaces > 0, w > row.width * 0.45 {
                let target = min(row.width, w + spaces * M.maxExtraGapEm * fs)
                if target - w > 0.5, let j = CTLineCreateJustifiedLine(l, 1.0, Double(target)) { l = j; w = width(j) }
            }
            out.append(LaidOutLine(line: ln, ctLine: l, origin: CGPoint(x: row.midX - w / 2, y: baseline), width: w,
                                   rowRect: row, segments: segments(ln, length: (t as NSString).length), fontSize: fs,
                                   displayText: t))
        }
        if isOpening {
            frame = box.insetBy(dx: -pad * 1.2, dy: -pad * 1.0)
        }
        let footer = CGRect(x: frame.minX, y: size.height - footerH, width: frame.width, height: footerH)
        return MushafPageLayout(page: page, size: size, fontSize: fs, textRect: text, frameRect: frame,
                                footerRect: footer, lines: out, isOpening: isOpening)
    }

    /// مواضع الرسوم الفعلية في السطر: لكل رسم موضعه في النص وحدوده الأفقية (بإحداثيات الصفحة)
    static func glyphSpans(_ ll: LaidOutLine) -> [(index: Int, x0: CGFloat, x1: CGFloat)] {
        var out: [(Int, CGFloat, CGFloat)] = []
        for run in CTLineGetGlyphRuns(ll.ctLine) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            guard n > 0 else { continue }
            var pos = [CGPoint](repeating: .zero, count: n)
            var adv = [CGSize](repeating: .zero, count: n)
            var idx = [CFIndex](repeating: 0, count: n)
            CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
            CTRunGetAdvances(run, CFRange(location: 0, length: n), &adv)
            CTRunGetStringIndices(run, CFRange(location: 0, length: n), &idx)
            for k in 0..<n where adv[k].width > 0 {
                out.append((idx[k], ll.origin.x + pos[k].x, ll.origin.x + pos[k].x + adv[k].width))
            }
        }
        return out
    }

    /// السطر والآية عند نقطة معينة: الرسم الذي تقع النقطة داخله فعلاً، وإلا أقرب رسم
    func ayahID(at p: CGPoint) -> Int? {
        guard let ll = lines.first(where: { $0.line.kind == .text && $0.rowRect.minY <= p.y && p.y < $0.rowRect.maxY }) else { return nil }
        let spans = Self.glyphSpans(ll).filter { s in ll.segments.contains { NSLocationInRange(s.index, $0.range) } }
        guard !spans.isEmpty else { return ll.segments.first?.ayahID }
        let hit = spans.first { $0.x0 <= p.x && p.x < $0.x1 }
            ?? spans.min { min(abs($0.x0 - p.x), abs($0.x1 - p.x)) < min(abs($1.x0 - p.x), abs($1.x1 - p.x)) }!
        return ll.segments.first { NSLocationInRange(hit.index, $0.range) }?.ayahID
    }

    /// مستطيلات تظليل آية في كل سطر تظهر فيه (من حدود رسومها الفعلية)
    func highlightRects(for ayahID: Int) -> [CGRect] {
        lines.compactMap { ll -> CGRect? in
            let segs = ll.segments.filter { $0.ayahID == ayahID }
            guard !segs.isEmpty else { return nil }
            let xs = Self.glyphSpans(ll).filter { s in segs.contains { NSLocationInRange(s.index, $0.range) } }
            guard let x0 = xs.map(\.x0).min(), let x1 = xs.map(\.x1).max() else { return nil }
            return CGRect(x: x0, y: ll.rowRect.minY + 1, width: x1 - x0, height: ll.rowRect.height - 2)
        }
    }
}
