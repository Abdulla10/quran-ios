import CoreText
import UIKit

/// محرك محاذاة الأسطر بالتطويل (الكشيدة) كما في مصحف المدينة: يملأ السطر بمدّ الوصلات بين الحروف
/// في مواضع محددة بدل توسيع الفراغات بين الكلمات.
///
/// - لا يغيّر أي حرف أو حركة أو علامة: يضيف حرف التطويل (U+0640) في نسخة العرض فقط بين حرفين متصلين،
///   بعد الحرف وكل حركاته، والنص المخزّن لا يُمس. إزالة التطويل من نص العرض تعيد سطر المصحف الرسمي حرفياً
///   (يختبر ذلك ArabicRenderingTests على كل الصفحات).
/// - لا تطويل في لفظ الجلالة ولا بين اللام والألف (لام ألف) ولا في كلمة فيها علامة U+06E4 (خط السجدة في خط المجمع).
/// - الأولوية لمواضع المد المعروفة (بعد السين والصاد والطاء والكاف والفاء، ثم قبل الحرف الأخير).
/// - حد أعلى ٣ تطويلات في الموضع الواحد، وموضعان على الأكثر في الكلمة الطويلة.
enum KashidaJustifier {
    static let tatweel: Unicode.Scalar = "\u{0640}"

    private static let dualJoining: Set<UInt32> = Set("بتثجحخسشصضطظعغفقكلمنهيىئ".unicodeScalars.map(\.value))
        .union([0x06A1, 0x066E, 0x066F, 0x06BA, 0x06CC])
    private static let rightJoining: Set<UInt32> = Set("اأإآٱدذرزوؤة".unicodeScalars.map(\.value))
    private static let alefs: Set<UInt32> = Set("اأإآٱ".unicodeScalars.map(\.value))
    private static let preferredAfter: Set<UInt32> = Set("سشصضطظكف".unicodeScalars.map(\.value))
    private static let lam: UInt32 = 0x0644
    private static let heh: UInt32 = 0x0647
    private static let sajdaOverline: UInt32 = 0x06E4

    /// حرف أساس مع حركاته؛ end موضع ما بعد آخر حركة (بوحدات UTF-16)
    struct Cluster {
        let base: UInt32
        let end: Int
    }

    struct Candidate {
        let priority: Int
        /// موضع الإدراج في النص الأصلي (UTF-16)
        let offset: Int
    }

    /// تقسيم الكلمة إلى حروف مع حركاتها
    static func clusters(_ word: Substring.UnicodeScalarView, startOffset: Int) -> [Cluster] {
        var out: [Cluster] = []
        var off = startOffset
        for s in word {
            off += s.utf16.count
            if s.properties.generalCategory == .nonspacingMark, let last = out.last {
                out[out.count - 1] = Cluster(base: last.base, end: off)
            } else {
                out.append(Cluster(base: s.value, end: off))
            }
        }
        return out
    }

    /// مواضع التطويل الجائزة في كلمة، مرتبة بالأولوية
    static func candidates(_ cl: [Cluster]) -> [Candidate] {
        let joiningBases = cl.map(\.base).filter { dualJoining.contains($0) || rightJoining.contains($0) }
        // لفظ الجلالة (لله) والكلمات التي فيها خط السجدة: بلا تطويل
        for i in 0..<max(0, joiningBases.count - 2)
        where joiningBases[i] == lam && joiningBases[i + 1] == lam && joiningBases[i + 2] == heh { return [] }
        var res: [Candidate] = []
        for i in 0..<max(0, cl.count - 1) {
            let a = cl[i].base, b = cl[i + 1].base
            guard dualJoining.contains(a), dualJoining.contains(b) || rightJoining.contains(b) else { continue }
            if a == lam && alefs.contains(b) { continue }
            let isLast = !cl[(i + 2)...].contains { dualJoining.contains($0.base) || rightJoining.contains($0.base) }
            let p = preferredAfter.contains(a) ? 1 : (isLast ? 2 : 3)
            res.append(Candidate(priority: p, offset: cl[i].end))
        }
        return res.sorted { $0.priority != $1.priority ? $0.priority < $1.priority : $0.offset < $1.offset }
    }

    // MARK: سلامة الموضع: التطويل لا يجوز أن يرفع الحبر أو يخفضه (بعض الحروف تتغير صورتها أو تنتقل حركاتها)

    private static let safetyLock = NSLock()
    private static var safetyCache: [String: Bool] = [:]
    private static let measureSize: CGFloat = 100

