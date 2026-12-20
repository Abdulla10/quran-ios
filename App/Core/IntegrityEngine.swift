import CryptoKit
import Foundation
import UIKit

struct QuranManifest: Codable, Equatable {
    struct Source: Codable, Equatable { let publisher: String; let riwaya: String; let file: String; let sha256: String }
    struct Font: Codable, Equatable { let file: String; let original: String; let sha256: String; let postscriptName: String; let family: String }
    struct FileHash: Codable, Equatable { let file: String; let sha256: String }
    struct CrossCheck: Codable, Equatable {
        let tanzilUsed: Bool
        let tanzilFiles: [String: String]
        let skeletonDifferences: Int?
    }
    struct Counts: Codable, Equatable {
        let suras: Int; let ayat: Int; let pages: Int; let juz: Int
        let quarters: Int; let quartersComplete: Bool; let sajdat: Int
    }
    let engineVersion: String
    let generatedAt: String
    let status: String
    let source: Source
    let font: Font
    let database: FileHash
    let search: FileHash
    let counts: Counts
    let ayatCombinedSha256: String
    let linesCombinedSha256: String
    let crossCheck: CrossCheck

    var isApproved: Bool { status == "APPROVED" }
}

struct IntegrityCheck: Identifiable {
    let id = UUID()
    let name: String
    let passed: Bool
    let detail: String
}

enum IntegrityOutcome {
    case verified(QuranManifest, [IntegrityCheck], QuranStore)
    case failed(String, [IntegrityCheck])
}

/// محرك التحقق داخل التطبيق: يتحقق من بصمات SHA-256 للملفات الرسمية ومن كل آية قبل السماح بعرض أي نص.
enum IntegrityEngine {
    static var dataDirectory: URL? { Bundle.main.url(forResource: "QuranData", withExtension: nil) }

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func loadManifest(from dir: URL) throws -> QuranManifest {
        let data = try Data(contentsOf: dir.appendingPathComponent("manifest.json"))
        let dec = JSONDecoder()
        dec.keyDecodingStrategy = .convertFromSnakeCase
        return try dec.decode(QuranManifest.self, from: data)
    }

    /// يعيد تركيب كل آية من مقاطع الأسطر كما تُرسم، ويقارنها بالنص المخزن. يعيد أول آية مختلفة إن وُجدت.
    static func reconstructionFailure(lines: [PageLine], ayat: [Ayah]) -> String? {
        var pieces: [Int: String] = [:]
        for line in lines where line.kind == .text {
            let ns = line.text as NSString
            for seg in QuranStore.segments(for: line) {
                var piece = ns.substring(with: seg.range)
                if pieces[seg.ayahID] == nil { while piece.hasPrefix(" ") { piece.removeFirst() } }
                pieces[seg.ayahID, default: ""] += piece
            }
        }
        for a in ayat where pieces[a.id] != a.text { return "\(a.sura):\(a.aya)" }
        return pieces.count == ayat.count ? nil : "عدد الآيات المعروضة \(pieces.count)"
    }

