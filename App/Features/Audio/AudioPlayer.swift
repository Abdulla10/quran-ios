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

/// مقطع تلاوة: سورة من آية إلى آية
struct PlaybackSegment: Codable, Hashable {
    let sura: Int
    let from: Int
    let to: Int
}

/// آخر جلسة استماع، لاستكمالها من نفس الموضع
struct ListeningSession: Codable, Equatable {
    let reciterID: String
    let segments: [PlaybackSegment]
    let index: Int
    let title: String
}

enum SleepTimer: Equatable {
    case off
    case minutes(Int)
    case endOfSura
}

/// مشغّل التلاوة: آية آية، مع تكرار الآية والمقطع، والسرعة، ومؤقت الإيقاف، والاستكمال،
/// والتشغيل في الخلفية، والتحكم من شاشة القفل.
/// تظليل الآية مبني على الملف الصوتي الجاري تشغيله فعلياً (لكل آية ملف مستقل)، فهو توقيت حقيقي.
@MainActor
final class AudioPlayer: ObservableObject {
    struct Item: Equatable {
        let sura: Int
        let aya: Int
        let ayahID: Int?
        let isBasmala: Bool
        var segment: Int = 0
    }

    static let rates: [Float] = [0.75, 1.0, 1.25, 1.5]
    static let sleepChoices = [5, 10, 15, 30, 45, 60]

    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var currentAyahID: Int?
    @Published private(set) var current: Item?
    @Published private(set) var errorMessage: String?
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var position = 0
    @Published private(set) var total = 0
    @Published private(set) var title = ""
    @Published private(set) var sleepTimer: SleepTimer = .off
    @Published private(set) var sleepRemaining: TimeInterval?
    @Published private(set) var lastSession: ListeningSession?

    @Published var reciter: Reciter {
        didSet { UserDefaults.standard.set(reciter.id, forKey: SettingsKey.reciter) }
    }
    /// عدد مرات تكرار كل آية
    @Published var repeatCount: Int {
        didSet { UserDefaults.standard.set(repeatCount, forKey: SettingsKey.repeatCount) }
    }
    /// عدد مرات تكرار المقطع أو السورة كاملة (٠ = بلا توقف)
    @Published var rangeRepeat: Int {
        didSet { UserDefaults.standard.set(rangeRepeat, forKey: SettingsKey.rangeRepeat) }
    }
    @Published var rate: Float {
        didSet {
            UserDefaults.standard.set(rate, forKey: SettingsKey.playbackRate)
            player.defaultRate = rate
            if isPlaying { player.rate = rate }
            updateNowPlaying()
        }
    }

    private var segments: [PlaybackSegment] = []
    private var queue: [Item] = []
    private var index = 0
    private var repeatsDone = 0
    private var rangeRepeatsDone = 0
    private var repeatEach = 1
    private let player = AVPlayer()
    private var endObserver: NSObjectProtocol?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var controlObservation: NSKeyValueObservation?
    private var sleepTask: Task<Void, Never>?
    private var suraName: (Int) -> String = { "سورة \($0)" }

