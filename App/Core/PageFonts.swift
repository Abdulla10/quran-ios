import CoreText
import CryptoKit
import Foundation

/// خطوط صفحات مصحف المدينة النبوية (الإصدار الرابع ١٤٤١هـ، QCF4) وخريطة كلماتها.
///
/// - كل كلمة في الصفحة رمزٌ واحد في خط صفحتها، مرسوم بعرضه في المصحف المطبوع، فيمتلئ السطر بلا تطويل ولا فراغات.
/// - الخريطة (qcf4_pages.json) أنتجتها tools/qcf4_import.py بعد مطابقة كل كلمة ونهاية آية وعلامة حزب وسجدة
///   مع النص الرسمي سطراً سطراً، فإن اختلف شيء توقف الاستيراد.
/// - النص الرسمي يبقى المرجع للبحث والنسخ والقراءة الصوتية وإمكانية الوصول؛ هذه الخطوط للرسم فقط.
/// - قبل استخدام أي خط يُتحقق من بصمته SHA-256 المسجلة في الخريطة؛ إن اختلفت لا يُستخدم وتُعرض الصفحة بالخط الرسمي.
/// - الخطوط لا تُضمَّن في التطبيق (حجمها ٩٥ ميغا يمنع تثبيته من متاجر التوقيع على الجوال)، بل تُنزَّل أول مرة
///   مضغوطة من إصدار المشروع على GitHub (fonts-qcf4)، ويُتحقق من بصمة كل ملف بعد فك ضغطه قبل حفظه واستخدامه.
final class PageFonts {
    struct Line {
        /// رموز الكلمات بالترتيب (من اليمين)، رمز لكل كلمة أو علامة
        let glyphs: [Character]
        /// تتابع الآيات: (رقم الآية في قاعدة النص، عدد الرموز)
        let runs: [(ayahID: Int, count: Int)]
    }

    struct Page {
        let font: String
        let lines: [Int: Line]
    }

    static let shared = PageFonts()

