import XCTest
@testable import Quran

/// خطوط صفحات المصحف تُنزَّل أول مرة: الملف المنشور يُفك ضغطه ويطابق بصمته، والملف التالف يُرفض
final class FontDownloadTests: XCTestCase {
    func testPublishedFontDownloadsDecompressesAndMatchesHash() async throws {
        let pf = PageFonts.shared
        XCTAssertTrue(pf.isAvailable)
        XCTAssertEqual(pf.fontNames.count, 47)
        let name = "QCF4_Hafs_01"
        let url = FontDownloader.baseURL.appendingPathComponent("\(name).ttf.xz")
        let (data, resp) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((resp as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertLessThan(data.count, 2_500_000, "الملف المنزَّل مضغوط")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertTrue(pf.install(name: name, compressed: data, into: dir))
        let ttf = try Data(contentsOf: dir.appendingPathComponent("\(name).ttf"))
        XCTAssertEqual(PageFonts.sha256(ttf), pf.expectedHashes[name])
        // ملف تالف أو لخط آخر: لا يُحفظ
        var bad = data; bad[bad.count / 2] ^= 0xFF
        let dir2 = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertFalse(pf.install(name: name, compressed: bad, into: dir2))
        XCTAssertFalse(pf.install(name: "QCF4_Hafs_02", compressed: data, into: dir2))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir2.appendingPathComponent("QCF4_Hafs_02.ttf").path))
    }

    func testAllPublishedFontsExist() async throws {
        for name in PageFonts.shared.fontNames {
            var req = URLRequest(url: FontDownloader.baseURL.appendingPathComponent("\(name).ttf.xz"))
            req.httpMethod = "HEAD"
            let (_, resp) = try await URLSession.shared.data(for: req)
            XCTAssertEqual((resp as? HTTPURLResponse)?.statusCode, 200, name)
        }
    }

    /// حزمة التطبيق لا تحمل خطوط الصفحات (حتى يبقى حجمها صغيراً)
    func testAppBundleDoesNotShipPageFonts() {
        let dir = Bundle.main.resourceURL!.appendingPathComponent("QCF4")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
    }
}