    static func verify(directory: URL? = dataDirectory, fontURL: URL? = Bundle.main.url(forResource: "QuranHafs", withExtension: "ttf")) -> IntegrityOutcome {
        var checks: [IntegrityCheck] = []
        func add(_ name: String, _ ok: Bool, _ detail: String = "") { checks.append(IntegrityCheck(name: name, passed: ok, detail: detail)) }

        guard let dir = directory, FileManager.default.fileExists(atPath: dir.appendingPathComponent("quran.sqlite").path) else {
            return .failed("لم يتم استيراد النص القرآني الرسمي في هذا الإصدار.", checks)
        }
        do {
            let manifest = try loadManifest(from: dir)
            add("قراءة بيان الملفات الرسمي", true, manifest.source.file)

            let dbHash = try sha256(of: dir.appendingPathComponent(manifest.database.file))
            add("بصمة قاعدة النص القرآني SHA-256", dbHash == manifest.database.sha256, dbHash)
            let searchHash = try sha256(of: dir.appendingPathComponent(manifest.search.file))
            add("بصمة بيانات البحث SHA-256", searchHash == manifest.search.sha256, searchHash)
            if let fontURL {
                let fontHash = try sha256(of: fontURL)
                add("بصمة الخط الرسمي SHA-256", fontHash == manifest.font.sha256, fontHash)
            } else {
                add("وجود الخط الرسمي", false, "ملف الخط غير موجود")
            }
            add("تسجيل الخط القرآني في النظام", UIFont(name: manifest.font.postscriptName, size: 20) != nil, manifest.font.postscriptName)

            guard checks.allSatisfy(\.passed) else {
                return .failed("فشل التحقق من سلامة الملفات الرسمية. لن يُعرض النص.", checks)
            }

            let store = try QuranStore(directory: dir)
            let ayat = try store.allAyat()
            add("عدد الآيات 6236", ayat.count == QuranStore.ayahCount, "\(ayat.count)")
            add("عدد السور 114", store.suras.count == 114, "\(store.suras.count)")
            let badAyah = ayat.first { sha256($0.text) != $0.sha256 }
            add("بصمة كل آية على حدة", badAyah == nil, badAyah.map { "\($0.sura):\($0.aya)" } ?? "6236 آية سليمة")
            let combined = sha256(ayat.map(\.text).joined(separator: "\n"))
            add("البصمة المجمعة للنص كاملاً", combined == manifest.ayatCombinedSha256, combined)
            var orderOK = true
            for (i, a) in ayat.enumerated() where i > 0 {
                let p = ayat[i - 1]
                if !((a.sura == p.sura && a.aya == p.aya + 1) || (a.sura == p.sura + 1 && a.aya == 1)) { orderOK = false; break }
            }
            add("ترتيب السور والآيات", orderOK)

            // التحقق من النص المعروض: أسطر الصفحات التي تُرسم على الشاشة
            let lines = try store.allLines()
            add("بصمة أسطر الصفحات المعروضة", sha256(lines.map(\.text).joined(separator: "\n")) == manifest.linesCombinedSha256,
                "\(lines.count) سطراً")
            let broken = reconstructionFailure(lines: lines, ayat: ayat)
            add("كل آية معروضة مطابقة للنص المخزن حرفاً بحرف", broken == nil, broken ?? "6236 آية")

            guard checks.allSatisfy(\.passed) else {
                return .failed("اكتُشف اختلاف في النص القرآني. لن يُعرض النص.", checks)
            }
            // خطوط الصفحات (QCF4): رسمٌ فقط. إن لم تطابق خريطتها النص الرسمي تُعطَّل ويُرسم المصحف بالخط الرسمي
            let pf = PageFonts.shared
            let mismatch = pf.isAvailable ? pageFontMismatch(pf, lines: lines) : "الخريطة غير موجودة أو بصمتها لا تطابق"
            if mismatch != nil { pf.disable() }
            add("خطوط صفحات مصحف المدينة (١٤٤١هـ) مطابقة للنص الرسمي سطراً سطراً", mismatch == nil,
                mismatch ?? "٦٠٤ صفحة — \(pf.edition)")
            return .verified(manifest, checks, store)
        } catch {
            add("قراءة الملفات", false, error.localizedDescription)
            return .failed("تعذر التحقق من الملفات الرسمية.", checks)
        }
    }

    /// كل سطر نص في المصحف الرسمي له سطر في خريطة خطوط الصفحات، بنفس الآيات وبالترتيب
    static func pageFontMismatch(_ pf: PageFonts, lines: [PageLine]) -> String? {
        for l in lines where l.kind == .text {
            guard let gl = pf.page(l.page)?.lines[l.line] else { return "ص\(l.page) س\(l.line): لا يوجد في الخريطة" }
            let mapAyat = gl.runs.map(\.ayahID)
            let official = QuranStore.segments(for: l).map(\.ayahID)
            if mapAyat != official { return "ص\(l.page) س\(l.line): الآيات لا تطابق" }
        }
        return nil
    }
}
