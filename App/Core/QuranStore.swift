import Foundation

/// مستودع القراءة فقط للنص القرآني الرسمي. لا يحتوي أي دالة كتابة أو تعديل.
final class QuranStore {
    let directory: URL
    private let db: SQLiteDatabase
    private let searchDB: SQLiteDatabase
    let suras: [SuraInfo]
    let basmala: String
    let quartersComplete: Bool
    private let lineCache = NSCache<NSNumber, NSArray>()
    private let cacheLock = NSLock()
    private var cachedJuz: [JuzInfo]?
    private var cachedRub: [Ayah]?
    private var cachedQuarters: [Ayah]?
    private var cachedPageStarts: [Ayah]?

    /// حساب مرة واحدة ثم إعادة الاستخدام (الفهارس لا تتغير لأن قاعدة البيانات للقراءة فقط)
    private func cached<T>(_ slot: ReferenceWritableKeyPath<QuranStore, T?>, _ make: () -> T) -> T {
        cacheLock.lock()
        if let v = self[keyPath: slot] { cacheLock.unlock(); return v }
        cacheLock.unlock()
        let v = make()
        cacheLock.lock(); self[keyPath: slot] = v; cacheLock.unlock()
        return v
    }

    /// السور الظاهرة في الصفحة بالترتيب (صفحة مشتركة بين سورتين تعيد الاثنتين)
    func suras(onPage page: Int) -> [SuraInfo] {
        var seen: [Int] = []
        for l in lines(page: page) where l.kind != .basmala && !seen.contains(l.sura) { seen.append(l.sura) }
        return seen.compactMap { sura($0) }
    }

    /// أول آية في كل صفحة (٦٠٤ صفوف) باستعلام واحد
    func pageStarts() -> [Ayah] {
        cached(\.cachedPageStarts) {
            (try? db.query("SELECT \(Self.ayahColumns) FROM ayah WHERE id IN (SELECT MIN(id) FROM ayah GROUP BY page) ORDER BY page",
                           map: Self.mapAyah)) ?? []
        }
    }

    static let ayahCount = 6236
    static let pageCount = 604

    init(directory: URL) throws {
        let main = try SQLiteDatabase(path: directory.appendingPathComponent("quran.sqlite").path, readOnly: true)
        let search = try SQLiteDatabase(path: directory.appendingPathComponent("search.sqlite").path, readOnly: true)
        let suraList = try main.query("SELECT no, name, ayah_count, start_page, has_basmala FROM sura ORDER BY no") {
            SuraInfo(id: $0.int(0), officialName: $0.text(1), ayahCount: $0.int(2), startPage: $0.int(3), hasBasmala: $0.int(4) == 1)
        }
        let basmalaText = try main.query("SELECT value FROM meta WHERE key='basmala'") { $0.text(0) }.first ?? ""
        let quarters = try main.query("SELECT value FROM meta WHERE key='quarters_complete'") { $0.text(0) }.first
        self.directory = directory
        self.db = main
        self.searchDB = search
        self.suras = suraList
        self.basmala = basmalaText
        self.quartersComplete = quarters == "1"
    }

    private static let ayahColumns = "id, sura, aya, text, page, juz, rub_mark, sajda, sha256"
    private static func mapAyah(_ r: SQLiteRow) -> Ayah {
        Ayah(id: r.int(0), sura: r.int(1), aya: r.int(2), text: r.text(3), page: r.int(4), juz: r.int(5),
             rubMark: r.int(6) == 1, sajda: r.int(7) == 1, sha256: r.text(8))
    }

    func sura(_ no: Int) -> SuraInfo? { (1...suras.count).contains(no) ? suras[no - 1] : nil }

    func lines(page: Int) -> [PageLine] {
        if let cached = lineCache.object(forKey: NSNumber(value: page)) as? [PageLine] { return cached }
        let rows = (try? db.query("SELECT page, line, kind, sura, first_ayah_id, text FROM page_line WHERE page=? ORDER BY line",
                                  [.int(page)]) {
            PageLine(page: $0.int(0), line: $0.int(1), kind: PageLine.Kind(rawValue: $0.text(2)) ?? .text,
                     sura: $0.int(3), firstAyahID: $0.optInt(4), text: $0.text(5))
        }) ?? []
        lineCache.setObject(rows as NSArray, forKey: NSNumber(value: page))
        return rows
    }

    func ayat(page: Int) -> [Ayah] {
        (try? db.query("SELECT \(Self.ayahColumns) FROM ayah WHERE page=? ORDER BY id", [.int(page)], map: Self.mapAyah)) ?? []
    }

    func ayat(sura: Int) -> [Ayah] {
        (try? db.query("SELECT \(Self.ayahColumns) FROM ayah WHERE sura=? ORDER BY aya", [.int(sura)], map: Self.mapAyah)) ?? []
    }

