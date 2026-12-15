import CoreText
import XCTest
@testable import Quran

/// اختبارات عرض الخط العربي على كل سطر من سطور المصحف الـ604 صفحة.
final class ArabicRenderingTests: XCTestCase {
    var store: QuranStore!
    var manifest: QuranManifest!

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

    /// بعد التشكيل الكامل لكل سطر: لا رسم فارغ (.notdef) ولا سطر بلا رسوم
    func testShapedLinesHaveNoNotdefGlyphs() {
        for p in 1...604 {
            for l in store.lines(page: p) {
                let a = NSAttributedString(string: l.text, attributes: [.font: QuranFont.ui(20)])
                let line = CTLineCreateWithAttributedString(a)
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

    /// كل سطر يتسع لعرض الشاشة بحجم الخط المحسوب (لا آيات مقطوعة) على أحجام آيفون وآيباد
    func testEveryLineFitsOnSupportedScreens() {
        for (w, h) in [(320.0, 460.0), (375.0, 560.0), (430.0, 760.0), (820.0, 1000.0)] {
            let width = CGFloat(w) - (w > 600 ? 80 : 28)
            let rowH = (CGFloat(h) - 34) / 15
            for p in 1...604 {
                let lines = store.lines(page: p)
                let fs = MushafPageView.fontSize(for: lines, width: width, rowHeight: rowH)
                XCTAssertGreaterThanOrEqual(fs, 10)
                for l in lines where l.kind != .header {
                    XCTAssertLessThanOrEqual(MushafLineUIView.naturalWidth(l.text, fontSize: fs), width + 0.5,
                                             "السطر \(l.line) في الصفحة \(p) لا يتسع لعرض \(w)")
                }
            }
        }
    }

    /// رسم فعلي لكل سطر من المصحف (وضعا النهار والليل) والتأكد من ظهور الحبر
    func testDrawEveryLineProducesInk() {
        let format = UIGraphicsImageRendererFormat()
        format.preferredRange = .standard
        format.opaque = false
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 360, height: 36), format: format)
        for style in [UIUserInterfaceStyle.light, .dark] {
            let trait = UITraitCollection(userInterfaceStyle: style)
            for p in stride(from: 1, through: 604, by: style == .light ? 1 : 7) {
                let lines = store.lines(page: p).filter { $0.kind != .header }
                let fs = MushafPageView.fontSize(for: lines, width: 360, rowHeight: 36)
                for l in lines {
                    let v = MushafLineUIView(frame: CGRect(x: 0, y: 0, width: 360, height: 36))
                    v.overrideUserInterfaceStyle = style
                    v.segments = QuranStore.segments(for: l)
                    v.fontSize = fs
                    v.text = l.text
                    var inked = false
                    trait.performAsCurrent {
                        let img = renderer.image { _ in v.draw(v.bounds) }
                        inked = Self.hasInk(img)
                    }
                    XCTAssertTrue(inked, "السطر \(l.line) في الصفحة \(p) لم يُرسم")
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

    private static func hasInk(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage, let data = cg.dataProvider?.data, let ptr = CFDataGetBytePtr(data) else { return false }
        let len = CFDataGetLength(data)
        var i = 3
        while i < len {
            if ptr[i] > 40 { return true }   // قناة الشفافية (alpha)
            i += 4
        }
        return false
    }
}
