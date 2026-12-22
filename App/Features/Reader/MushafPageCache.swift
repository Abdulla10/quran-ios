import UIKit

/// تخزين مؤقت لتخطيط صفحات المصحف وصورها الجاهزة، مع تجهيز الصفحات المجاورة في الخلفية
/// حتى يكون التقليب بين الصفحات سلساً (لا يُحسب التخطيط ولا يُرسم النص أثناء السحب).
enum MushafPageCache {
    private final class LayoutBox { let value: MushafPageLayout; init(_ v: MushafPageLayout) { value = v } }

    private static let lock = NSLock()
    private static var _version = 0
    private static let layouts: NSCache<NSString, LayoutBox> = { let c = NSCache<NSString, LayoutBox>(); c.countLimit = 16; return c }()
    private static let images: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 90 * 1024 * 1024   // حوالي ٧ صفحات بدقة الشاشة
        return c
    }()
    private static var footers: [Int: PageFooter] = [:]
    private static var inFlight: Set<String> = []
    private static let queue = DispatchQueue(label: "mushaf.prefetch", qos: .userInitiated)

    /// يتغير بعد تنزيل الخطوط فيُعاد التخطيط والرسم
    static var version: Int { lock.lock(); defer { lock.unlock() }; return _version }

    static func invalidate() {
        lock.lock(); _version += 1; lock.unlock()
        layouts.removeAllObjects()
        images.removeAllObjects()
    }

    private static func key(_ page: Int, _ size: CGSize) -> String {
        "\(version)|\(page)|\(Int(size.width * 10))|\(Int(size.height * 10))"
    }

    static func layout(page: Int, lines: [PageLine], size: CGSize) -> MushafPageLayout {
        let k = key(page, size) as NSString
        if let b = layouts.object(forKey: k) { return b.value }
        let L = MushafPageLayout.make(page: page, lines: lines, size: size)
        layouts.setObject(LayoutBox(L), forKey: k)
        return L
    }

    static func footer(page: Int, store: QuranStore) -> PageFooter {
        lock.lock()
        if let f = footers[page] { lock.unlock(); return f }
        lock.unlock()
        let first = store.lines(page: page).first { $0.kind == .text }?.firstAyahID.flatMap { store.ayah(id: $0) }
        let f = PageFooter(juz: first.map { "الجزء \(ArabicNumber.string($0.juz))" } ?? "",
                           suraName: store.suras(onPage: page).map(\.name).joined(separator: " · "),
                           pageNumber: ArabicNumber.string(page))
        lock.lock(); footers[page] = f; lock.unlock()
        return f
    }

    private static func imageKey(_ L: MushafPageLayout, _ style: UIUserInterfaceStyle, _ scale: CGFloat) -> String {
        key(L.page, L.size) + "|\(style.rawValue)|\(Int(scale * 10))"
    }

    /// صورة الصفحة (إطار ونص وتذييل) بدون التظليل
    static func image(layout L: MushafPageLayout, footer: PageFooter?, style: UIUserInterfaceStyle, scale: CGFloat) -> UIImage {
        let k = imageKey(L, style, scale) as NSString
        if let img = images.object(forKey: k) { return img }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = scale
        fmt.opaque = false
        let tc = UITraitCollection(userInterfaceStyle: style)
        let img = UIGraphicsImageRenderer(size: L.size, format: fmt).image { r in
            MushafCanvasView.renderContent(r.cgContext, L, footer, tc)
        }
        images.setObject(img, forKey: k, cost: Int(L.size.width * L.size.height * scale * scale * 4))
        return img
    }

    /// تجهيز الصفحات المجاورة في الخلفية (التخطيط والصورة)
    static func prefetch(around page: Int, size: CGSize, store: QuranStore, style: UIUserInterfaceStyle, scale: CGFloat) {
        let targets = [page + 1, page - 1, page + 2, page - 2].filter { (1...QuranStore.pageCount).contains($0) }
        for p in targets {
            let tag = key(p, size) + "|\(style.rawValue)"
            lock.lock()
            if inFlight.contains(tag) { lock.unlock(); continue }
            inFlight.insert(tag)
            lock.unlock()
            queue.async {
                let L = layout(page: p, lines: store.lines(page: p), size: size)
                _ = image(layout: L, footer: footer(page: p, store: store), style: style, scale: scale)
                lock.lock(); inFlight.remove(tag); lock.unlock()
            }
        }
    }
}
