import CoreText
import XCTest
@testable import Quran

/// اختبارات عرض الخط العربي ومحرك تخطيط الصفحات على كل صفحات المصحف الـ604.
final class ArabicRenderingTests: XCTestCase {
    var store: QuranStore!
    var manifest: QuranManifest!

    /// مساحات الصفحة الفعلية على الأجهزة المستهدفة (بعد الأشرطة)
    static let devices: [(String, CGSize, Bool)] = [
        ("iPhone SE", CGSize(width: 375, height: 548), false),
        ("iPhone 16", CGSize(width: 393, height: 660), false),
        ("iPhone 16 Pro Max", CGSize(width: 440, height: 745), false),
        ("iPhone أفقي", CGSize(width: 852, height: 300), false),
        ("iPad عمودي", CGSize(width: 1032, height: 1240), false),
        ("iPad أفقي (صفحتان)", CGSize(width: 688, height: 900), true),
    ]

    override func setUpWithError() throws {
        let dir = try XCTUnwrap(IntegrityEngine.dataDirectory)
        store = try QuranStore(directory: dir)
        manifest = try IntegrityEngine.loadManifest(from: dir)
        QuranFont.postscriptName = manifest.font.postscriptName
    }

    func testOfficialFontIsRegistered() {
        let f = UIFont(name: manifest.font.postscriptName, size: 20)
        XCTAssertNotNil(f, "الخط الرسمي غير مسجل")
        XCTAssertEqual(f?.familyName, manifest.font.family)
    }

    /// لا يوجد حرف بلا رسم في الخط (لا حروف مختفية)
    func testEveryCharacterHasGlyph() throws {
        let font = QuranFont.ui(20) as CTFont
        var chars = Set<UInt16>()
        for a in try store.allAyat() { chars.formUnion(a.text.utf16) }
        for p in 1...604 { for l in store.lines(page: p) { chars.formUnion(l.text.utf16) } }
        chars.remove(0x20)
        var missing: [String] = []
        for c in chars {
            var ch = c
            var glyph: CGGlyph = 0
            if !CTFontGetGlyphsForCharacters(font, &ch, &glyph, 1) || glyph == 0 { missing.append(String(format: "U+%04X", c)) }
        }
        XCTAssertTrue(missing.isEmpty, "حروف بلا رسم: \(missing)")
    }

