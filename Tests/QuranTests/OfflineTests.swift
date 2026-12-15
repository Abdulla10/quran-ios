import XCTest
@testable import Quran

/// يمنع أي اتصال شبكي ويسجّله، للتأكد من أن القرآن يعمل كاملاً دون إنترنت.
final class NetworkBlocker: URLProtocol {
    static var attempts: [URL] = []
    override class func canInit(with request: URLRequest) -> Bool {
        if let u = request.url { attempts.append(u) }
        return true
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

final class OfflineTests: XCTestCase {
    override func setUp() {
        NetworkBlocker.attempts = []
        URLProtocol.registerClass(NetworkBlocker.self)
    }

    override func tearDown() {
        URLProtocol.unregisterClass(NetworkBlocker.self)
    }

    func testWholeQuranWorksWithoutNetwork() throws {
        guard case .verified(_, _, let store) = IntegrityEngine.verify() else { return XCTFail("فشل التحقق دون إنترنت") }
        for p in 1...604 { XCTAssertFalse(store.lines(page: p).isEmpty) }
        XCTAssertEqual(try store.allAyat().count, 6236)
        XCTAssertFalse(store.search("الرحمن").isEmpty)
        XCTAssertEqual(store.juzList().count, 30)
        XCTAssertTrue(NetworkBlocker.attempts.isEmpty, "محاولات اتصال غير متوقعة: \(NetworkBlocker.attempts)")
    }

    func testAllQuranResourcesAreInsideTheAppBundle() throws {
        let dir = try XCTUnwrap(IntegrityEngine.dataDirectory)
        XCTAssertTrue(dir.isFileURL)
        XCTAssertTrue(dir.path.hasPrefix(Bundle.main.bundlePath))
        for f in ["quran.sqlite", "search.sqlite", "manifest.json"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(f).path), f)
        }
        XCTAssertNotNil(Bundle.main.url(forResource: "QuranHafs", withExtension: "ttf"))
    }

    /// السور المحمّلة تُشغَّل من الملف المحلي لا من الإنترنت
    func testDownloadedRecitationPlaysFromLocalFile() throws {
        let r = Reciter.all[0]
        let local = AudioPaths.localURL(reciter: r, sura: 114, aya: 6)
        let existed = FileManager.default.fileExists(atPath: local.path)
        if !existed {
            XCTAssertEqual(AudioPaths.playableURL(reciter: r, sura: 114, aya: 6).scheme, "https", "غير المحمّل يُشغَّل من الرابط")
            try Data([0]).write(to: local)
        }
        defer { if !existed { try? FileManager.default.removeItem(at: local) } }
        let url = AudioPaths.playableURL(reciter: r, sura: 114, aya: 6)
        XCTAssertTrue(url.isFileURL)
        XCTAssertEqual(url, local)
    }

    @MainActor
    func testDownloadFailureIsReportedNotCrashing() async {
        let d = AudioDownloader()
        let r = Reciter.all[0]
        // سورة لم تُحمَّل والشبكة محجوبة: يجب أن يظهر خطأ واضح
        let before = d.downloadedCount(reciter: r, sura: 108, ayahCount: 3)
        await d.download(reciter: r, sura: 108, ayahCount: 3)
        if before < 3 {
            XCTAssertNotNil(d.failures[AudioDownloader.key(r, 108)])
        }
    }
}
