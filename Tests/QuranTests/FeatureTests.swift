import XCTest
@testable import Quran

final class HijriTests: XCTestCase {
    func testHijriCalendarAvailable() {
        let c = Calendar(identifier: .islamicUmmAlQura)
        var g = Calendar(identifier: .gregorian)
        g.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        // 1 رمضان 1447 هـ = 18 فبراير 2026 وفق أم القرى
        let d = g.date(from: DateComponents(year: 2026, month: 2, day: 18, hour: 12))!
        let h = c.dateComponents(in: g.timeZone, from: d)
        XCTAssertEqual(h.year, 1447)
        XCTAssertEqual(h.month, 9)
        XCTAssertEqual(h.day, 1)
    }
}

@MainActor
final class UserStoreTests: XCTestCase {
    private func makeStore() throws -> UserStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("user-\(UUID().uuidString).sqlite")
        return try UserStore(url: url)
    }

    private var sampleAyah: Ayah {
        Ayah(id: 262, sura: 2, aya: 255, text: "-", page: 42, juz: 3, rubMark: false, sajda: false, sha256: "")
    }

    func testBookmarksAndFavorites() throws {
        let s = try makeStore()
        s.addBookmark(ayah: sampleAyah, title: "آية الكرسي")
        XCTAssertEqual(s.bookmarks.count, 1)
        XCTAssertEqual(s.bookmarks.first?.page, 42)
        s.removeBookmark(s.bookmarks[0].id)
        XCTAssertTrue(s.bookmarks.isEmpty)
        s.toggleFavorite(262)
        XCTAssertTrue(s.isFavorite(262))
        s.toggleFavorite(262)
        XCTAssertFalse(s.isFavorite(262))
    }

    func testReadingLogStreakAndKhatma() throws {
        let s = try makeStore()
        s.startKhatma(targetDays: 30)
        let k = try XCTUnwrap(s.activeKhatma)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        s.logPageRead(1, at: yesterday)
        s.logPageRead(2)
        s.logPageRead(2)   // لا تُحسب الصفحة مرتين في اليوم نفسه
        XCTAssertEqual(s.pagesRead(on: Date()), 1)
        XCTAssertEqual(s.streak(), 2)
        XCTAssertEqual(s.khatmaProgress(k), 1, "الصفحة المقروءة قبل بدء الختمة لا تُحتسب")
        for p in 1...604 { s.logPageRead(p) }
        XCTAssertNil(s.activeKhatma, "اكتملت الختمة")
        XCTAssertEqual(s.khatmas.filter { $0.finished != nil }.count, 1)
    }

    func testHifzSpacedRepetition() throws {
        let s = try makeStore()
        s.addHifz(sura: 67, from: 1, to: 5)
        var item = try XCTUnwrap(s.hifz.first)
        XCTAssertLessThanOrEqual(item.due, Date())
        s.review(item, grade: .good)
        item = s.hifz[0]
        XCTAssertEqual(item.reps, 1)
        XCTAssertEqual(item.intervalDays, 1)
        s.review(item, grade: .good)
        item = s.hifz[0]
        XCTAssertEqual(item.intervalDays, 3)
        s.review(item, grade: .again)
        item = s.hifz[0]
        XCTAssertEqual(item.reps, 0)
        XCTAssertLessThan(item.ease, 2.5)
    }

}

final class AudioTests: XCTestCase {
    func testFileNamingAndQueue() {
        XCTAssertEqual(AudioPaths.fileName(sura: 2, aya: 255), "002255.mp3")
        XCTAssertEqual(AudioPaths.remoteURL(reciter: Reciter.all[0], sura: 1, aya: 1).absoluteString,
                       "https://everyayah.com/data/Alafasy_128kbps/001001.mp3")
        let q2 = AudioPlayer.buildQueue(sura: 2, from: 1, to: 5, store: nil)
        XCTAssertEqual(q2.count, 6)
        XCTAssertTrue(q2[0].isBasmala)
        XCTAssertFalse(AudioPlayer.buildQueue(sura: 9, from: 1, to: 3, store: nil)[0].isBasmala)
        XCTAssertFalse(AudioPlayer.buildQueue(sura: 1, from: 1, to: 7, store: nil)[0].isBasmala)
        XCTAssertFalse(AudioPlayer.buildQueue(sura: 2, from: 3, to: 3, store: nil)[0].isBasmala)
    }

