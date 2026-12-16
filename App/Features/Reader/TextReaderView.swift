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

    /// الحجم أثناء تحريك المؤشر؛ يُعتمد في الصفحة عند رفع الإصبع فقط، فلا يُعاد ترتيب الآيات مع كل حركة
    @State private var sliderSize: Double?

    private var info: SuraInfo? { store.sura(sura) }

    var body: some View {
        let ayat = store.ayat(sura: sura)
        let size = CGFloat(fontSize)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    header
                    LazyVStack(spacing: 0) {
                        if info?.hasBasmala == true {
                            Text(store.basmala)
                                .font(QuranFont.swiftUI(size))
                                .foregroundColor(.qText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, size * 0.5)
                        }
                        ForEach(ayat) { a in
                            ayahRow(a, size: size)
                                .id(a.id)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.qCard))
                    // إعادة بناء كاملة عند تغيير الحجم: تُحسب ارتفاعات كل الأسطر من جديد دفعة واحدة دون تراكب
                    .id("sura-\(sura)-size-\(Int(fontSize))")
                    .transaction { $0.animation = nil }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
            }
            .background(Color.qBackground)
            .onChange(of: audio.currentAyahID) { id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
            .onAppear {
                if let h = app.highlightedAyahID { proxy.scrollTo(h, anchor: .center) }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Button { if sura > 1 { sura -= 1 } } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .disabled(sura <= 1)
                    .accessibilityLabel("السورة السابقة")
                Spacer()
                Text(info?.officialName ?? "").font(QuranFont.swiftUI(24)).foregroundColor(.qText)
                Spacer()
                Button { if sura < 114 { sura += 1 } } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .disabled(sura >= 114)
                    .accessibilityLabel("السورة التالية")
            }
            HStack(spacing: 10) {
                Image(systemName: "textformat.size.smaller")
                Slider(value: Binding(get: { sliderSize ?? fontSize }, set: { sliderSize = $0 }), in: 18...56, step: 1, onEditingChanged: { editing in
                    if !editing, let v = sliderSize {
                        fontSize = v
                        sliderSize = nil
                    }
                })
                .accessibilityLabel("حجم الخط")
                Image(systemName: "textformat.size.larger")
            }
            .foregroundColor(.qSecondary)
            if let preview = sliderSize {
                Text("الحجم: \(ArabicNumber.string(Int(preview)))")
                    .font(.caption).foregroundColor(.qSecondary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.qCard))
        .padding(.top, 8)
    }

    private func ayahRow(_ a: Ayah, size: CGFloat) -> some View {
        let selected = audio.currentAyahID == a.id || app.highlightedAyahID == a.id
        return VStack(spacing: 0) {
            Text(a.text)
                .font(QuranFont.swiftUI(size))
                .foregroundColor(.qText)
                // تباعد أسطر محسوب من قياس الحبر الفعلي للخط (1.84em) حتى لا تتداخل الحركات بين الأسطر
                .lineSpacing(size * 0.5)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, size * 0.35)
                .background(selected ? Color(Palette.highlight) : Color.clear)
                .contentShape(Rectangle())
                .onTapGesture { onSelect(a) }
                .accessibilityLabel("الآية \(ArabicNumber.string(a.aya)): \(a.text)")
            Rectangle().fill(Color.qFrame.opacity(0.18)).frame(height: 0.6).padding(.horizontal, 16)
        }
    }
}
