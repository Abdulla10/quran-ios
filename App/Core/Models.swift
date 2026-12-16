import Foundation

struct SuraInfo: Identifiable, Hashable {
    let id: Int
    /// الاسم كما ورد في ملف المجمع (مثل «سُورَةُ البَقَرَةِ»)
    let officialName: String
    let ayahCount: Int
    let startPage: Int
    let hasBasmala: Bool

    /// الاسم دون كلمة «سورة» لعرضه في الفهارس
    var name: String {
        officialName.hasPrefix("سُورَةُ ") ? String(officialName.dropFirst("سُورَةُ ".count)) : officialName
    }
}

struct Ayah: Identifiable, Hashable {
    let id: Int
    let sura: Int
    let aya: Int
    /// النص الرسمي كما هو حرفاً بحرف (يتضمن علامة نهاية الآية ورقمها)
    let text: String
    let page: Int
    let juz: Int
    let rubMark: Bool
    let sajda: Bool
    let sha256: String

    var ref: AyahRef { AyahRef(sura: sura, aya: aya) }

    /// النص دون علامة نهاية الآية ورقمها (للمشاركة النصية فقط، دون تغيير أي حرف من الآية)
    var textWithoutEndMark: String {
        // يُبحث على مستوى الرموز (Unicode scalars) لأن ۝ تُدمج مع الرقم بعدها في حرف واحد عند Swift
        let scalars = Array(text.unicodeScalars)
        guard let i = scalars.indices.first(where: { $0 + 1 < scalars.count && scalars[$0].value == 0x00A0 && scalars[$0 + 1].value == 0x06DD })
        else { return text }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars[..<i])
        return String(out)
    }
}

struct AyahRef: Hashable, Codable {
    let sura: Int
    let aya: Int
}

struct PageLine: Identifiable, Hashable {
    enum Kind: String { case header, basmala, text }
    var id: Int { page * 100 + line }
    let page: Int
    let line: Int
    let kind: Kind
    let sura: Int
    let firstAyahID: Int?
    let text: String
}

struct JuzInfo: Identifiable, Hashable {
    let id: Int
    let start: Ayah
}

/// مقطع من سطر ينتمي إلى آية واحدة (بوحدات UTF-16 لاستخدامه مع CoreText)
struct AyahSegment: Hashable {
    let ayahID: Int
    let range: NSRange
}

enum ArabicNumber {
    private static let formatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "ar_SA@numbers=arab")
        f.numberStyle = .none
        return f
    }()
    static func string(_ n: Int) -> String { formatter.string(from: NSNumber(value: n)) ?? "\(n)" }

    /// رقم بخانة عشرية واحدة بالأرقام العربية
    static func decimal(_ x: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "ar_SA@numbers=arab")
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        return f.string(from: NSNumber(value: x)) ?? String(format: "%.1f", x)
    }

    /// مدة بصيغة دقائق:ثوانٍ بالأرقام العربية
    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "٠:٠٠" }
        let t = Int(seconds.rounded(.down))
        let sec = t % 60
        return "\(string(t / 60)):\(sec < 10 ? "٠" : "")\(string(sec))"
    }
}
