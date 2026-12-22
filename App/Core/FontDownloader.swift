import Foundation
import SwiftUI

/// تنزيل خطوط صفحات مصحف المدينة (QCF4) أول مرة، مضغوطةً من إصدار المشروع على GitHub.
/// كل ملف يُفك ضغطه ويُتحقق من بصمته SHA-256 المثبتة في الخريطة قبل حفظه؛ وإلى أن تكتمل
/// تُعرض الصفحات بالخط الرسمي العادي. بعد التنزيل يعمل المصحف بلا إنترنت.
@MainActor
final class FontDownloader: ObservableObject {
    enum State: Equatable {
        case idle
        case downloading(Double)
        case failed
        case done
    }

    static let shared = FontDownloader()
    static let baseURL = URL(string: "https://github.com/Abdulla10/quran-ios/releases/download/fonts-qcf4/")!

    @Published private(set) var state: State = .idle
    /// يزيد بعد كل اكتمال حتى تُعاد رسم الصفحات بالخطوط الجديدة
    @Published private(set) var version = 0

    func startIfNeeded() {
        if case .downloading = state { return }
        let pf = PageFonts.shared
        guard pf.isAvailable else { return }
        let missing = pf.missingFonts()
        if missing.isEmpty { state = .done; return }
        let total = Double(pf.fontNames.count)
        state = .downloading((total - Double(missing.count)) / total)
        Task { await run(missing, total: total) }
    }

    private func run(_ names: [String], total: Double) async {
        var done = total - Double(names.count)
        var failed = false
        await withTaskGroup(of: Bool.self) { group in
            var queue = names[...]
            for _ in 0..<4 {
                if let n = queue.popFirst() { group.addTask { await Self.fetch(n) } }
            }
            while let ok = await group.next() {
                if ok { done += 1 } else { failed = true }
                state = .downloading(done / total)
                if let n = queue.popFirst() { group.addTask { await Self.fetch(n) } }
            }
        }
        state = failed ? .failed : .done
        MushafPageCache.invalidate()
        version += 1
    }

    nonisolated private static func fetch(_ name: String) async -> Bool {
        let url = baseURL.appendingPathComponent("\(name).ttf.xz")
        for attempt in 1...3 {
            if let (data, resp) = try? await URLSession.shared.data(from: url),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               PageFonts.shared.install(name: name, compressed: data) {
                return true
            }
            try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_000_000_000)
        }
        return false
    }
}

/// شريط صغير أعلى المصحف أثناء التنزيل أو عند تعذره
struct FontDownloadBanner: View {
    @ObservedObject var downloader: FontDownloader

    var body: some View {
        switch downloader.state {
        case .downloading(let p):
            HStack(spacing: 10) {
                ProgressView(value: p).frame(width: 70).tint(.qPrimary)
                Text("جاري تنزيل خطوط المصحف الرسمية \(Int((p * 100).rounded()))٪")
                    .font(.footnote)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("fonts-downloading")
        case .failed:
            Button { downloader.startIfNeeded() } label: {
                Label("تعذر تنزيل خطوط المصحف — تأكد من الإنترنت واضغط هنا", systemImage: "arrow.clockwise")
                    .font(.footnote)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .accessibilityIdentifier("fonts-failed")
        default:
            EmptyView()
        }
    }
}