    init() {
        let d = UserDefaults.standard
        reciter = Reciter.find(d.string(forKey: SettingsKey.reciter) ?? "")
        let saved = d.integer(forKey: SettingsKey.repeatCount)
        repeatCount = saved > 0 ? saved : 1
        rangeRepeat = d.object(forKey: SettingsKey.rangeRepeat) == nil ? 1 : d.integer(forKey: SettingsKey.rangeRepeat)
        let r = d.float(forKey: SettingsKey.playbackRate)
        rate = Self.rates.contains(r) ? r : 1.0
        if let data = d.data(forKey: SettingsKey.lastListening) {
            lastSession = try? JSONDecoder().decode(ListeningSession.self, from: data)
        }
        player.automaticallyWaitsToMinimizeStalling = true
        player.defaultRate = rate
        configureRemoteCommands()
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let finished = note.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, let finished, finished === self.player.currentItem else { return }
                self.itemFinished()
            }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in self?.tick(t) }
        }
        controlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            let waiting = p.timeControlStatus == .waitingToPlayAtSpecifiedRate
            Task { @MainActor in self?.isBuffering = waiting }
        }
    }

    deinit {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        sleepTask?.cancel()
    }

    // MARK: بناء قائمة التشغيل

    nonisolated static func buildQueue(sura: Int, from: Int, to: Int, store: QuranStore?) -> [Item] {
        buildQueue(segments: [PlaybackSegment(sura: sura, from: from, to: to)], store: store)
    }

    nonisolated static func buildQueue(segments: [PlaybackSegment], store: QuranStore?) -> [Item] {
        var q: [Item] = []
        for (i, seg) in segments.enumerated() {
            if seg.from == 1 && seg.sura != 1 && seg.sura != 9 {
                q.append(Item(sura: 1, aya: 1, ayahID: nil, isBasmala: true, segment: i))   // البسملة قبل السورة
            }
            for a in seg.from...max(seg.from, seg.to) {
                q.append(Item(sura: seg.sura, aya: a, ayahID: store?.ayah(sura: seg.sura, aya: a)?.id, isBasmala: false, segment: i))
            }
        }
        return q
    }

    // MARK: التشغيل

    func play(sura: Int, from: Int, to: Int, store: QuranStore, repeatEach: Int? = nil) {
        let name = store.sura(sura)?.name ?? ""
        let t = (from == 1 && to >= (store.sura(sura)?.ayahCount ?? to)) ? "سورة \(name)"
            : "سورة \(name): \(ArabicNumber.string(from))–\(ArabicNumber.string(to))"
        play(segments: [PlaybackSegment(sura: sura, from: from, to: to)], title: from == to ? "سورة \(name): الآية \(ArabicNumber.string(from))" : t,
             store: store, repeatEach: repeatEach)
    }

    func play(segments: [PlaybackSegment], title: String, store: QuranStore, startIndex: Int = 0, repeatEach: Int? = nil) {
        guard !segments.isEmpty else { return }
        suraName = { store.sura($0)?.name ?? "" }
        self.segments = segments
        self.title = title
        queue = Self.buildQueue(segments: segments, store: store)
        total = queue.filter { !$0.isBasmala }.count
        index = min(max(0, startIndex), queue.count - 1)
        repeatsDone = 0
        rangeRepeatsDone = 0
        self.repeatEach = max(1, repeatEach ?? repeatCount)
        errorMessage = nil
        activateSession()
        startCurrent()
    }

    /// استكمال آخر جلسة استماع من الآية التي توقفت عندها
    func resume(store: QuranStore) {
        guard let s = lastSession else { return }
        reciter = Reciter.find(s.reciterID)
        play(segments: s.segments, title: s.title, store: store, startIndex: s.index)
    }

    func togglePause() {
        guard current != nil else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            activateSession()
            player.play()
            player.rate = rate
            isPlaying = true
        }
        updateNowPlaying()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = []
        current = nil
        currentAyahID = nil
        isPlaying = false
        elapsed = 0
        duration = 0
        setSleepTimer(.off)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func next() {
        guard index + 1 < queue.count else { stop(); return }
        index += 1
        repeatsDone = 0
        startCurrent()
    }

    func previous() {
        if elapsed > 3 || index == 0 { player.seek(to: .zero); return }
        index -= 1
        repeatsDone = 0
        startCurrent()
    }

    /// الانتقال داخل الآية الحالية (٠ إلى ١)
    func seek(fraction: Double) {
        guard duration > 0 else { return }
        let t = CMTime(seconds: duration * min(max(fraction, 0), 1), preferredTimescale: 600)
        player.seek(to: t)
        elapsed = t.seconds
        updateNowPlaying()
    }

    /// تغيير القارئ أثناء التشغيل يعيد الآية الحالية بصوت القارئ الجديد
    func changeReciter(_ r: Reciter) {
        guard r != reciter else { return }
        reciter = r
        if current != nil {
            let wasPlaying = isPlaying
            startCurrent()
            if !wasPlaying { player.pause(); isPlaying = false; updateNowPlaying() }
        }
    }

    func setSleepTimer(_ t: SleepTimer) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimer = t
        sleepRemaining = nil
        guard case .minutes(let m) = t else { return }
        let end = Date().addingTimeInterval(Double(m * 60))
        sleepRemaining = Double(m * 60)
        sleepTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                let left = end.timeIntervalSinceNow
                if left <= 0 { self.pauseForSleep(); return }
                self.sleepRemaining = left
            }
        }
    }

    private func pauseForSleep() {
        player.pause()
        isPlaying = false
        sleepTask = nil
        sleepTimer = .off
        sleepRemaining = nil
        updateNowPlaying()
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
        position = queue[...index].filter { !$0.isBasmala }.count
        elapsed = 0
        duration = 0
        errorMessage = nil
        let url = AudioPaths.playableURL(reciter: reciter, sura: item.sura, aya: item.aya)
        let avItem = AVPlayerItem(url: url)
        avItem.audioTimePitchAlgorithm = .timeDomain   // يحافظ على طبقة الصوت عند تغيير السرعة
        statusObservation = avItem.observe(\.status, options: [.new]) { [weak self] it, _ in
            let failed = it.status == .failed
            let ready = it.status == .readyToPlay
            let d = it.duration
            Task { @MainActor in
                guard let self else { return }
                if failed {
                    self.errorMessage = "تعذر تشغيل التلاوة. تحقق من الاتصال بالإنترنت أو حمّل السورة للاستماع دون إنترنت."
                    self.isPlaying = false
                    self.updateNowPlaying()
                } else if ready, d.isNumeric {
                    self.duration = d.seconds
                    self.updateNowPlaying()
                }
            }
        }
        player.replaceCurrentItem(with: avItem)
        player.play()
        player.rate = rate
        isPlaying = true
        saveSession()
        updateNowPlaying()
    }

    private func tick(_ t: CMTime) {
        guard current != nil, t.isNumeric else { return }
        elapsed = t.seconds
        if duration == 0, let d = player.currentItem?.duration, d.isNumeric { duration = d.seconds }
    }

    private func itemFinished() {
        repeatsDone += 1
        let item = queue.indices.contains(index) ? queue[index] : nil
        if let item, !item.isBasmala, repeatsDone < repeatEach {
            player.seek(to: .zero)
            player.play()
            player.rate = rate
            return
        }
        advance()
    }

    private func advance() {
        repeatsDone = 0
        if index + 1 < queue.count {
            if sleepTimer == .endOfSura, queue[index + 1].segment != queue[index].segment {
                index += 1
                saveSession()
                pauseAtBoundary()
                return
            }
            index += 1
            startCurrent()
            return
        }
        // انتهى المقطع كاملاً
        rangeRepeatsDone += 1
        if sleepTimer != .endOfSura, rangeRepeat == 0 || rangeRepeatsDone < rangeRepeat {
            index = 0
            startCurrent()
            return
        }
        clearSession()
        stop()
    }

    /// إيقاف عند نهاية السورة مع إبقاء الموضع التالي جاهزاً للاستئناف
    private func pauseAtBoundary() {
        let item = queue[index]
        current = item
        currentAyahID = item.ayahID
        position = queue[...index].filter { !$0.isBasmala }.count
        player.replaceCurrentItem(with: AVPlayerItem(url: AudioPaths.playableURL(reciter: reciter, sura: item.sura, aya: item.aya)))
        player.pause()
        pauseForSleep()
    }

    private func saveSession() {
        let s = ListeningSession(reciterID: reciter.id, segments: segments, index: index, title: title)
        lastSession = s
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: SettingsKey.lastListening) }
    }

    private func clearSession() {
        lastSession = nil
        UserDefaults.standard.removeObject(forKey: SettingsKey.lastListening)
    }

    /// وصف موضع الجلسة المحفوظة
    func describe(_ s: ListeningSession, store: QuranStore) -> String {
        let q = Self.buildQueue(segments: s.segments, store: nil)
        guard q.indices.contains(s.index) else { return s.title }
        let it = q[s.index]
        if it.isBasmala { return "\(s.title) — البداية" }
        return "سورة \(store.sura(it.sura)?.name ?? "") — الآية \(ArabicNumber.string(it.aya))"
    }

    private func updateNowPlaying() {
        guard let item = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.isBasmala ? "البسملة" : "\(suraName(item.sura)) — الآية \(ArabicNumber.string(item.aya))",
            MPMediaItemPropertyArtist: reciter.name,
            MPMediaItemPropertyAlbumTitle: title.isEmpty ? "القرآن الكريم" : title,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(rate),
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = player.currentTime().seconds
        if total > 0 {
            info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = max(0, position - 1)
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = total
        }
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
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in
                guard let self, self.duration > 0 else { return }
                self.seek(fraction: e.positionTime / self.duration)
            }
            return .success
        }
    }
}