    func ayat(sura: Int, from: Int, to: Int) -> [Ayah] {
        (try? db.query("SELECT \(Self.ayahColumns) FROM ayah WHERE sura=? AND aya BETWEEN ? AND ? ORDER BY aya",
                       [.int(sura), .int(from), .int(to)], map: Self.mapAyah)) ?? []
    }

    func ayah(id: Int) -> Ayah? {
        try? db.query("SELECT \(Self.ayahColumns) FROM ayah WHERE id=?", [.int(id)], map: Self.mapAyah).first
    }

    func ayah(sura: Int, aya: Int) -> Ayah? {
        try? db.query("SELECT \(Self.ayahColumns) FROM ayah WHERE sura=? AND aya=?", [.int(sura), .int(aya)], map: Self.mapAyah).first
    }

    func allAyat() throws -> [Ayah] {
        try db.query("SELECT \(Self.ayahColumns) FROM ayah ORDER BY id", map: Self.mapAyah)
    }

    func allLines() throws -> [PageLine] {
        try db.query("SELECT page, line, kind, sura, first_ayah_id, text FROM page_line ORDER BY page, line") {
            PageLine(page: $0.int(0), line: $0.int(1), kind: PageLine.Kind(rawValue: $0.text(2)) ?? .text,
                     sura: $0.int(3), firstAyahID: $0.optInt(4), text: $0.text(5))
        }
    }

    /// بدايات أرباع الأحزاب الـ240 (متاحة فقط بعد التحقق المتقاطع الناجح)
    func quarterStarts() -> [Ayah] {
        guard quartersComplete else { return [] }
        return cached(\.cachedQuarters) {
            (try? db.query("SELECT \(Self.ayahColumns) FROM ayah WHERE id IN (SELECT MIN(id) FROM ayah GROUP BY quarter) ORDER BY id",
                           map: Self.mapAyah)) ?? []
        }
    }

    func juzList() -> [JuzInfo] {
        cached(\.cachedJuz) {
            (try? db.query("SELECT \(Self.ayahColumns) FROM ayah WHERE id IN (SELECT MIN(id) FROM ayah GROUP BY juz) ORDER BY juz",
                           map: Self.mapAyah).map { JuzInfo(id: $0.juz, start: $0) }) ?? []
        }
    }

    /// مواضع علامات ۞ كما وردت في النص الرسمي
    func rubMarks() -> [Ayah] {
        cached(\.cachedRub) {
            (try? db.query("SELECT \(Self.ayahColumns) FROM ayah WHERE rub_mark=1 ORDER BY id", map: Self.mapAyah)) ?? []
        }
    }

    private static func likePattern(_ s: String) -> String {
        let e = s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
        return "%\(e)%"
    }

    private static func searchParams(_ query: String) -> [SQLiteValue]? {
        let q = SearchNormalizer.normalize(query)
        let l = SearchNormalizer.loose(query)
        guard q.count >= 2, l.count >= 2 else { return nil }
        return [.text(likePattern(q)), .text(likePattern(l))]
    }

    private static let searchWhere = "plain LIKE ? ESCAPE '\\' OR loose LIKE ? ESCAPE '\\'"

    /// البحث في بيانات البحث المنفصلة عن النص الأصلي
    func search(_ query: String, limit: Int = 300) -> [Ayah] {
        guard let params = Self.searchParams(query) else { return [] }
        let ids = (try? searchDB.query("SELECT id FROM search WHERE \(Self.searchWhere) ORDER BY id LIMIT ?",
                                       params + [.int(limit)]) { $0.int(0) }) ?? []
        return ids.compactMap { ayah(id: $0) }
    }

    func searchCount(_ query: String) -> Int {
        guard let params = Self.searchParams(query) else { return 0 }
        return (try? searchDB.scalarInt("SELECT COUNT(*) FROM search WHERE \(Self.searchWhere)", params)) ?? 0
    }

    /// تقسيم سطر من المصحف إلى مقاطع آيات اعتماداً على علامة نهاية الآية ورقمها.
    static func segments(for line: PageLine) -> [AyahSegment] {
        guard line.kind == .text, var current = line.firstAyahID else { return [] }
        let ns = line.text as NSString
        var result: [AyahSegment] = []
        var start = 0
        var i = 0
        let n = ns.length
        while i < n {
            let c = ns.character(at: i)
            if c == 0x06DD {
                var j = i + 1
                while j < n, (0x0660...0x0669).contains(ns.character(at: j)) { j += 1 }
                result.append(AyahSegment(ayahID: current, range: NSRange(location: start, length: j - start)))
                current += 1
                start = j
                i = j
                continue
            }
            i += 1
        }
        if start < n {
            // تخطي الفاصل بين الآيتين
            var s = start
            while s < n, ns.character(at: s) == 0x20 { s += 1 }
            if s < n { result.append(AyahSegment(ayahID: current, range: NSRange(location: s, length: n - s))) }
        }
        return result
    }
}
