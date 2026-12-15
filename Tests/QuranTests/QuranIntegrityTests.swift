import CryptoKit
import XCTest
@testable import Quran

/// اختبارات سلامة النص القرآني على كامل المصحف (6236 آية، 604 صفحات) دون استثناء.
final class QuranIntegrityTests: XCTestCase {
    static let kufi = [7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
                       112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
                       54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
                       14, 11, 11, 18, 12, 12, 30, 52, 52, 44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
                       29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
                       11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6]
    static let sajda: Set<String> = ["7:206", "13:15", "16:50", "17:109", "19:58", "22:18", "22:77", "25:60",
                                     "27:26", "32:15", "38:24", "41:38", "53:62", "84:21", "96:19"]

    var store: QuranStore!
    var manifest: QuranManifest!

    override func setUpWithError() throws {
        let dir = try XCTUnwrap(IntegrityEngine.dataDirectory, "مجلد البيانات القرآنية غير موجود في الحزمة")
        store = try QuranStore(directory: dir)
        manifest = try IntegrityEngine.loadManifest(from: dir)
    }

    func testRuntimeIntegrityEngineVerifiesAllFiles() {
        switch IntegrityEngine.verify() {
        case .verified(_, let checks, _):
            XCTAssertTrue(checks.allSatisfy(\.passed))
        case .failed(let msg, let checks):
            XCTFail("\(msg): \(checks.filter { !$0.passed }.map(\.name))")
        }
    }

    func testCountsAndOrder() throws {
        let ayat = try store.allAyat()
        XCTAssertEqual(ayat.count, 6236)
        XCTAssertEqual(store.suras.count, 114)
        XCTAssertEqual(Set(ayat.map { "\($0.sura):\($0.aya)" }).count, 6236, "آيات مكررة")
        for s in 1...114 {
            let list = ayat.filter { $0.sura == s }
            XCTAssertEqual(list.count, Self.kufi[s - 1], "عدد آيات السورة \(s)")
            XCTAssertEqual(list.map(\.aya), Array(1...Self.kufi[s - 1]), "ترتيب آيات السورة \(s)")
            XCTAssertEqual(store.sura(s)?.ayahCount, Self.kufi[s - 1])
        }
        XCTAssertEqual(ayat.map(\.id), Array(1...6236))
    }

    func testEveryAyahHashMatchesStoredHash() throws {
        let ayat = try store.allAyat()
        for a in ayat {
            XCTAssertEqual(IntegrityEngine.sha256(a.text), a.sha256, "تغيّر نص الآية \(a.sura):\(a.aya)")
            XCTAssertEqual(a.text.unicodeScalars.filter { $0.value == 0x06DD }.count, 1, "علامة نهاية الآية \(a.sura):\(a.aya)")
            XCTAssertFalse(a.text.contains("  "), "مسافة مزدوجة في \(a.sura):\(a.aya)")
            XCTAssertFalse(a.text.hasPrefix(" ") || a.text.hasSuffix(" "))
        }
        XCTAssertEqual(IntegrityEngine.sha256(ayat.map(\.text).joined(separator: "\n")), manifest.ayatCombinedSha256)
    }

    func testShareTextRemovesOnlyTheEndMark() throws {
        for a in try store.allAyat() {
            let t = a.textWithoutEndMark
            XCTAssertTrue(a.text.unicodeScalars.starts(with: t.unicodeScalars), "\(a.sura):\(a.aya)")
            XCTAssertFalse(t.unicodeScalars.contains { $0.value == 0x06DD })
            XCTAssertEqual(a.text.unicodeScalars.count - t.unicodeScalars.count, 2 + String(a.aya).count, "\(a.sura):\(a.aya)")
        }
    }

    func testSajdaPlaces() throws {
        let found = Set(try store.allAyat().filter(\.sajda).map { "\($0.sura):\($0.aya)" })
        XCTAssertEqual(found, Self.sajda)
        for a in try store.allAyat() { XCTAssertEqual(a.sajda, a.text.unicodeScalars.contains { $0.value == 0x06E9 }) }
    }

    func testPagesAndLines() {
        var ayahIDs = Set<Int>()
        for p in 1...604 {
            let lines = store.lines(page: p)
            XCTAssertFalse(lines.isEmpty, "الصفحة \(p) فارغة")
            XCTAssertEqual(lines.map(\.line), Array(1...lines.count), "ترقيم أسطر الصفحة \(p)")
            XCTAssertEqual(lines.count, p <= 2 ? 8 : 15, "عدد أسطر الصفحة \(p)")
            store.ayat(page: p).forEach { ayahIDs.insert($0.id) }
        }
        XCTAssertEqual(ayahIDs, Set(1...6236), "كل آية تظهر في صفحة")
    }