// MARK: - قوائم الاستماع

struct Playlist: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var suras: [Int]
}

/// قوائم استماع يصنعها المستخدم (سور متتالية)، محفوظة على الجهاز
@MainActor
final class PlaylistStore: ObservableObject {
    @Published private(set) var playlists: [Playlist] = []
    private let key: String

    init(key: String = SettingsKey.playlists) {
        self.key = key
        if let d = UserDefaults.standard.data(forKey: key), let p = try? JSONDecoder().decode([Playlist].self, from: d) {
            playlists = p
        }
    }

    func save(_ p: Playlist) {
        let clean = Playlist(id: p.id, name: p.name.trimmingCharacters(in: .whitespacesAndNewlines),
                             suras: p.suras.filter { (1...114).contains($0) })
        guard !clean.name.isEmpty, !clean.suras.isEmpty else { return }
        if let i = playlists.firstIndex(where: { $0.id == clean.id }) { playlists[i] = clean } else { playlists.append(clean) }
        persist()
    }

    func delete(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(playlists) { UserDefaults.standard.set(d, forKey: key) }
    }

    static func segments(_ p: Playlist, store: QuranStore) -> [PlaybackSegment] {
        p.suras.compactMap { s in store.sura(s).map { PlaybackSegment(sura: s, from: 1, to: $0.ayahCount) } }
    }
}

// MARK: - مدير التنزيلات

