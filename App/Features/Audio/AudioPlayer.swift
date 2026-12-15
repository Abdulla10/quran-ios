import AVFoundation
import Foundation
import MediaPlayer

/// قارئ معروف بملفات صوتية حقيقية مقسمة آية آية من EveryAyah.
struct Reciter: Identifiable, Hashable {
    let id: String      // اسم المجلد في EveryAyah
    let name: String

    static let all: [Reciter] = [
        Reciter(id: "Alafasy_128kbps", name: "مشاري راشد العفاسي"),
        Reciter(id: "Husary_128kbps", name: "محمود خليل الحصري"),
        Reciter(id: "Abdul_Basit_Murattal_192kbps", name: "عبد الباسط عبد الصمد (مرتل)"),
        Reciter(id: "Minshawy_Murattal_128kbps", name: "محمد صديق المنشاوي (مرتل)"),
        Reciter(id: "Abdurrahmaan_As-Sudais_192kbps", name: "عبد الرحمن السديس"),
        Reciter(id: "Saood_ash-Shuraym_128kbps", name: "سعود الشريم"),
        Reciter(id: "MaherAlMuaiqly128kbps", name: "ماهر المعيقلي"),
        Reciter(id: "Muhammad_Ayyoub_128kbps", name: "محمد أيوب"),
    ]

    static func find(_ id: String) -> Reciter { all.first { $0.id == id } ?? all[0] }
}

enum AudioPaths {
    static let baseURL = URL(string: "https://everyayah.com/data/")!

    static func fileName(sura: Int, aya: Int) -> String { String(format: "%03d%03d.mp3", sura, aya) }

    static func remoteURL(reciter: Reciter, sura: Int, aya: Int) -> URL {
        baseURL.appendingPathComponent(reciter.id).appendingPathComponent(fileName(sura: sura, aya: aya))
    }

    static func localDirectory(reciter: Reciter) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Audio").appendingPathComponent(reciter.id)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var b = base
        try? b.setResourceValues(values)
        return base
    }

    static func localURL(reciter: Reciter, sura: Int, aya: Int) -> URL {
        localDirectory(reciter: reciter).appendingPathComponent(fileName(sura: sura, aya: aya))
    }

    static func isDownloaded(reciter: Reciter, sura: Int, aya: Int) -> Bool {
        FileManager.default.fileExists(atPath: localURL(reciter: reciter, sura: sura, aya: aya).path)
    }

    /// يفضّل الملف المحلي (للاستماع دون إنترنت) ثم الرابط الحقيقي
    static func playableURL(reciter: Reciter, sura: Int, aya: Int) -> URL {
        isDownloaded(reciter: reciter, sura: sura, aya: aya) ? localURL(reciter: reciter, sura: sura, aya: aya)
            : remoteURL(reciter: reciter, sura: sura, aya: aya)
    }
}

/// مشغّل التلاوة: آية آية، مع التكرار، والتشغيل في الخلفية، والتحكم من شاشة القفل.
/// تظليل الآية مبني على الملف الصوتي الجاري تشغيله فعلياً (لكل آية ملف مستقل)، فهو توقيت حقيقي.
@MainActor
final class AudioPlayer: ObservableObject {
    struct Item: Equatable { let sura: Int; let aya: Int; let ayahID: Int?; let isBasmala: Bool }

    @Published private(set) var isPlaying = false
    @Published private(set) var currentAyahID: Int?
    @Published private(set) var current: Item?
    @Published private(set) var errorMessage: String?
    @Published var reciter: Reciter {
        didSet { UserDefaults.standard.set(reciter.id, forKey: SettingsKey.reciter) }
    }
    @Published var repeatCount: Int {
        didSet { UserDefaults.standard.set(repeatCount, forKey: SettingsKey.repeatCount) }
    }

    private var queue: [Item] = []
    private var index = 0
    private var repeatsDone = 0
    private var repeatEach = 1
    private let player = AVPlayer()
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var suraName: (Int) -> String = { "سورة \($0)" }

