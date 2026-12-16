import SwiftUI

struct ListenView: View {
    @EnvironmentObject var audio: AudioPlayer
    @StateObject private var downloader = AudioDownloader()
    let store: QuranStore
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("القارئ", selection: $audio.reciter) {
                        ForEach(Reciter.all) { Text($0.name).tag($0) }
                    }
                    Stepper("تكرار كل آية: \(ArabicNumber.string(audio.repeatCount)) مرة", value: $audio.repeatCount, in: 1...20)
                    if let e = audio.errorMessage { Text(e).foregroundColor(.red).font(.footnote) }
                } footer: {
                    Text("التلاوات من موقع EveryAyah بملفات مستقلة لكل آية، ويُظلَّل في المصحف الآية التي يُتلى ملفها فعلياً.")
                        .foregroundColor(.qSecondary)
                }
                Section("السور") {
                    ForEach(filtered) { s in row(s) }
                }
            }
            .searchable(text: $query, prompt: "ابحث عن سورة")
            .navigationTitle("الاستماع")
            .safeAreaInset(edge: .bottom) { if audio.current != nil { NowPlayingBar(store: store) } }
        }
    }

    private var filtered: [SuraInfo] {
        let q = SearchNormalizer.normalize(query)
        return q.isEmpty ? store.suras : store.suras.filter { SearchNormalizer.normalize($0.name).contains(q) }
    }

    private func row(_ s: SuraInfo) -> some View {
        let k = AudioDownloader.key(audio.reciter, s.id)
        let downloaded = downloader.downloadedCount(reciter: audio.reciter, sura: s.id, ayahCount: s.ayahCount)
        let complete = downloaded == s.ayahCount
        return HStack(spacing: 12) {
            Button { audio.play(sura: s.id, from: 1, to: s.ayahCount, store: store) } label: {
                Image(systemName: "play.circle.fill").font(.title2).foregroundColor(.qPrimary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("تشغيل سورة \(s.name)")
            VStack(alignment: .leading, spacing: 2) {
                Text("\(ArabicNumber.string(s.id)). \(s.name)").foregroundColor(.qText)
                Text("\(ArabicNumber.string(s.ayahCount)) آية").font(.caption).foregroundColor(.qSecondary)
                if let f = downloader.failures[k] { Text(f).font(.caption2).foregroundColor(.red) }
            }
            Spacer()
            if let p = downloader.progress[k], p < 1, p > 0 {
                ProgressView(value: p).frame(width: 60)
            } else if complete {
                Menu {
                    Button("حذف التحميل", role: .destructive) { downloader.delete(reciter: audio.reciter, sura: s.id, ayahCount: s.ayahCount) }
                } label: {
                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundColor(.qGoldText)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                    .accessibilityLabel("محمّلة للاستماع دون إنترنت")
            } else {
                Button { Task { await downloader.download(reciter: audio.reciter, sura: s.id, ayahCount: s.ayahCount) } } label: {
                    Image(systemName: "arrow.down.circle").font(.title3).foregroundColor(.qPrimary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("تحميل سورة \(s.name)")
            }
        }
    }
}

struct NowPlayingBar: View {
    @EnvironmentObject var audio: AudioPlayer
    @EnvironmentObject var app: AppState
    let store: QuranStore

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                if let c = audio.current {
                    Text(c.isBasmala ? "البسملة" : "\(store.sura(c.sura)?.name ?? "") — \(ArabicNumber.string(c.aya))")
                        .font(.subheadline.weight(.semibold))
                    Text(audio.reciter.name).font(.caption).foregroundColor(.qSecondary)
                }
            }
            .onTapGesture { if let id = audio.currentAyahID, let a = store.ayah(id: id) { app.open(ayah: a) } }
            Spacer()
            Button { audio.previous() } label: { Image(systemName: "forward.end.fill") }
                .accessibilityLabel("الآية السابقة")
            Button { audio.togglePause() } label: { Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill").font(.title3) }
                .accessibilityLabel(audio.isPlaying ? "إيقاف مؤقت" : "استئناف")
            Button { audio.next() } label: { Image(systemName: "backward.end.fill") }
                .accessibilityLabel("الآية التالية")
            Button { audio.stop() } label: { Image(systemName: "xmark") }
                .accessibilityLabel("إيقاف")
        }
        .foregroundColor(.qText)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(Rectangle().fill(Color.qGold.opacity(0.5)).frame(height: 0.8), alignment: .top)
    }
}
