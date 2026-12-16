import XCTest
@testable import Quran

final class PrayerAndQiblaTests: XCTestCase {
    private func hm(_ d: Date?, _ tz: TimeZone) -> String {
        guard let d else { return "nil" }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        let x = c.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", x.hour!, x.minute!)
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ tz: TimeZone) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func minutes(_ s: String) -> Int { let p = s.split(separator: ":"); return Int(p[0])! * 60 + Int(p[1])! }

    private func assertClose(_ got: String, _ expected: String, tol: Int = 3, _ label: String) {
        XCTAssertLessThanOrEqual(abs(minutes(got) - minutes(expected)), tol, "\(label): \(got) والمتوقع \(expected)")
    }

    /// مكة المكرمة، 21 يونيو 2026، أم القرى (مقارنة بتقويم أم القرى المنشور بفارق لا يتجاوز 3 دقائق)
    func testMakkahUmmAlQura() {
        let tz = TimeZone(identifier: "Asia/Riyadh")!
        let d = PrayerCalculator.calculate(date: date(2026, 6, 21, tz), latitude: 21.4225, longitude: 39.8262,
                                           timeZone: tz, method: .ummAlQura, asr: .standard)
        assertClose(hm(d.fajr, tz), "04:11", "الفجر")
        assertClose(hm(d.sunrise, tz), "05:39", "الشروق")
        assertClose(hm(d.dhuhr, tz), "12:23", "الظهر")
        assertClose(hm(d.asr, tz), "15:42", "العصر")
        assertClose(hm(d.maghrib, tz), "19:06", "المغرب")
        assertClose(hm(d.isha, tz), "20:36", "العشاء")
    }

    /// دبي، 15 ديسمبر 2026
    func testDubai() {
        let tz = TimeZone(identifier: "Asia/Dubai")!
        let d = PrayerCalculator.calculate(date: date(2026, 12, 15, tz), latitude: 25.2048, longitude: 55.2708,
                                           timeZone: tz, method: .dubai, asr: .standard)
        assertClose(hm(d.fajr, tz), "05:33", "الفجر")
        assertClose(hm(d.dhuhr, tz), "12:16", "الظهر")
        assertClose(hm(d.maghrib, tz), "17:32", "المغرب")
        let times = d.ordered.compactMap(\.1)
        XCTAssertEqual(times.count, 6)
        XCTAssertEqual(times, times.sorted(), "ترتيب المواقيت")
    }

    func testHanafiAsrIsLater() {
        let tz = TimeZone(identifier: "Asia/Karachi")!
        let day = date(2026, 3, 1, tz)
        let s = PrayerCalculator.calculate(date: day, latitude: 24.86, longitude: 67.0, timeZone: tz, method: .karachi, asr: .standard)
        let h = PrayerCalculator.calculate(date: day, latitude: 24.86, longitude: 67.0, timeZone: tz, method: .karachi, asr: .hanafi)
        XCTAssertGreaterThan(h.asr!, s.asr!)
    }

    func testHighLatitudeReturnsNilInsteadOfGarbage() {
        let tz = TimeZone(identifier: "Europe/Oslo")!
        let d = PrayerCalculator.calculate(date: date(2026, 6, 21, tz), latitude: 69.65, longitude: 18.96,
                                           timeZone: tz, method: .mwl, asr: .standard)
        XCTAssertNil(d.fajr)
        XCTAssertNotNil(d.dhuhr)
    }

    func testQiblaBearings() {
        XCTAssertEqual(Qibla.bearing(latitude: 51.5074, longitude: -0.1278), 119.0, accuracy: 1.0)  // لندن
        XCTAssertEqual(Qibla.bearing(latitude: 40.7128, longitude: -74.0060), 58.5, accuracy: 1.0) // نيويورك
        XCTAssertEqual(Qibla.bearing(latitude: 25.2048, longitude: 55.2708), 258.2, accuracy: 1.0) // دبي
        XCTAssertEqual(Qibla.distanceKm(latitude: 21.4225, longitude: 39.8262), 0, accuracy: 1)
    }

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

    func testTasbihPersists() throws {
        let s = try makeStore()
        s.setTasbih("سبحان الله", count: 33)
        XCTAssertEqual(s.tasbihCount("سبحان الله"), 33)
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