    /// بعد التشكيل الكامل لكل سطر: لا رسم فارغ (.notdef)
    func testShapedLinesHaveNoNotdefGlyphs() {
        for p in 1...604 {
            for l in store.lines(page: p) {
                let line = MushafPageLayout.line(l.text, size: 20)
                XCTAssertGreaterThan(CTLineGetGlyphCount(line), 0, "ص\(p) س\(l.line)")
                for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                    let n = CTRunGetGlyphCount(run)
                    var glyphs = [CGGlyph](repeating: 0, count: n)
                    CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
                    XCTAssertFalse(glyphs.contains(0), "رسم مفقود في ص\(p) س\(l.line)")
                }
            }
        }
    }

    /// صفر قص وصفر تداخل: على كل الصفحات وكل المقاسات
    func testNoClippingNoOverlapOnAllPagesAndDevices() {
        var problems: [String] = []
        for (name, container, spread) in Self.devices {
            let size = MushafPageView.pageSize(in: container, inSpread: spread).size
            var sizes = Set<Int>()
            for p in 1...604 {
                let L = MushafPageLayout.make(page: p, lines: store.lines(page: p), size: size)
                let canvas = CGRect(origin: .zero, size: size)
                var previous: CGRect?
                for ll in L.lines {
                    let ink = ll.inkRect
                    if !canvas.contains(ink) { problems.append("\(name) ص\(p) س\(ll.line.line): خارج حدود الصفحة") }
                    if ink.minX < L.frameRect.minX - 0.5 || ink.maxX > L.frameRect.maxX + 0.5 {
                        problems.append("\(name) ص\(p) س\(ll.line.line): يتجاوز الإطار أفقياً")
                    }
                    if ink.maxY > L.footerRect.minY + 0.5 { problems.append("\(name) ص\(p) س\(ll.line.line): يدخل في التذييل") }
                    if ll.line.kind == .text, ll.width > ll.rowRect.width + 0.5 {
                        problems.append("\(name) ص\(p) س\(ll.line.line): أعرض من السطر")
                    }
                    if let prev = previous, prev.maxY > ink.minY + 0.5 {
                        problems.append("\(name) ص\(p) س\(ll.line.line): تداخل مع السطر السابق بمقدار \(Int(prev.maxY - ink.minY))")
                    }
                    previous = ink
                }
                if p > 2 { sizes.insert(Int((L.fontSize * 10).rounded())) }
            }
            // حجم خط متقارب بين الصفحات (لا قفزات كبيرة عند التقليب)
            if let mn = sizes.min(), let mx = sizes.max() {
                XCTAssertGreaterThan(Double(mn) / Double(mx), 0.75, "\(name): تفاوت كبير في حجم الخط بين الصفحات")
            }
        }
        XCTAssertTrue(problems.isEmpty, "\(problems.count) مشكلة: \(problems.prefix(30))")
    }

    /// محاذاة التطويل: لا يتغير حرف، وفراغات معتدلة، وكل الأسطر بعرض كامل تقريباً، على كل الأجهزة
    func testKashidaJustificationPreservesTextAndFillsLines() {
        var problems: [String] = []
        for (name, container, spread) in Self.devices {
            let size = MushafPageView.pageSize(in: container, inSpread: spread).size
            var total = 0, notFull = 0, maxGapEm: CGFloat = 0
            for p in 3...604 {
                let L = MushafPageLayout.make(page: p, lines: store.lines(page: p), size: size)
                for ll in L.lines where ll.line.kind == .text {
                    total += 1
                    let official = MushafPageLayout.trimmed(ll.line.text)
                    // ١) إزالة التطويل تعيد السطر الرسمي حرفياً
                    let stripped = KashidaJustifier.strip(ll.displayText, inserts: ll.kashidaInserts)
                    if stripped.map({ Array($0.unicodeScalars) }) != Array(official.unicodeScalars) { problems.append("\(name) ص\(p) س\(ll.line.line): نص العرض يختلف عن الرسمي") }
                    // ٣) لا تطويل في لفظ الجلالة ولا بين لام وألف ولا ملاصق لفراغ
                    let d = ll.displayText
                    // المضاف دائماً داخل الكلمة: لا يسبق فراغاً ولا يليه
                    for (o, n) in ll.kashidaInserts where n > 0 {
                        let ns = official as NSString
                        if o <= 0 || o >= ns.length || ns.character(at: o) == 0x20 || ns.character(at: o - 1) == 0x20 {
                            problems.append("\(name) ص\(p) س\(ll.line.line): تطويل في طرف كلمة")
                        }
                    }
                    let ow = official.split(separator: " "), dw = d.split(separator: " ")
                    if ow.count == dw.count {
                        for (o, x) in zip(ow, dw) where o.unicodeScalars.contains(where: { $0.value == 0x06E4 }) && x.count != o.count {
                            problems.append("\(name) ص\(p): تطويل في كلمة فيها خط السجدة")
                        }
                    } else { problems.append("\(name) ص\(p) س\(ll.line.line): عدد الكلمات تغيّر") }
                    // ٤) الفراغ بين الكلمات معتدل
                    let spaces = CGFloat(official.filter { $0 == " " }.count)
                    if spaces > 0 {
                        let unjustified = MushafPageLayout.width(MushafPageLayout.line(ll.displayText, size: ll.fontSize))
                        let gap = (ll.width - unjustified) / spaces / ll.fontSize
                        maxGapEm = max(maxGapEm, gap)
                        if gap > 0.62 { problems.append("\(name) ص\(p) س\(ll.line.line): فراغ \(gap)em") }
                    }
                    if ll.width < ll.rowRect.width - 1 { notFull += 1 }
                    // ٥) حد التطويل في الكلمة الواحدة
                    for (o, x) in zip(official.split(separator: " "), d.split(separator: " "))
                    where x.unicodeScalars.count - o.unicodeScalars.count > 6 {
                        problems.append("\(name) ص\(p) س\(ll.line.line): تطويل زائد في كلمة")
                    }
                }
            }
            // الأسطر غير الممتلئة هي الأسطر القصيرة جداً فقط (آخر المصحف)
            XCTAssertLessThanOrEqual(notFull, 30, "\(name): \(notFull) سطر غير ممتلئ من \(total)")
            XCTAssertLessThanOrEqual(maxGapEm, 0.62, "\(name): أقصى فراغ \(maxGapEm)em")
        }
        XCTAssertTrue(problems.isEmpty, "\(problems.count) مشكلة: \(problems.prefix(20))")
    }

    /// وحدات محرك التطويل: لا تطويل في لفظ الجلالة، ولا بين اللام والألف، ولا بعد حرف لا يتصل بما بعده
    func testKashidaCandidateRules() {
        func cands(_ w: String) -> [KashidaJustifier.Candidate] {
            KashidaJustifier.candidates(KashidaJustifier.clusters(Substring(w).unicodeScalars, startOffset: 0))
        }
        XCTAssertTrue(cands("ٱللَّهِ").isEmpty, "لفظ الجلالة")
        XCTAssertTrue(cands("لِلَّهِ").isEmpty, "لفظ الجلالة")
        XCTAssertTrue(cands("دَارُ").isEmpty, "حروف لا تتصل بما بعدها")
        let sala = "ٱلصَّلَوٰةَ"
        let offs = cands(sala).map(\.offset)
        let ns = sala as NSString
        for o in offs {
            // الموضع بعد حرف أساس وكل حركاته، وليس قبل حركة
            if o < ns.length, let u = Unicode.Scalar(ns.character(at: o)) {
                XCTAssertNotEqual(u.properties.generalCategory, .nonspacingMark, "التطويل لا يفصل الحركة عن حرفها")
            }
        }
        XCTAssertFalse(offs.isEmpty)
        // لا تطويل بين اللام والألف (لام ألف)
        XCTAssertTrue(cands("لَا").isEmpty, "لا تطويل بين اللام والألف")
        XCTAssertTrue(KashidaJustifier.insertionOrder("يَخِرُّونَۤ لِلۡأَذۡقَانِۤ").isEmpty, "لا تطويل في كلمات خط السجدة")
        XCTAssertTrue(cands("ٱلۡأَرۡضِ").allSatisfy { $0.offset != ("ٱلۡ" as NSString).length }, "لا تطويل بين اللام والألف")
    }

    /// كل آية في الصفحة يمكن لمسها وتظليلها
    func testEveryAyahIsTappableAndHighlightable() {
        let size = CGSize(width: 393, height: 660)
        for p in 1...604 {
            let L = MushafPageLayout.make(page: p, lines: store.lines(page: p), size: size)
            for a in store.ayat(page: p) {
                let rects = L.highlightRects(for: a.id)
                XCTAssertFalse(rects.isEmpty, "الآية \(a.sura):\(a.aya) بلا موضع في الصفحة \(p)")
                if let r = rects.first {
                    XCTAssertEqual(L.ayahID(at: CGPoint(x: r.midX, y: r.midY)), a.id, "لمس الآية \(a.sura):\(a.aya)")
                }
            }
        }
    }

    /// رسم فعلي لكل صفحة (نهاراً) وعيّنة ليلاً، والتأكد من ظهور الحبر في كل سطر
    func testDrawEveryPageProducesInkInEveryLine() {
        let size = CGSize(width: 393, height: 660)
        let format = UIGraphicsImageRendererFormat()
        format.preferredRange = .standard
        format.opaque = false
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        for style in [UIUserInterfaceStyle.light, .dark] {
            let trait = UITraitCollection(userInterfaceStyle: style)
            for p in stride(from: 1, through: 604, by: style == .light ? 1 : 9) {
                let v = MushafCanvasView(frame: CGRect(origin: .zero, size: size))
                v.overrideUserInterfaceStyle = style
                v.layout = MushafPageLayout.make(page: p, lines: store.lines(page: p), size: size)
                v.footer = PageFooter(juz: "الجزء", suraName: "", pageNumber: ArabicNumber.string(p))
                var image: UIImage?
                trait.performAsCurrent { image = renderer.image { _ in v.draw(v.bounds) } }
                guard let cg = image?.cgImage else { return XCTFail("تعذر الرسم ص\(p)") }
                for ll in v.layout!.lines where ll.line.kind != .header {
                    XCTAssertTrue(Self.hasInk(cg, in: ll.inkRect), "السطر \(ll.line.line) في الصفحة \(p) لم يُرسم (\(style == .dark ? "ليلي" : "نهاري"))")
                }
            }
        }
    }

    func testSegmentsAreOrderedAndNonOverlapping() {
        for p in 1...604 {
            for l in store.lines(page: p) where l.kind == .text {
                let segs = QuranStore.segments(for: l)
                XCTAssertFalse(segs.isEmpty)
                for (x, y) in zip(segs, segs.dropFirst()) {
                    XCTAssertEqual(y.ayahID, x.ayahID + 1)
                    XCTAssertLessThanOrEqual(NSMaxRange(x.range), y.range.location)
                }
                XCTAssertLessThanOrEqual(NSMaxRange(segs.last!.range), (l.text as NSString).length)
            }
        }
    }

    private static func hasInk(_ cg: CGImage, in rect: CGRect) -> Bool {
        guard let data = cg.dataProvider?.data, let ptr = CFDataGetBytePtr(data) else { return false }
        let bpr = cg.bytesPerRow, bpp = cg.bitsPerPixel / 8
        let r = rect.integral.intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard !r.isNull else { return false }
        var y = Int(r.minY)
        while y < Int(r.maxY) {
            var x = Int(r.minX)
            while x < Int(r.maxX) {
                if ptr[y * bpr + x * bpp + 3] > 60 { return true }   // قناة الشفافية
                x += 2
            }
            y += 2
        }
        return false
    }

    /// زخرفة اسم السورة: اسم كل سورة في كل صفحة يتسع داخل اللوحة الوسطى دون أن تلمسه نجوم الجانبين
    func testSuraHeaderNameFitsInsideOrnamentPanel() {
        var checked = 0
        for (name, size, _) in Self.devices {
            for p in 1...604 {
                let L = MushafPageLayout.make(page: p, lines: store.lines(page: p), size: size)
                for ll in L.lines where ll.line.kind == .header {
                    let r = ll.rowRect.insetBy(dx: 0, dy: ll.rowRect.height * 0.09)
                    let h = r.height
                    let textWidth = CGFloat(CTLineGetTypographicBounds(ll.ctLine, nil, nil, nil))
                    let panelW = min(r.width - 2 * h, max(textWidth + h * 1.1, r.width * 0.42))
                    XCTAssertGreaterThanOrEqual(panelW, textWidth + h * 0.4, "\(name) ص\(p): اسم السورة أعرض من لوحته")
                    let textMinX = ll.origin.x
                    let textMaxX = ll.origin.x + textWidth
                    XCTAssertGreaterThanOrEqual(textMinX, r.midX - panelW / 2 - 0.5, "\(name) ص\(p): الاسم خارج اللوحة")
                    XCTAssertLessThanOrEqual(textMaxX, r.midX + panelW / 2 + 0.5, "\(name) ص\(p): الاسم خارج اللوحة")
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThanOrEqual(checked, 114 * Self.devices.count, "كل رؤوس السور فُحصت")
    }
}
