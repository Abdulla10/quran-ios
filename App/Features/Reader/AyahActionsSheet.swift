import SwiftUI

struct AyahActionsSheet: View {
    @EnvironmentObject var audio: AudioPlayer
    @Environment(\.dismiss) private var dismiss
    let ayah: Ayah
    let store: QuranStore
    @ObservedObject var user: UserStore
    @State private var showTafsir = false
    @State private var shareImage: UIImage?
    @State private var copied = false

    private var suraName: String { store.sura(ayah.sura)?.name ?? "" }
    private var reference: String { "سورة \(suraName) — الآية \(ArabicNumber.string(ayah.aya))" }
    private var shareText: String { "﴿\(ayah.textWithoutEndMark)﴾\n[\(reference)]" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text(ayah.text)
                        .font(QuranFont.swiftUI(26))
                        .foregroundColor(.qText)
                        .lineSpacing(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .qCard()
                    HStack(spacing: 8) {
                        Text(reference)
                        if ayah.sajda { Label("موضع سجدة", systemImage: "arrow.down.to.line").foregroundColor(.qGold) }
                    }
                    .font(.subheadline)
                    .foregroundColor(.qSecondary)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        action("تشغيل من هنا", "play.fill") {
                            audio.play(sura: ayah.sura, from: ayah.aya, to: store.sura(ayah.sura)?.ayahCount ?? ayah.aya, store: store)
                            dismiss()
                        }
                        action("تكرار الآية", "repeat") {
                            audio.play(sura: ayah.sura, from: ayah.aya, to: ayah.aya, store: store, repeatEach: max(3, audio.repeatCount))
                            dismiss()
                        }
                        action(user.isFavorite(ayah.id) ? "إزالة من المفضلة" : "إضافة إلى المفضلة",
                               user.isFavorite(ayah.id) ? "heart.fill" : "heart") { user.toggleFavorite(ayah.id) }
                        action("علامة مرجعية", "bookmark") {
                            user.addBookmark(ayah: ayah, title: reference)
                            dismiss()
                        }
                        action("التفسير", "text.book.closed") { showTafsir = true }
                        action(copied ? "تم النسخ" : "نسخ النص", "doc.on.doc") {
                            UIPasteboard.general.string = shareText
                            copied = true
                        }
                        ShareLink(item: shareText) {
                            Label("مشاركة نصاً", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        if let img = shareImage {
                            ShareLink(item: Image(uiImage: img), preview: SharePreview(reference, image: Image(uiImage: img))) {
                                Label("مشاركة صورة", systemImage: "photo").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .tint(.qPrimary)
                }
                .padding()
            }
            .background(Color.qBackground)
            .navigationTitle("الآية")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showTafsir) { TafsirView(ayah: ayah, reference: reference) }
            .task { @MainActor in shareImage = AyahShareCard.render(ayah: ayah, reference: reference) }
        }
    }

    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: icon).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

/// بطاقة الآية للمشاركة كصورة
struct AyahShareCard: View {
    let ayah: Ayah
    let reference: String
    var body: some View {
        VStack(spacing: 18) {
            EightPointStar().fill(Color.qGold).frame(width: 26, height: 26)
            Text(ayah.text)
                .font(QuranFont.swiftUI(34))
                .foregroundColor(Color(UIColor(hex: 0x10201A)))
                .multilineTextAlignment(.center)
                .lineSpacing(14)
            Text(reference).font(.system(size: 18, weight: .medium)).foregroundColor(.qEmerald)
        }
        .padding(36)
        .frame(width: 1080 / 1.5)
        .background(
            ZStack {
                Color.qIvory
                RoundedRectangle(cornerRadius: 18).stroke(Color.qGold, lineWidth: 3).padding(14)
                RoundedRectangle(cornerRadius: 12).stroke(Color.qEmerald.opacity(0.6), lineWidth: 1).padding(22)
            }
        )
        .environment(\.layoutDirection, .rightToLeft)
    }

    @MainActor
    static func render(ayah: Ayah, reference: String) -> UIImage? {
        let r = ImageRenderer(content: AyahShareCard(ayah: ayah, reference: reference))
        r.scale = 2
        return r.uiImage
    }
}
