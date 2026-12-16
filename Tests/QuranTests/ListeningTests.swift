import XCTest
@testable import Quran

/// اختبارات الاستماع: قوائم التشغيل، الاستكمال، السرعة، المؤقت، التنزيلات
@MainActor
final class ListeningTests: XCTestCase {

    func testQueueForSeveralSurasHasBasmalaPerSuraAndSegments() {
        let segs = [PlaybackSegment(sura: 112, from: 1, to: 4), PlaybackSegment(sura: 9, from: 1, to: 2), PlaybackSegment(sura: 113, from: 1, to: 5)]
        let q = AudioPlayer.buildQueue(segments: segs, store: nil)
        XCTAssertEqual(q.count, 1 + 4 + 2 + 1 + 5, "بسملة قبل الإخلاص والفلق، ولا بسملة قبل التوبة")
        XCTAssertTrue(q[0].isBasmala)
        XCTAssertEqual(q[0].segment, 0)
        XCTAssertEqual(q[5].sura, 9)
        XCTAssertFalse(q[5].isBasmala)
        XCTAssertEqual(q[7].segment, 2)
        XCTAssertTrue(q[7].isBasmala)
        XCTAssertEqual(q.last?.sura, 113)
        XCTAssertEqual(q.last?.aya, 5)
    }

    func testQueueUsesRealAyahIDs() throws {
        guard case .verified(_, _, let store) = IntegrityEngine.verify() else { return XCTFail("فشل التحقق") }
        let q = AudioPlayer.buildQueue(segments: [PlaybackSegment(sura: 2, from: 255, to: 256)], store: store)
        XCTAssertEqual(q.count, 2)
        XCTAssertEqual(q.compactMap { $0.ayahID }.compactMap { store.ayah(id: $0) }.map { "\($0.sura):\($0.aya)" }, ["2:255", "2:256"])
    }

    func testPlaylistStoreSavesEditsAndDeletes() {
        let key = "test-playlists-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let s = PlaylistStore(key: key)
        var p = Playlist(name: "  سور الصباح ", suras: [36, 67, 999])
        s.save(p)
        XCTAssertEqual(s.playlists.count, 1)
        XCTAssertEqual(s.playlists[0].name, "سور الصباح")
        XCTAssertEqual(s.playlists[0].suras, [36, 67], "رقم سورة غير صحيح يُستبعد")
        p.suras = [18]
        s.save(p)
        XCTAssertEqual(PlaylistStore(key: key).playlists.first?.suras, [18], "التعديل محفوظ بعد إعادة الفتح")
        s.save(Playlist(name: "", suras: [1]))
        XCTAssertEqual(s.playlists.count, 1, "لا تُحفظ قائمة بلا اسم")
        s.delete(p.id)
        XCTAssertTrue(PlaylistStore(key: key).playlists.isEmpty)
    }

    func testRateAndRepeatSettingsPersist() {
        let d = UserDefaults.standard
        let old = (d.object(forKey: SettingsKey.playbackRate), d.object(forKey: SettingsKey.rangeRepeat))
        defer {
            d.set(old.0, forKey: SettingsKey.playbackRate)
            d.set(old.1, forKey: SettingsKey.rangeRepeat)
        }
        let p = AudioPlayer()
        p.rate = 1.25
        p.rangeRepeat = 0
        let p2 = AudioPlayer()
        XCTAssertEqual(p2.rate, 1.25)
        XCTAssertEqual(p2.rangeRepeat, 0)
        p.stop(); p2.stop()
    }

    func testSleepTimerCountsDownAndCanBeCancelled() async throws {
        let p = AudioPlayer()
        p.setSleepTimer(.minutes(5))
        XCTAssertEqual(p.sleepTimer, .minutes(5))
        XCTAssertEqual(p.sleepRemaining ?? 0, 300, accuracy: 1)
        try await Task.sleep(nanoseconds: 2_300_000_000)
        XCTAssertLessThan(p.sleepRemaining ?? 300, 299, "المؤقت يعدّ تنازلياً")
        p.setSleepTimer(.endOfSura)
        XCTAssertNil(p.sleepRemaining)
        p.setSleepTimer(.off)
        XCTAssertEqual(p.sleepTimer, .off)
        p.stop()
    }

    func testPlayCreatesResumableSession() throws {
        guard case .verified(_, _, let store) = IntegrityEngine.verify() else { return XCTFail("فشل التحقق") }
        let d = UserDefaults.standard
        let old = d.data(forKey: SettingsKey.lastListening)
        defer { d.set(old, forKey: SettingsKey.lastListening) }
        let p = AudioPlayer()
        p.play(sura: 114, from: 3, to: 6, store: store)
        XCTAssertEqual(p.total, 4)
        XCTAssertEqual(p.position, 1)
        XCTAssertEqual(p.current?.aya, 3)
        p.next()
        XCTAssertEqual(p.position, 2)
        p.stop()
        let s = try XCTUnwrap(AudioPlayer().lastSession, "الجلسة محفوظة بعد الإيقاف")
        XCTAssertEqual(s.segments, [PlaybackSegment(sura: 114, from: 3, to: 6)])
        XCTAssertEqual(s.index, 1)
        let p2 = AudioPlayer()
        p2.resume(store: store)
        XCTAssertEqual(p2.current?.sura, 114)
        XCTAssertEqual(p2.current?.aya, 4, "الاستكمال من الآية التي توقف عندها")
        p2.stop()
    }

    func testDownloaderCountsSizesAndDeletes() throws {
        let r = Reciter.all.last!
        let sura = 112
        var created: [URL] = []
        for a in 1...4 where !AudioPaths.isDownloaded(reciter: r, sura: sura, aya: a) {
            let u = AudioPaths.localURL(reciter: r, sura: sura, aya: a)
            try Data(repeating: 7, count: 2048).write(to: u)
            created.append(u)
        }
        defer { created.forEach { try? FileManager.default.removeItem(at: $0) } }
        guard created.count == 4 else { return }   // السورة محمّلة مسبقاً على هذا الجهاز
        let d = AudioDownloader()
        XCTAssertEqual(d.downloadedCount(reciter: r, sura: sura, ayahCount: 4), 4)
        XCTAssertEqual(d.bytes(reciter: r, sura: sura), 4 * 2048)
        XCTAssertGreaterThanOrEqual(d.totalBytes(reciter: r), 4 * 2048)
        d.delete(reciter: r, sura: sura, ayahCount: 4)
        XCTAssertEqual(d.downloadedCount(reciter: r, sura: sura, ayahCount: 4), 0)
        XCTAssertEqual(d.bytes(reciter: r, sura: sura), 0)
    }

    func testArabicFormatting() {
        XCTAssertEqual(ArabicNumber.time(65), "١:٠٥")
        XCTAssertEqual(ArabicNumber.time(600), "١٠:٠٠")
        XCTAssertTrue(AudioDownloader.format(5 * 1024 * 1024).contains("ميجابايت"))
        XCTAssertTrue(AudioDownloader.format(2048).contains("كيلوبايت"))
        XCTAssertEqual(SearchNormalizer.westernDigits("١١٤"), "114")
    }
}