/// تحميل تلاوة السور للاستماع دون إنترنت، مع التقدم والحجم والإلغاء والحذف
@MainActor
final class AudioDownloader: ObservableObject {
    @Published private(set) var progress: [String: Double] = [:]   // المفتاح: reciter|sura
    @Published private(set) var failures: [String: String] = [:]
    @Published private(set) var revision = 0
    private var cache: [String: [String: Int64]] = [:]               // reciter -> اسم الملف -> الحجم
    private var tasks: [String: Task<Void, Never>] = [:]

    static func key(_ r: Reciter, _ sura: Int) -> String { "\(r.id)|\(sura)" }

    private func files(_ r: Reciter) -> [String: Int64] {
        if let c = cache[r.id] { return c }
        var out: [String: Int64] = [:]
        let dir = AudioPaths.localDirectory(reciter: r)
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for u in urls where u.pathExtension == "mp3" {
            out[u.lastPathComponent] = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        cache[r.id] = out
        return out
    }

    private func invalidate(_ r: Reciter) {
        cache[r.id] = nil
        revision += 1
    }

    func downloadedCount(reciter: Reciter, sura: Int, ayahCount: Int) -> Int {
        let f = files(reciter)
        return (1...ayahCount).filter { f[AudioPaths.fileName(sura: sura, aya: $0)] != nil }.count
    }

    func bytes(reciter: Reciter, sura: Int) -> Int64 {
        let prefix = String(format: "%03d", sura)
        return files(reciter).filter { $0.key.hasPrefix(prefix) }.values.reduce(0, +)
    }

    func totalBytes(reciter: Reciter) -> Int64 { files(reciter).values.reduce(0, +) }

    func totalBytesAll() -> Int64 { Reciter.all.map(totalBytes).reduce(0, +) }

    func isDownloading(reciter: Reciter, sura: Int) -> Bool { tasks[Self.key(reciter, sura)] != nil }

    struct DownloadedSura: Identifiable {
        let sura: SuraInfo
        let count: Int
        let bytes: Int64
        var id: Int { sura.id }
    }

    /// السور المحمّلة كاملة أو جزئياً لقارئ معيّن
    func downloadedSuras(reciter: Reciter, store: QuranStore) -> [DownloadedSura] {
        store.suras.compactMap { s in
            let c = downloadedCount(reciter: reciter, sura: s.id, ayahCount: s.ayahCount)
            return c > 0 ? DownloadedSura(sura: s, count: c, bytes: bytes(reciter: reciter, sura: s.id)) : nil
        }
    }

    var activeKeys: [String] { tasks.keys.sorted() }

    func start(reciter: Reciter, sura: Int, ayahCount: Int) {
        let k = Self.key(reciter, sura)
        guard tasks[k] == nil else { return }
        tasks[k] = Task { [weak self] in
            await self?.download(reciter: reciter, sura: sura, ayahCount: ayahCount)
            self?.tasks[k] = nil
            self?.revision += 1
        }
        revision += 1
    }

    func cancel(reciter: Reciter, sura: Int) {
        let k = Self.key(reciter, sura)
        tasks[k]?.cancel()
        tasks[k] = nil
        progress[k] = nil
        revision += 1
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
            if Task.isCancelled { break }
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
            if Task.isCancelled { break }
            done += results.filter { $0 }.count
            progress[k] = Double(done) / Double(targets.count)
            if results.contains(false) {
                failures[k] = "تعذر تحميل بعض الآيات. تحقق من الاتصال ثم أعد المحاولة."
            }
        }
        invalidate(reciter)
        if done == targets.count { progress[k] = nil }
    }

    func delete(reciter: Reciter, sura: Int, ayahCount: Int) {
        for a in 1...ayahCount { try? FileManager.default.removeItem(at: AudioPaths.localURL(reciter: reciter, sura: sura, aya: a)) }
        progress[Self.key(reciter, sura)] = nil
        failures[Self.key(reciter, sura)] = nil
        invalidate(reciter)
    }

    func deleteAll(reciter: Reciter) {
        try? FileManager.default.removeItem(at: AudioPaths.localDirectory(reciter: reciter))
        progress = progress.filter { !$0.key.hasPrefix(reciter.id + "|") }
        invalidate(reciter)
    }

    /// الحجم بالعربية، مثل «١٢٫٤ ميجابايت»
    static func format(_ bytes: Int64) -> String {
        let kb = Double(bytes) / 1024
        let mb = kb / 1024
        let gb = mb / 1024
        if gb >= 1 { return "\(ArabicNumber.decimal(gb)) جيجابايت" }
        if mb >= 1 { return "\(ArabicNumber.decimal(mb)) ميجابايت" }
        return "\(ArabicNumber.string(Int(kb.rounded()))) كيلوبايت"
    }
}