    func testJuzBoundaries() {
        let juz = store.juzList()
        XCTAssertEqual(juz.count, 30)
        XCTAssertEqual(juz.map(\.id), Array(1...30))
        XCTAssertEqual(juz.first?.start.ref, AyahRef(sura: 1, aya: 1))
        XCTAssertEqual(juz.last?.start.ref, AyahRef(sura: 78, aya: 1))
        for j in juz where j.start.aya != 1 {
            XCTAssertTrue(j.start.rubMark, "بداية الجزء \(j.id) تحمل علامة ۞ في النص الرسمي")
        }
    }

    func testBasmalaPlacement() {
        for s in store.suras {
            XCTAssertEqual(s.hasBasmala, !(s.id == 1 || s.id == 9), "البسملة للسورة \(s.id)")
            let header = (1...604).lazy.flatMap { self.store.lines(page: $0) }.first { $0.kind == .header && $0.sura == s.id }
            XCTAssertNotNil(header, "عنوان السورة \(s.id)")
        }
        // سطور البسملة كما في المصدر: مطابقة لنص الفاتحة عدا سورتي التين والقدر (رسم الوصل الرسمي)
        var different = Set<Int>()
        for p in 1...604 {
            for l in store.lines(page: p) where l.kind == .basmala && l.text != store.basmala { different.insert(l.sura) }
        }
        XCTAssertEqual(different, [95, 97])
    }

    /// كل حرف من كل آية يظهر في مقطع واحد صحيح عند العرض، فلا آيات مقطوعة ولا حروف ضائعة
    func testLineSegmentsReconstructEveryAyahExactly() throws {
        var pieces: [Int: [String]] = [:]
        for p in 1...604 {
            for line in store.lines(page: p) where line.kind == .text {
                let ns = line.text as NSString
                var covered = 0
                for seg in QuranStore.segments(for: line) {
                    pieces[seg.ayahID, default: []].append(ns.substring(with: seg.range))
                    covered += seg.range.length
                }
                XCTAssertGreaterThan(covered, 0, "سطر بلا آيات ص\(p)")
            }
        }
        for a in try store.allAyat() {
            var parts = try XCTUnwrap(pieces[a.id], "الآية \(a.sura):\(a.aya) غير معروضة")
            while parts[0].hasPrefix(" ") { parts[0].removeFirst() }
            XCTAssertEqual(parts.joined(), a.text, "إعادة تركيب الآية \(a.sura):\(a.aya)")
        }
    }

    func testSearchDataIsSeparateAndConsistent() throws {
        let dir = try XCTUnwrap(IntegrityEngine.dataDirectory)
        let db = try SQLiteDatabase(path: dir.appendingPathComponent("search.sqlite").path, readOnly: true)
        let plain = try db.query("SELECT id, plain, loose FROM search ORDER BY id") { ($0.int(0), $0.text(1), $0.text(2)) }
        let ayat = try store.allAyat()
        XCTAssertEqual(plain.count, 6236)
        for (a, (id, p, loose)) in zip(ayat, plain) {
            XCTAssertEqual(a.id, id)
            XCTAssertEqual(SearchNormalizer.normalize(a.text), p, "تطبيع البحث \(a.sura):\(a.aya)")
            XCTAssertEqual(SearchNormalizer.loose(a.text), loose, "البحث المرن \(a.sura):\(a.aya)")
            XCTAssertNotEqual(a.text, p, "النص الأصلي لا يُخزَّن في بيانات البحث")
        }
        let tables = try SQLiteDatabase(path: dir.appendingPathComponent("quran.sqlite").path, readOnly: true)
            .query("SELECT name FROM sqlite_master WHERE type='table'") { $0.text(0) }
        XCTAssertFalse(tables.contains("search"))
    }

    func testQuranDatabaseIsReadOnly() throws {
        let dir = try XCTUnwrap(IntegrityEngine.dataDirectory)
        let db = try SQLiteDatabase(path: dir.appendingPathComponent("quran.sqlite").path, readOnly: true)
        XCTAssertThrowsError(try db.execute("UPDATE ayah SET text='x' WHERE id=1"))
        XCTAssertThrowsError(try db.execute("DELETE FROM ayah"))
    }

    func testSearchFindsKnownAyat() {
        let fatiha2 = store.ayah(sura: 1, aya: 2)!
        XCTAssertTrue(store.search("الحمد لله رب العالمين").contains(fatiha2))
        XCTAssertTrue(store.search("ٱلۡحَمۡدُ لِلَّهِ").contains(fatiha2))
        XCTAssertTrue(store.search("قل هو الله احد").contains(store.ayah(sura: 112, aya: 1)!))
        let kursi = store.ayah(sura: 2, aya: 255)!
        XCTAssertTrue(store.search("الحي القيوم").contains(kursi))
        XCTAssertTrue(store.search("ا").isEmpty)
        XCTAssertEqual(store.searchCount("%_%"), 0)
    }
}
