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
        ("iPhone SE ملء الشاشة", CGSize(width: 375, height: 647), false),
        ("iPhone 16 ملء الشاشة", CGSize(width: 393, height: 759), false),
        ("iPhone 16 Pro Max ملء الشاشة", CGSize(width: 440, height: 860), false),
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
    /// خط المصحف على الآيفون بأكبر حجم يسمح به عرض الشاشة (هوامش رفيعة): لا يقل عن ٢١٫٥ نقطة على آيفون 16
    func testPhoneFontIsLarge() {
        let L = MushafPageLayout.make(page: 108, lines: store.lines(page: 108), size: CGSize(width: 393, height: 759))
        XCTAssertGreaterThanOrEqual(L.fontSize, 21.5, "حجم الخط \(L.fontSize)")
    }

    func testNoClippingNoOverlapOnAllPagesAndDevices() {
        var problems: [String] = []
        for (name, container, spread) in Self.devices {
            let size = MushafPageView.pageSize(in: container, inSpread: spread).size
            var sizes = Set<Int>()
            for p in 1...604 {
                let L = MushafPageLayout.make(page: p, lines: store.lines(page: p), size: size)
                let canvas = CGRect(origin: .zero, size: size)
                var previous: (line: LaidOutLine, ink: CGRect)?
                for ll in L.lines {
                    let ink = ll.inkRect
                    if !canvas.contains(ink) { problems.append("\(name) ص\(p) س\(ll.line.line): خارج حدود الصفحة") }
                    // الحبر لا يلمس خط الإطار الذهبي الداخلي (على بعد 3.5 نقطة من الإطار الخارجي)
                    if ink.minX < L.frameRect.minX + 4 || ink.maxX > L.frameRect.maxX - 4 {
                        problems.append("\(name) ص\(p) س\(ll.line.line): يلمس الإطار أفقياً")
                    }
                    if ink.maxY > L.footerRect.minY + 0.5 { problems.append("\(name) ص\(p) س\(ll.line.line): يدخل في التذييل") }
                    if ll.line.kind == .text, ll.width > ll.rowRect.width + 0.5 {
                        problems.append("\(name) ص\(p) س\(ll.line.line): أعرض من السطر")
                    }
                    if let prev = previous, prev.ink.maxY > ink.minY + 0.5 {
                        // أسطر خط الصفحة متداخلة رأسياً بالتصميم كما في المطبوع: الفحص هنا بالنقاط الفعلية لا بالمستطيلات
                        if !(prev.line.usesPageFont && ll.usesPageFont) || Self.inkCollides(prev.line, ll) {
                            problems.append("\(name) ص\(p) س\(ll.line.line): تداخل مع السطر السابق")
                        }
                    }
                    previous = (ll, ink)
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

    /// هل يلمس حبرُ سطرين حبرَ بعضهما؟ يُرسم كل سطر وحده في منطقة التداخل بدقة مضاعفة وتُقارن النقاط
    static func inkCollides(_ a: LaidOutLine, _ b: LaidOutLine, scale: CGFloat = 3, threshold: UInt8 = 40) -> Bool {
        let ia = a.inkRect, ib = b.inkRect
        let region = CGRect(x: min(ia.minX, ib.minX), y: max(ia.minY, ib.minY),
                            width: max(ia.maxX, ib.maxX) - min(ia.minX, ib.minX),
                            height: min(ia.maxY, ib.maxY) - max(ia.minY, ib.minY))
        guard region.height > 0, region.width > 0 else { return false }
        let w = Int(ceil(region.width * scale)) + 2, h = Int(ceil(region.height * scale)) + 2
        func mask(_ ll: LaidOutLine) -> [UInt8] {
            var buf = [UInt8](repeating: 0, count: w * h)
            buf.withUnsafeMutableBytes { raw in
                let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
                ctx.translateBy(x: 0, y: CGFloat(h))
                ctx.scaleBy(x: scale, y: -scale)
                ctx.translateBy(x: -region.minX, y: -region.minY)
                ctx.setFillColor(gray: 1, alpha: 1)
                ctx.textMatrix = .identity
                ctx.translateBy(x: ll.origin.x, y: ll.origin.y)
                ctx.scaleBy(x: 1, y: -1)
                ctx.textPosition = .zero
                CTLineDraw(ll.ctLine, ctx)
            }
            return buf
        }
        let ma = mask(a), mb = mask(b)
        for i in 0..<(w * h) where ma[i] > threshold && mb[i] > threshold { return true }
        return false
    }

    /// كل صفحات المصحف تُرسم بخط صفحتها الرسمي، وكل سطر يطابق آيات السطر في النص الرسمي بالترتيب
    func testAllPagesUsePageFontAndMatchOfficialAyat() throws {
        let pf = PageFonts.shared
        XCTAssertTrue(pf.isAvailable, "خريطة خطوط الصفحات غير موجودة أو ناقصة")
        for n in pf.fontNames { XCTAssertTrue(pf.verifyFont(named: n), "الخط \(n) غير مطابق لبصمته SHA-256") }
        let size = CGSize(width: 393, height: 620)
        var glyphs = 0, ends = 0
        for p in 1...604 {
            let L = MushafPageLayout.make(page: p, lines: store.lines(page: p), size: size)
            for ll in L.lines where ll.line.kind == .text {
                XCTAssertTrue(ll.usesPageFont, "ص\(p) س\(ll.line.line): لم يُرسم بخط الصفحة")
                // آيات السطر بالترتيب = آيات السطر في النص الرسمي
                let official = QuranStore.segments(for: ll.line).map(\.ayahID)
                XCTAssertEqual(ll.segments.map(\.ayahID), official, "ص\(p) س\(ll.line.line): آيات السطر لا تطابق الرسمي")
                // عدد نهايات الآيات في السطر = عدد علامات ۝ في السطر الرسمي
                ends += ll.line.text.unicodeScalars.filter { $0.value == 0x06DD }.count
                glyphs += ll.glyphCount
                // لا رسم فارغ
                for run in CTLineGetGlyphRuns(ll.ctLine) as! [CTRun] {
                    let n = CTRunGetGlyphCount(run)
                    var gs = [CGGlyph](repeating: 0, count: n)
                    CTRunGetGlyphs(run, CFRange(location: 0, length: n), &gs)
                    XCTAssertFalse(gs.contains(0), "ص\(p) س\(ll.line.line): رمز بلا رسم")
                }
            }
        }
        XCTAssertEqual(ends, 6236)
        XCTAssertEqual(glyphs, 83883, "عدد الرموز المرسومة يطابق تقرير الاستيراد")
    }

    /// لا فراغات مبالغ فيها: الكلمات مرسومة بعرضها المطبوع، والزيادة الموزعة على المسافات صغيرة جداً
    func testPageFontWordSpacingIsNatural() {
        for (name, container, spread) in Self.devices {
            let size = MushafPageView.pageSize(in: container, inSpread: spread).size
            var maxGap: CGFloat = 0, centered = 0
            for p in 3...604 {
                let L = MushafPageLayout.make(page: p, lines: store.lines(page: p), size: size)
                guard let font = PageFonts.shared.font(for: p, size: L.fontSize) else { continue }
                for ll in L.lines where ll.line.kind == .text && ll.usesPageFont {
                    let gl = PageFonts.shared.page(p)!.lines[ll.line.line]!
                    let natural = MushafPageLayout.width(MushafPageLayout.pageFontLine(gl.glyphs, font: font))
                    // سطر قصير في المطبوع: يُرسم بعرضه الطبيعي في الوسط (السطر المضيَّق قليلاً لإبعاد حبر طرفه عن الإطار ليس منها)
                    if ll.width <= natural + 0.5 && natural < ll.rowRect.width * 0.95 { centered += 1; continue }
                    let gap = (ll.width - natural) / CGFloat(max(1, gl.glyphs.count - 1)) / L.fontSize
                    maxGap = max(maxGap, gap)
                }
            }
            XCTAssertLessThanOrEqual(maxGap, 0.2, "\(name): أقصى زيادة بين كلمتين \(maxGap)em")
            XCTAssertLessThanOrEqual(centered, 25, "\(name): \(centered) سطر قصير في الوسط (المتوقع ١٩ تقريباً من المطبوع)")
        }
    }

    /// لا يُضاف حرف التطويل إلى أي نص يُعرض، ولا يتغير النص الرسمي
    func testNoArtificialTatweelAnywhere() throws {
        let size = CGSize(width: 393, height: 620)
        for p in 1...604 {
            let lines = store.lines(page: p)
            let L = MushafPageLayout.make(page: p, lines: lines, size: size)
            for ll in L.lines {
                if !ll.usesPageFont {
                    XCTAssertEqual(ll.displayText, MushafPageLayout.trimmed(ll.line.text), "ص\(p) س\(ll.line.line): نص العرض تغيّر")
                }
                XCTAssertEqual(ll.line.text, lines.first { $0.line == ll.line.line }?.text)
            }
        }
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

/// التقليب السلس: الصفحات المجاورة تُجهَّز في الخلفية، فعرضها بعد ذلك لا يحتاج حساباً ولا رسماً
final class PageCacheTests: XCTestCase {
    func testNeighbourPagesArePrerendered() throws {
        let store = try QuranStore(directory: XCTUnwrap(IntegrityEngine.dataDirectory))
        let size = CGSize(width: 393, height: 759)
        MushafPageCache.prefetch(around: 300, size: size, store: store, style: .light, scale: 3)
        let exp = expectation(description: "prefetch")
        DispatchQueue.global().asyncAfter(deadline: .now() + 8) { exp.fulfill() }
        wait(for: [exp], timeout: 10)
        for p in [298, 299, 301, 302] {
            let t0 = CFAbsoluteTimeGetCurrent()
            let L = MushafPageCache.layout(page: p, lines: store.lines(page: p), size: size)
            let img = MushafPageCache.image(layout: L, footer: MushafPageCache.footer(page: p, store: store), style: .light, scale: 3)
            let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
            XCTAssertLessThan(ms, 5, "ص\(p): \(ms)ms — يجب أن تكون جاهزة مسبقاً")
            XCTAssertEqual(img.size, size)
        }
    }
}
