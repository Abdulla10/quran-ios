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
    private var descriptors: [String: CTFontDescriptor] = [:]
    private var rejected: Set<String> = []
    private let lock = NSLock()

    var isAvailable: Bool { lock.lock(); defer { lock.unlock() }; return pages.count == 604 }

    init(dataDirectory: URL? = IntegrityEngine.dataDirectory,
         fontsDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent("QCF4")) {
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

    private func descriptor(_ name: String) -> CTFontDescriptor? {
        lock.lock(); defer { lock.unlock() }
        if let d = descriptors[name] { return d }
        if rejected.contains(name) { return nil }
        guard let url = fontsDirectory?.appendingPathComponent("\(name).ttf"),
              let data = try? Data(contentsOf: url),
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