    /// التحقق من أن روابط التلاوات حقيقية وتعمل لكل قارئ
    func testReciterURLsAreReal() async throws {
        for r in Reciter.all {
            for (s, a) in [(1, 1), (114, 6)] {
                var req = URLRequest(url: AudioPaths.remoteURL(reciter: r, sura: s, aya: a))
                req.httpMethod = "HEAD"
                req.timeoutInterval = 20
                do {
                    let (_, resp) = try await URLSession.shared.data(for: req)
                    XCTAssertEqual((resp as? HTTPURLResponse)?.statusCode, 200, "\(r.id) \(s):\(a)")
                } catch let e as URLError where e.code == .notConnectedToInternet {
                    throw XCTSkip("لا يوجد اتصال بالإنترنت")
                }
            }
        }
    }

    @MainActor
    func testAudioPlayerDeallocates() {
        weak var weakPlayer: AudioPlayer?
        autoreleasepool {
            let p = AudioPlayer()
            weakPlayer = p
            p.stop()
        }
        let exp = expectation(description: "dealloc")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { exp.fulfill() }
        wait(for: [exp], timeout: 15)
        XCTAssertNil(weakPlayer, "تسرب في ذاكرة مشغل الصوت")
    }
}

final class PerformanceAndMemoryTests: XCTestCase {
    func testIntegrityVerificationPerformance() {
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            if case .failed(let m, _) = IntegrityEngine.verify() { XCTFail(m) }
        }
    }

    func testPageLoadingPerformance() throws {
        let store = try QuranStore(directory: XCTUnwrap(IntegrityEngine.dataDirectory))
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric(), XCTCPUMetric()]) {
            for p in 1...604 {
                let lines = store.lines(page: p)
                _ = MushafPageLayout.make(page: p, lines: lines, size: CGSize(width: 393, height: 660))
                _ = store.ayat(page: p)
            }
        }
    }

    func testStoresDeallocate() throws {
        weak var weakStore: QuranStore?
        try autoreleasepool {
            let s = try QuranStore(directory: XCTUnwrap(IntegrityEngine.dataDirectory))
            _ = s.lines(page: 1)
            weakStore = s
        }
        XCTAssertNil(weakStore, "تسرب في ذاكرة مستودع النص")
    }

    func testSearchPerformance() throws {
        let store = try QuranStore(directory: XCTUnwrap(IntegrityEngine.dataDirectory))
        measure { _ = store.search("الله") }
    }
}

/// فهرس الصفحات وتصنيف مكية/مدنية
final class PagesIndexTests: XCTestCase {
    func testRevelationClassificationMatchesMadinahMushaf() throws {
        guard case .verified(_, _, let store) = IntegrityEngine.verify() else { return XCTFail("فشل التحقق") }
        XCTAssertEqual(store.suras.filter { !$0.isMeccan }.count, 28)
        XCTAssertEqual(store.suras.filter { $0.isMeccan }.count, 86)
        XCTAssertTrue(store.suras[0].isMeccan)          // الفاتحة
        XCTAssertFalse(store.suras[1].isMeccan)         // البقرة
        XCTAssertFalse(store.suras[12].isMeccan)        // الرعد مدنية في مصحف المدينة
        XCTAssertTrue(store.suras[113].isMeccan)        // الناس
    }