    init() {
        reciter = Reciter.find(UserDefaults.standard.string(forKey: SettingsKey.reciter) ?? "")
        let saved = UserDefaults.standard.integer(forKey: SettingsKey.repeatCount)
        repeatCount = saved > 0 ? saved : 1
        player.automaticallyWaitsToMinimizeStalling = true
        configureRemoteCommands()
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let finished = note.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, let finished, finished === self.player.currentItem else { return }
                self.itemFinished()
            }
        }
    }

    deinit {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    nonisolated static func buildQueue(sura: Int, from: Int, to: Int, store: QuranStore?) -> [Item] {
        var q: [Item] = []
        if from == 1 && sura != 1 && sura != 9 {
            q.append(Item(sura: 1, aya: 1, ayahID: nil, isBasmala: true))   // البسملة قبل السورة
        }
        for a in from...max(from, to) {
            q.append(Item(sura: sura, aya: a, ayahID: store?.ayah(sura: sura, aya: a)?.id, isBasmala: false))
        }
        return q
    }

    func play(sura: Int, from: Int, to: Int, store: QuranStore, repeatEach: Int? = nil) {
        suraName = { store.sura($0)?.name ?? "" }
        queue = Self.buildQueue(sura: sura, from: from, to: to, store: store)
        index = 0
        repeatsDone = 0
        self.repeatEach = max(1, repeatEach ?? repeatCount)
        errorMessage = nil
        activateSession()
        startCurrent()
    }

    func togglePause() {
        guard current != nil else { return }
        if isPlaying { player.pause(); isPlaying = false } else { player.play(); isPlaying = true }
        updateNowPlaying()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = []
        current = nil
        currentAyahID = nil
        isPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func next() {
        guard index + 1 < queue.count else { stop(); return }
        index += 1
        repeatsDone = 0
        startCurrent()
    }

    func previous() {
        guard index > 0 else { player.seek(to: .zero); return }
        index -= 1
        repeatsDone = 0
        startCurrent()
    }

    private func activateSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            errorMessage = "تعذر تفعيل الصوت: \(error.localizedDescription)"
        }
    }

    private func startCurrent() {
        guard index < queue.count else { stop(); return }
        let item = queue[index]
        current = item
        currentAyahID = item.ayahID
        let url = AudioPaths.playableURL(reciter: reciter, sura: item.sura, aya: item.aya)
        let avItem = AVPlayerItem(url: url)
        statusObservation = avItem.observe(\.status, options: [.new]) { [weak self] it, _ in
            guard it.status == .failed else { return }
            Task { @MainActor in
                self?.errorMessage = "تعذر تشغيل التلاوة. تحقق من الاتصال بالإنترنت أو حمّل السورة للاستماع دون إنترنت."
                self?.isPlaying = false
            }
        }
        player.replaceCurrentItem(with: avItem)
        player.play()
        isPlaying = true
        updateNowPlaying()
    }

    private func itemFinished() {
        repeatsDone += 1
        let item = queue.indices.contains(index) ? queue[index] : nil
        if let item, !item.isBasmala, repeatsDone < repeatEach {
            player.seek(to: .zero)
            player.play()
            return
        }
        next()
    }

    private func updateNowPlaying() {
        guard let item = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.isBasmala ? "البسملة" : "\(suraName(item.sura)) — الآية \(ArabicNumber.string(item.aya))",
            MPMediaItemPropertyArtist: reciter.name,
            MPMediaItemPropertyAlbumTitle: "القرآن الكريم",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let d = player.currentItem?.duration, d.isNumeric { info[MPMediaItemPropertyPlaybackDuration] = d.seconds }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = player.currentTime().seconds
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == false { self?.togglePause() } }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == true { self?.togglePause() } }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePause() }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
    }
}

/// تحميل تلاوة سورة كاملة للاستماع دون إنترنت
@MainActor
final class AudioDownloader: ObservableObject {
    @Published private(set) var progress: [String: Double] = [:]   // المفتاح: reciter|sura
    @Published private(set) var failures: [String: String] = [:]

    static func key(_ r: Reciter, _ sura: Int) -> String { "\(r.id)|\(sura)" }

    func downloadedCount(reciter: Reciter, sura: Int, ayahCount: Int) -> Int {
        (1...ayahCount).filter { AudioPaths.isDownloaded(reciter: reciter, sura: sura, aya: $0) }.count
    }

    func download(reciter: Reciter, sura: Int, ayahCount: Int) async {
        let k = Self.key(reciter, sura)
        failures[k] = nil
        var targets = (1...ayahCount).map { (sura, $0) }
        if sura != 1 && sura != 9 { targets.insert((1, 1), at: 0) } // البسملة
        let pending = targets.filter { !AudioPaths.isDownloaded(reciter: reciter, sura: $0.0, aya: $0.1) }
        var done = targets.count - pending.count
        progress[k] = Double(done) / Double(targets.count)
        for chunk in stride(from: 0, to: pending.count, by: 4).map({ Array(pending[$0..<min($0 + 4, pending.count)]) }) {
            let results = await withTaskGroup(of: Bool.self) { group -> [Bool] in
                for (s, a) in chunk {
                    group.addTask {
                        do {
                            let (tmp, response) = try await URLSession.shared.download(from: AudioPaths.remoteURL(reciter: reciter, sura: s, aya: a))
                            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
                            let dest = AudioPaths.localURL(reciter: reciter, sura: s, aya: a)
                            try? FileManager.default.removeItem(at: dest)
                            try FileManager.default.moveItem(at: tmp, to: dest)
                            return true
                        } catch { return false }
                    }
                }
                var r: [Bool] = []
                for await ok in group { r.append(ok) }
                return r
            }
            done += results.filter { $0 }.count
            progress[k] = Double(done) / Double(targets.count)
            if results.contains(false) {
                failures[k] = "تعذر تحميل بعض الآيات. تحقق من الاتصال ثم أعد المحاولة."
            }
        }
    }

    func delete(reciter: Reciter, sura: Int, ayahCount: Int) {
        for a in 1...ayahCount { try? FileManager.default.removeItem(at: AudioPaths.localURL(reciter: reciter, sura: sura, aya: a)) }
        progress[Self.key(reciter, sura)] = 0
    }
}
