import Foundation

struct Bookmark: Identifiable, Hashable {
    let id: Int
    let ayahID: Int
    let page: Int
    let title: String
    let created: Date
}

struct HifzItem: Identifiable, Hashable {
    let id: Int
    let sura: Int
    let fromAya: Int
    let toAya: Int
    let added: Date
    var intervalDays: Double
    var ease: Double
    var reps: Int
    var due: Date
}

struct Khatma: Identifiable, Hashable {
    let id: Int
    let started: Date
    let targetDays: Int
    let finished: Date?
}

struct DayCount: Identifiable, Hashable {
    var id: String { day }
    let day: String
    let pages: Int
}

/// بيانات المستخدم المحلية (منفصلة تماماً عن النص القرآني)
@MainActor
final class UserStore: ObservableObject {
    private let db: SQLiteDatabase
    @Published private(set) var bookmarks: [Bookmark] = []
    @Published private(set) var favorites: [Int: Date] = [:]
    @Published private(set) var hifz: [HifzItem] = []
    @Published private(set) var khatmas: [Khatma] = []
    @Published private(set) var revision = 0

    nonisolated static func defaultURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("user.sqlite")
    }

    init(url: URL = UserStore.defaultURL()) throws {
        db = try SQLiteDatabase(path: url.path, readOnly: false)
        try db.executeScript("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE IF NOT EXISTS bookmarks(id INTEGER PRIMARY KEY AUTOINCREMENT, ayah_id INTEGER NOT NULL,
                page INTEGER NOT NULL, title TEXT NOT NULL, created REAL NOT NULL);
            CREATE TABLE IF NOT EXISTS favorites(ayah_id INTEGER PRIMARY KEY, created REAL NOT NULL);
            CREATE TABLE IF NOT EXISTS reading_log(day TEXT NOT NULL, page INTEGER NOT NULL, at REAL NOT NULL,
                PRIMARY KEY(day, page));
            CREATE TABLE IF NOT EXISTS khatma(id INTEGER PRIMARY KEY AUTOINCREMENT, started REAL NOT NULL,
                target_days INTEGER NOT NULL, finished REAL);
            CREATE TABLE IF NOT EXISTS hifz(id INTEGER PRIMARY KEY AUTOINCREMENT, sura INTEGER NOT NULL,
                from_aya INTEGER NOT NULL, to_aya INTEGER NOT NULL, added REAL NOT NULL, interval REAL NOT NULL,
                ease REAL NOT NULL, reps INTEGER NOT NULL, due REAL NOT NULL);
            CREATE TABLE IF NOT EXISTS tasbih(phrase TEXT PRIMARY KEY, count INTEGER NOT NULL);
        """)
        reload()
    }

    func reload() {
        bookmarks = (try? db.query("SELECT id, ayah_id, page, title, created FROM bookmarks ORDER BY created DESC") {
            Bookmark(id: $0.int(0), ayahID: $0.int(1), page: $0.int(2), title: $0.text(3), created: Date(timeIntervalSince1970: $0.double(4)))
        }) ?? []
        favorites = Dictionary(uniqueKeysWithValues: (try? db.query("SELECT ayah_id, created FROM favorites") {
            ($0.int(0), Date(timeIntervalSince1970: $0.double(1)))
        }) ?? [])
        hifz = (try? db.query("SELECT id, sura, from_aya, to_aya, added, interval, ease, reps, due FROM hifz ORDER BY due") {
            HifzItem(id: $0.int(0), sura: $0.int(1), fromAya: $0.int(2), toAya: $0.int(3),
                     added: Date(timeIntervalSince1970: $0.double(4)), intervalDays: $0.double(5), ease: $0.double(6),
                     reps: $0.int(7), due: Date(timeIntervalSince1970: $0.double(8)))
        }) ?? []
        khatmas = (try? db.query("SELECT id, started, target_days, finished FROM khatma ORDER BY started DESC") {
            Khatma(id: $0.int(0), started: Date(timeIntervalSince1970: $0.double(1)), targetDays: $0.int(2),
                   finished: $0.optDouble(3).map { Date(timeIntervalSince1970: $0) })
        }) ?? []
        revision += 1
    }

    // MARK: العلامات المرجعية والمفضلة
    func addBookmark(ayah: Ayah, title: String) {
        try? db.execute("INSERT INTO bookmarks(ayah_id, page, title, created) VALUES(?,?,?,?)",
                        [.int(ayah.id), .int(ayah.page), .text(title), .double(Date().timeIntervalSince1970)])
        reload()
    }

    func removeBookmark(_ id: Int) {
        try? db.execute("DELETE FROM bookmarks WHERE id=?", [.int(id)])
        reload()
    }

    func isFavorite(_ ayahID: Int) -> Bool { favorites[ayahID] != nil }

    func toggleFavorite(_ ayahID: Int) {
        if isFavorite(ayahID) {
            try? db.execute("DELETE FROM favorites WHERE ayah_id=?", [.int(ayahID)])
        } else {
            try? db.execute("INSERT OR REPLACE INTO favorites VALUES(?,?)", [.int(ayahID), .double(Date().timeIntervalSince1970)])
        }
        reload()
    }

    // MARK: سجل القراءة والإحصائيات
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    func logPageRead(_ page: Int, at date: Date = Date()) {
        try? db.execute("INSERT OR IGNORE INTO reading_log VALUES(?,?,?)",
                        [.text(Self.dayFormatter.string(from: date)), .int(page), .double(date.timeIntervalSince1970)])
        checkKhatmaCompletion()
        revision += 1
    }

    func pagesRead(on date: Date) -> Int {
        (try? db.scalarInt("SELECT COUNT(*) FROM reading_log WHERE day=?", [.text(Self.dayFormatter.string(from: date))])) ?? 0
    }

    func pagesRead(from start: Date, to end: Date = Date()) -> Int {
        (try? db.scalarInt("SELECT COUNT(*) FROM reading_log WHERE at>=? AND at<=?",
                           [.double(start.timeIntervalSince1970), .double(end.timeIntervalSince1970)])) ?? 0
    }

    func distinctPages(since start: Date) -> Int {
        (try? db.scalarInt("SELECT COUNT(DISTINCT page) FROM reading_log WHERE at>=?", [.double(start.timeIntervalSince1970)])) ?? 0
    }

    func totalPagesRead() -> Int { (try? db.scalarInt("SELECT COUNT(*) FROM reading_log")) ?? 0 }

    func lastDays(_ n: Int, calendar: Calendar = .current) -> [DayCount] {
        (0..<n).reversed().map { offset in
            let d = calendar.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
            return DayCount(day: Self.dayFormatter.string(from: d), pages: pagesRead(on: d))
        }
    }

    func streak(calendar: Calendar = .current) -> Int {
        var count = 0
        var day = Date()
        if pagesRead(on: day) == 0 { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        while pagesRead(on: day) > 0 {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }

    // MARK: الختمة
    var activeKhatma: Khatma? { khatmas.first { $0.finished == nil } }

    func startKhatma(targetDays: Int) {
        if let k = activeKhatma { try? db.execute("DELETE FROM khatma WHERE id=?", [.int(k.id)]) }
        try? db.execute("INSERT INTO khatma(started, target_days) VALUES(?,?)",
                        [.double(Date().timeIntervalSince1970), .int(max(1, targetDays))])
        reload()
    }

    func khatmaProgress(_ k: Khatma) -> Int { min(QuranStore.pageCount, distinctPages(since: k.started)) }

    private func checkKhatmaCompletion() {
        guard let k = activeKhatma, khatmaProgress(k) >= QuranStore.pageCount else { return }
        try? db.execute("UPDATE khatma SET finished=? WHERE id=?", [.double(Date().timeIntervalSince1970), .int(k.id)])
        reload()
    }

    // MARK: الحفظ والمراجعة
    func addHifz(sura: Int, from: Int, to: Int) {
        let now = Date()
        try? db.execute("INSERT INTO hifz(sura, from_aya, to_aya, added, interval, ease, reps, due) VALUES(?,?,?,?,?,?,?,?)",
                        [.int(sura), .int(min(from, to)), .int(max(from, to)), .double(now.timeIntervalSince1970),
                         .double(0), .double(2.5), .int(0), .double(now.timeIntervalSince1970)])
        reload()
    }

    func removeHifz(_ id: Int) {
        try? db.execute("DELETE FROM hifz WHERE id=?", [.int(id)])
        reload()
    }

    func review(_ item: HifzItem, grade: ReviewGrade, now: Date = Date()) {
        let next = SpacedRepetition.next(item, grade: grade, now: now)
        try? db.execute("UPDATE hifz SET interval=?, ease=?, reps=?, due=? WHERE id=?",
                        [.double(next.intervalDays), .double(next.ease), .int(next.reps),
                         .double(next.due.timeIntervalSince1970), .int(item.id)])
        reload()
    }

    // MARK: السبحة
    func tasbihCount(_ phrase: String) -> Int {
        (try? db.scalarInt("SELECT count FROM tasbih WHERE phrase=?", [.text(phrase)])) ?? 0
    }

    func setTasbih(_ phrase: String, count: Int) {
        try? db.execute("INSERT OR REPLACE INTO tasbih VALUES(?,?)", [.text(phrase), .int(count)])
    }
}

enum ReviewGrade: Int, CaseIterable, Identifiable {
    case again, hard, good, easy
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .again: return "أعد"
        case .hard: return "صعب"
        case .good: return "جيد"
        case .easy: return "متقن"
        }
    }
}

/// خوارزمية التكرار المتباعد (SM-2 مبسطة) لمراجعة المحفوظ
enum SpacedRepetition {
    static func next(_ item: HifzItem, grade: ReviewGrade, now: Date) -> HifzItem {
        var it = item
        switch grade {
        case .again:
            it.reps = 0
            it.intervalDays = 1
            it.ease = max(1.3, it.ease - 0.2)
        case .hard:
            it.reps += 1
            it.intervalDays = max(1, it.intervalDays * 1.2)
            it.ease = max(1.3, it.ease - 0.15)
        case .good:
            it.reps += 1
            it.intervalDays = it.reps == 1 ? 1 : (it.reps == 2 ? 3 : (it.intervalDays * it.ease).rounded())
        case .easy:
            it.reps += 1
            it.intervalDays = it.reps == 1 ? 3 : max(4, (it.intervalDays * it.ease * 1.3).rounded())
            it.ease += 0.15
        }
        it.due = now.addingTimeInterval(it.intervalDays * 86_400)
        return it
    }
}