    func testPageEntriesCoverAll604PagesInOrder() throws {
        guard case .verified(_, _, let store) = IntegrityEngine.verify() else { return XCTFail("فشل التحقق") }
        let e = store.pageEntries()
        XCTAssertEqual(e.map(\.id), Array(1...604))
        XCTAssertEqual(e[0].sura.id, 1)
        XCTAssertEqual(e[1].sura.id, 2)
        XCTAssertEqual(e[105].sura.id, 5, "صفحة ١٠٦ تبدأ فيها المائدة")
        XCTAssertEqual(e[104].sura.id, 4, "صفحة ١٠٥ من النساء")
        XCTAssertEqual(e[603].sura.id, 112, "الصفحة الأخيرة تبدأ فيها الإخلاص")
        XCTAssertEqual(e[603].juz, 30)
        XCTAssertEqual(e[0].juz, 1)
        // كل سورة تظهر في صفحة بدايتها
        for s in store.suras { XCTAssertTrue(e[s.startPage - 1].sura.startPage == s.startPage) }
        // الجزء لا يتناقص
        XCTAssertEqual(zip(e, e.dropFirst()).filter { $0.0.juz > $0.1.juz }.count, 0)
    }

    /// فتح فهارس الصفحات والأجزاء يجب أن يكون سريعاً
    func testIndexQueriesAreFastAndCorrect() throws {
        guard case .verified(_, _, let store) = IntegrityEngine.verify() else { return XCTFail("فشل التحقق") }
        let t0 = Date()
        let juz = store.juzList()
        let pages = store.pageEntries()
        let marks = store.rubMarks()
        let elapsed = Date().timeIntervalSince(t0)
        XCTAssertEqual(juz.count, 30)
        XCTAssertEqual(juz.map(\.id), Array(1...30))
        XCTAssertEqual(juz[3].start.sura, 3); XCTAssertEqual(juz[3].start.aya, 93)
        XCTAssertEqual(pages.count, 604)
        XCTAssertFalse(marks.isEmpty)
        XCTAssertLessThan(elapsed, 1.5, "الفهارس أبطأ من المتوقع: \(elapsed) ثانية")
        let t1 = Date()
        _ = store.juzList(); _ = store.pageEntries()
        XCTAssertLessThan(Date().timeIntervalSince(t1), 0.1, "المرة الثانية من الذاكرة")
    }
}

/// أذكار حصن المسلم داخل التطبيق
final class AdhkarDataTests: XCTestCase {
    func testImportedAdhkarLoadAndQuranRangesAreValid() throws {
        guard case .verified(_, _, let store) = IntegrityEngine.verify() else { return XCTFail("فشل التحقق") }
        let f = try XCTUnwrap(AdhkarCatalog.importedFile, "ملف الأذكار غير موجود أو تالف")
        let cats = Dictionary(uniqueKeysWithValues: f.categories.map { ($0.id, $0) })
        XCTAssertEqual(cats["morning"]?.items.count, 25)
        XCTAssertEqual(cats["evening"]?.items.count, 23)
        XCTAssertEqual(f.corrections.count, 3)
        for c in f.categories {
            for it in c.items {
                XCTAssertGreaterThan(it.count, 0)
                if let r = it.quran {
                    XCTAssertEqual(store.ayat(sura: r.sura, from: r.from, to: r.to).count, r.to - r.from + 1)
                } else {
                    XCTAssertFalse((it.text ?? "").isEmpty)
                }
            }
        }
        // أذكار الصباح والمساء تأتي من الكتاب بدل القائمة القرآنية المختصرة
        XCTAssertEqual(AdhkarCatalog.all.first { $0.id == "morning" }?.items.count, 25)
        XCTAssertEqual(Set(AdhkarCatalog.all.map(\.id)).count, AdhkarCatalog.all.count, "لا تكرار للأقسام")
    }
}

/// وضوح نص المصحف في الوضعين
final class ContrastTests: XCTestCase {
    private func lum(_ c: UIColor) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        func f(_ x: CGFloat) -> CGFloat { x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }
    func testQuranTextContrastOnPage() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let tc = UITraitCollection(userInterfaceStyle: style)
            let t = lum(Palette.quranText.resolvedColor(with: tc)), s = lum(Palette.pageSurface.resolvedColor(with: tc))
            let ratio = (max(t, s) + 0.05) / (min(t, s) + 0.05)
            XCTAssertGreaterThanOrEqual(ratio, 15, "تباين نص المصحف \(style == .dark ? "ليلاً" : "نهاراً"): \(ratio)")
        }
    }
}