    let mapSHA256: String?
    let edition: String
    private var pages: [Int: Page]
    private let fontHashes: [String: String]
    private let fontsDirectory: URL?
    /// مكان الخطوط المنزّلة (لا تُنسخ احتياطياً إلى iCloud)
    static var downloadDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("QCF4", isDirectory: true)
    }
    private var descriptors: [String: CTFontDescriptor] = [:]
    private var rejected: Set<String> = []
    private let lock = NSLock()

    var isAvailable: Bool { lock.lock(); defer { lock.unlock() }; return pages.count == 604 }

    init(dataDirectory: URL? = IntegrityEngine.dataDirectory,
         fontsDirectory: URL? = nil) {
        self.fontsDirectory = fontsDirectory
        guard let url = dataDirectory?.appendingPathComponent("qcf4_pages.json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fonts = obj["fonts"] as? [String: String],
              let pagesObj = obj["pages"] as? [String: Any] else {
            mapSHA256 = nil; edition = ""; pages = [:]; fontHashes = [:]
            return
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        // بصمة الخريطة مثبّتة في ملف مستقل كتبته أداة الاستيراد؛ إن اختلفت لا تُستخدم الخريطة
        guard let pinURL = dataDirectory?.appendingPathComponent("qcf4_pin.json"),
              let pinData = try? Data(contentsOf: pinURL),
              let pin = try? JSONSerialization.jsonObject(with: pinData) as? [String: String],
              pin["qcf4_pages_sha256"] == digest else {
            mapSHA256 = nil; edition = ""; pages = [:]; fontHashes = [:]
            return
        }
        mapSHA256 = digest
        edition = obj["edition"] as? String ?? ""
        fontHashes = fonts
        var out: [Int: Page] = [:]
        for (pk, pv) in pagesObj {
            guard let p = Int(pk), let pd = pv as? [String: Any], let font = pd["font"] as? String,
                  let ls = pd["lines"] as? [String: Any] else { continue }
            var lines: [Int: Line] = [:]
            for (lk, lv) in ls {
                guard let l = Int(lk), let ld = lv as? [String: Any], let g = ld["g"] as? String,
                      let a = ld["a"] as? [[Int]] else { continue }
                lines[l] = Line(glyphs: Array(g), runs: a.compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil })
            }
            out[p] = Page(font: font, lines: lines)
        }
        pages = out
    }

    func page(_ p: Int) -> Page? {
        lock.lock(); defer { lock.unlock() }
        return pages[p]
    }

    /// تعطيل خطوط الصفحات (عند فشل المطابقة): يُرسم المصحف بالخط الرسمي
    func disable() {
        lock.lock(); pages = [:]; lock.unlock()
    }

    /// خط الصفحة بالحجم المطلوب، بعد التحقق من بصمته (مرة واحدة لكل ملف)
    func font(for page: Int, size: CGFloat) -> CTFont? {
        guard let name = self.page(page)?.font, let d = descriptor(name) else { return nil }
        return CTFontCreateWithFontDescriptor(d, size, nil)
    }

    /// هل خط الصفحة سليم ومطابق لبصمته؟ (للاختبارات وتقرير التدقيق)
    func verifyFont(named name: String) -> Bool { descriptor(name) != nil }

    var fontNames: [String] { fontHashes.keys.sorted() }

    /// المجلدات التي يُبحث فيها عن الخطوط: المجلد المحدد، ثم الخطوط المنزّلة، ثم أي حزمة فيها مجلد QCF4 (حزمة الاختبارات)
    private var searchDirectories: [URL] {
        var dirs: [URL] = []
        if let d = fontsDirectory { dirs.append(d) }
        if let d = Self.downloadDirectory { dirs.append(d) }
        if let t = ProcessInfo.processInfo.environment["XCTestBundlePath"] {
            dirs.append(URL(fileURLWithPath: t).appendingPathComponent("QCF4"))
        }
        for b in Bundle.allBundles {
            if let d = b.resourceURL?.appendingPathComponent("QCF4"), FileManager.default.fileExists(atPath: d.path) { dirs.append(d) }
        }
        return dirs
    }

    private func fileURL(_ name: String) -> URL? {
        searchDirectories.map { $0.appendingPathComponent("\(name).ttf") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// الخطوط غير الموجودة على الجهاز بعد
    func missingFonts() -> [String] { fontNames.filter { fileURL($0) == nil } }

    var expectedHashes: [String: String] { fontHashes }

    /// فك ضغط خط منزَّل (xz) والتحقق من بصمته ثم حفظه. لا يُحفظ أي ملف لا تطابق بصمته.
    @discardableResult
    func install(name: String, compressed: Data, into directory: URL? = PageFonts.downloadDirectory) -> Bool {
        guard let expected = fontHashes[name], let dir = directory,
              let data = try? (compressed as NSData).decompressed(using: .lzma) as Data,
              Self.sha256(data) == expected else { return false }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var url = dir.appendingPathComponent("\(name).ttf")
            try data.write(to: url, options: .atomic)
            var rv = URLResourceValues(); rv.isExcludedFromBackup = true
            try? url.setResourceValues(rv)
        } catch { return false }
        lock.lock(); rejected.remove(name); lock.unlock()
        return true
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func descriptor(_ name: String) -> CTFontDescriptor? {
        lock.lock(); defer { lock.unlock() }
        if let d = descriptors[name] { return d }
        if rejected.contains(name) { return nil }
        // ملف غير موجود بعد (لم يُنزَّل): لا يُسجَّل رفضاً حتى يُستخدم حين يصل
        guard let url = fileURL(name) else { return nil }
        guard let data = try? Data(contentsOf: url),
              let expected = fontHashes[name],
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == expected,
              let list = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor],
              let d = list.first else {
            rejected.insert(name)
            return nil
        }
        descriptors[name] = d
        return d
    }
}
