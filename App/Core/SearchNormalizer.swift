import Foundation

/// تطبيع نص البحث فقط — مطابق تماماً لدالة normalize_for_search في tools/quran_import.py.
/// لا يُستخدم أبداً على النص القرآني المعروض.
enum SearchNormalizer {
    private static func isStripped(_ v: UInt32) -> Bool {
        (0x0610...0x061A).contains(v) || (0x064B...0x065F).contains(v) || v == 0x0670 ||
            (0x06D6...0x06ED).contains(v) || (0x08F0...0x08FF).contains(v) || v == 0x0640
    }

    static func normalize(_ s: String) -> String {
        let input = Array(s.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0
        while i < input.count {
            let v = input[i].value
            if v == 0x06DD {
                var j = i + 1
                while j < input.count, (0x0660...0x0669).contains(input[j].value) { j += 1 }
                if j > i + 1 {
                    out.append(" ")
                    i = j
                    continue
                }
            }
            if isStripped(v) { i += 1; continue }
            switch v {
            case 0x0671, 0x0623, 0x0625, 0x0622: out.append("\u{0627}")
            case 0x0649, 0x0626: out.append("\u{064A}")
            case 0x0629: out.append("\u{0647}")
            case 0x0624: out.append("\u{0648}")
            case 0x00A0: out.append(" ")
            default: out.append(input[i])
            }
            i += 1
        }
        let collapsed = String(out).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed
    }

    /// صيغة بحث مرنة تحذف الألف — مطابقة لـ loose_for_search في أداة الاستيراد
    static func loose(_ s: String) -> String {
        normalize(s).replacingOccurrences(of: "\u{0627}", with: "")
    }

    /// تحويل الأرقام العربية الهندية والفارسية إلى أرقام غربية (للبحث برقم السورة أو الصفحة)
    static func westernDigits(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map { u -> Unicode.Scalar in
            switch u.value {
            case 0x0660...0x0669: return Unicode.Scalar(u.value - 0x0660 + 0x30)!
            case 0x06F0...0x06F9: return Unicode.Scalar(u.value - 0x06F0 + 0x30)!
            default: return u
            }
        })).trimmingCharacters(in: .whitespaces)
    }
}