    private static func inkBounds(_ s: String) -> (top: CGFloat, bottom: CGFloat) {
        let para = NSMutableParagraphStyle()
        para.baseWritingDirection = .rightToLeft
        let a = NSAttributedString(string: s, attributes: [.font: QuranFont.ui(measureSize), .paragraphStyle: para])
        let b = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(a), .useGlyphPathBounds)
        return (b.maxY, b.minY)
    }

    /// هل إدراج تطويل في هذا الموضع من الكلمة يُبقي حبرها ضمن حدوده الأصلية؟ (مقيس فعلياً بالخط، ومحفوظ)
    static func isSafe(word: Substring, localOffset: Int) -> Bool {
        let key = "\(word)#\(localOffset)"
        safetyLock.lock()
        if let v = safetyCache[key] { safetyLock.unlock(); return v }
        safetyLock.unlock()
        let w = String(word)
        let ns = w as NSString
        let with = ns.substring(to: localOffset) + String(tatweel) + ns.substring(from: localOffset)
        let a = inkBounds(w), b = inkBounds(with)
        let tol = 0.02 * measureSize
        let ok = b.top <= a.top + tol && b.bottom >= a.bottom - tol
        safetyLock.lock(); safetyCache[key] = ok; safetyLock.unlock()
        return ok
    }

    /// ترتيب الإدراج: أفضل موضع آمن في كل كلمة أولاً (بالأولوية)، ثم الموضع الثاني في الكلمات الطويلة، حتى ٣ مرات للموضع
    static func insertionOrder(_ text: String) -> [Int] {
        var firsts: [Candidate] = []
        var seconds: [Candidate] = []
        var off = 0
        for word in text.split(separator: " ", omittingEmptySubsequences: false) {
            let cl = clusters(word.unicodeScalars, startOffset: off)
            // كلمة فيها علامة خط السجدة (U+06E4 حركة فوق الحرف): بلا تطويل حتى لا ينقطع الخط
            if word.unicodeScalars.contains(where: { $0.value == sajdaOverline }) {
                off += word.utf16.count + 1
                continue
            }
            var safe: [Candidate] = []
            for c in candidates(cl) where safe.count < 2 {
                if isSafe(word: word, localOffset: c.offset - off) { safe.append(c) }
            }
            if let f = safe.first { firsts.append(f) }
            if safe.count > 1, cl.count >= 5 { seconds.append(Candidate(priority: safe[1].priority + 3, offset: safe[1].offset)) }
            off += word.utf16.count + 1
        }
        let sort: (Candidate, Candidate) -> Bool = { $0.priority != $1.priority ? $0.priority < $1.priority : $0.offset < $1.offset }
        firsts.sort(by: sort)
        seconds.sort(by: sort)
        var seq: [Int] = []
        for pool in [firsts, seconds] {
            for _ in 0..<3 { seq += pool.map(\.offset) }
        }
        return seq
    }

    /// إزالة حروف التطويل المضافة فقط (في مواضعها) لاستعادة السطر الرسمي؛ nil إذا لم يكن المضاف تطويلاً
    static func strip(_ display: String, inserts: [Int: Int]) -> String? {
        var out = String.UnicodeScalarView()
        var off = 0
        var skip = 0
        for s in display.unicodeScalars {
            if skip > 0 {
                guard s == tatweel else { return nil }
                skip -= 1
                continue
            }
            out.append(s)
            off += s.utf16.count
            if let n = inserts[off] { skip = n }
        }
        return skip == 0 ? String(out) : nil
    }

    /// نص العرض بعد إدراج التطويل
    static func build(_ text: String, inserts: [Int: Int]) -> String {
        guard !inserts.isEmpty else { return text }
        var out = String.UnicodeScalarView()
        var off = 0
        for s in text.unicodeScalars {
            out.append(s)
            off += s.utf16.count
            if let n = inserts[off] { for _ in 0..<n { out.append(tatweel) } }
        }
        return String(out)
    }

    /// تحويل موضع في النص الأصلي إلى موضعه في نص العرض
    static func map(_ index: Int, inserts: [Int: Int]) -> Int {
        index + inserts.reduce(0) { $0 + ($1.key <= index ? $1.value : 0) }
    }

    struct Result {
        let display: String
        let inserts: [Int: Int]
        let line: CTLine
        let width: CGFloat
    }

    /// يملأ السطر حتى عرض target: فراغات معتدلة (حتى spaceCapEm) ثم تطويل في المواضع الجائزة،
    /// ثم توزيع ما يتبقى (أقل من عرض تطويلة واحدة) على الفراغات بالتساوي.
    /// إذا كان السطر قصيراً جداً (آخر الصفحات) لا يُمطّ قسراً: يُترك أقصر ويوسّط بفراغات محدودة.
    static func justify(_ text: String, fontSize fs: CGFloat, target: CGFloat,
                        spaceCapEm: CGFloat = 0.28, maxGapEm: CGFloat = 0.6,
                        makeLine: (String) -> CTLine, widthOf: (CTLine) -> CGFloat) -> Result {
        let spaces = text.reduce(0) { $1 == " " ? $0 + 1 : $0 }
        let base = makeLine(text)
        let natural = widthOf(base)
        guard spaces > 0, target - natural > 0.5 else { return Result(display: text, inserts: [:], line: base, width: natural) }
        let goal = target - CGFloat(spaces) * spaceCapEm * fs
        var inserts: [Int: Int] = [:]
        var display = text
        var line = base
        var cur = natural
        if natural < goal {
            let seq = insertionOrder(text)
            var used = 0
            var k = widthOf(makeLine(String(tatweel)))   // تقدير أولي ثم يُقاس فعلياً داخل الكلمات
            for _ in 0..<3 {
                let need = Int(((goal - cur) / k).rounded(.down))
                guard need > 0, used < seq.count else { break }
                let take = min(need, seq.count - used)
                for o in seq[used..<(used + take)] { inserts[o, default: 0] += 1 }
                used += take
                let prev = cur
                display = build(text, inserts: inserts)
                line = makeLine(display)
                cur = widthOf(line)
                k = max((cur - prev) / CGFloat(take), 0.05 * fs)
            }
            while cur > target, used > 0 {   // لا نتجاوز عرض السطر
                used -= 1
                let o = seq[used]
                inserts[o]! -= 1
                if inserts[o] == 0 { inserts[o] = nil }
                display = build(text, inserts: inserts)
                line = makeLine(display)
                cur = widthOf(line)
            }
        }
        let fill = min(target, cur + CGFloat(spaces) * maxGapEm * fs)
        if fill - cur > 0.5, let j = CTLineCreateJustifiedLine(line, 1.0, Double(fill)) {
            line = j
            cur = widthOf(j)
        }
        return Result(display: display, inserts: inserts, line: line, width: cur)
    }
}
