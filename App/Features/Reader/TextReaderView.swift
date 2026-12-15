import SwiftUI

/// وضع القراءة النصية: آية تحت آية مع التحكم بحجم الخط
struct TextReaderView: View {
    @EnvironmentObject var audio: AudioPlayer
    @EnvironmentObject var app: AppState
    let store: QuranStore
    @ObservedObject var user: UserStore
    @State var sura: Int
    var onSelect: (Ayah) -> Void
    @AppStorage(SettingsKey.textFontSize) private var fontSize: Double = 28

    var body: some View {
        let info = store.sura(sura)
        let ayat = store.ayat(sura: sura)
        ScrollViewReader { proxy in
            List {
                Section {
                    HStack {
                        Button { if sura > 1 { sura -= 1 } } label: { Image(systemName: "chevron.right") }
                            .disabled(sura <= 1)
                            .accessibilityLabel("السورة السابقة")
                        Spacer()
                        Text(info?.officialName ?? "").font(QuranFont.swiftUI(24)).foregroundColor(.qText)
                        Spacer()
                        Button { if sura < 114 { sura += 1 } } label: { Image(systemName: "chevron.left") }
                            .disabled(sura >= 114)
                            .accessibilityLabel("السورة التالية")
                    }
                    .buttonStyle(.borderless)
                    HStack {
                        Image(systemName: "textformat.size.smaller")
                        Slider(value: $fontSize, in: 18...56, step: 1)
                            .accessibilityLabel("حجم الخط")
                        Image(systemName: "textformat.size.larger")
                    }
                    .foregroundColor(.qSecondary)
                    if info?.hasBasmala == true {
                        Text(store.basmala)
                            .font(QuranFont.swiftUI(fontSize))
                            .frame(maxWidth: .infinity)
                            .foregroundColor(.qText)
                    }
                }
                .listRowBackground(Color.qCard)

                ForEach(ayat) { a in
                    Text(a.text)
                        .font(QuranFont.swiftUI(fontSize))
                        .foregroundColor(.qText)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(fontSize * 0.45)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                        .listRowBackground(audio.currentAyahID == a.id || app.highlightedAyahID == a.id
                                           ? Color(Palette.highlight) : Color.qCard)
                        .contentShape(Rectangle())
                        .onTapGesture { onSelect(a) }
                        .id(a.id)
                        .accessibilityLabel("الآية \(ArabicNumber.string(a.aya)): \(a.text)")
                }
            }
            .scrollContentBackground(.hidden)
            .onChange(of: audio.currentAyahID) { id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
            .onAppear {
                if let h = app.highlightedAyahID { proxy.scrollTo(h, anchor: .center) }
            }
        }
    }
}
