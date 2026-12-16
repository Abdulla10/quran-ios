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

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 10) {
                        Text(ayah.text)
                            .font(QuranFont.swiftUI(sizeClass == .regular ? 32 : 26))
                            .foregroundColor(.qText)
                            .lineSpacing(sizeClass == .regular ? 16 : 12)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        HStack(spacing: 8) {
                            Text(reference)
                            if ayah.sajda { Label("موضع سجدة", systemImage: "arrow.down.to.line").foregroundColor(.qGoldText) }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.qSecondary)
                    }
                    .padding(.vertical, 8)
                    .qCard()

                    group("التلاوة") {
                        ActionTile(title: "تشغيل من هنا", icon: "play.fill") {
                            audio.play(sura: ayah.sura, from: ayah.aya, to: store.sura(ayah.sura)?.ayahCount ?? ayah.aya, store: store)
                            dismiss()
                        }
                        ActionTile(title: "تكرار الآية للحفظ", icon: "repeat") {
                            audio.play(sura: ayah.sura, from: ayah.aya, to: ayah.aya, store: store, repeatEach: max(3, audio.repeatCount))
                            dismiss()
                        }
                    }
                    group("الحفظ والتدبر") {
                        ActionTile(title: user.isFavorite(ayah.id) ? "إزالة من المفضلة" : "إضافة إلى المفضلة",
                                   icon: user.isFavorite(ayah.id) ? "heart.fill" : "heart") { user.toggleFavorite(ayah.id) }
                        ActionTile(title: "علامة مرجعية", icon: "bookmark") {
                            user.addBookmark(ayah: ayah, title: reference)
                            dismiss()
                        }
                        ActionTile(title: "التفسير", icon: "text.book.closed") { showTafsir = true }
                    }
                    group("النسخ والمشاركة") {
                        ActionTile(title: copied ? "تم النسخ" : "نسخ النص", icon: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.string = shareText
                            copied = true
                        }
                        ShareLink(item: shareText) { ActionTileLabel(title: "مشاركة نصاً", icon: "square.and.arrow.up") }
                            .buttonStyle(.plain)
                        if let img = shareImage {
                            ShareLink(item: Image(uiImage: img), preview: SharePreview(reference, image: Image(uiImage: img))) {
                                ActionTileLabel(title: "مشاركة صورة", icon: "photo")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(sizeClass == .regular ? 28 : 16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(Color.qBackground)
            .navigationTitle("خيارات الآية")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
            .sheet(isPresented: $showTafsir) { TafsirView(ayah: ayah, reference: reference) }
            .task { @MainActor in shareImage = AyahShareCard.render(ayah: ayah, reference: reference) }
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: title)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 200 : 150), spacing: 10)], spacing: 10) {
                content()
            }
        }
    }
}

/// زر موحّد لخيارات الآية
struct ActionTileLabel: View {
    let title: String
    let icon: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.qGoldText)
                .frame(width: 24)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.qText)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.qCard))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.qFrame.opacity(0.35), lineWidth: 0.8))
        .contentShape(Rectangle())
    }
}

struct ActionTile: View {
    let title: String
    let icon: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { ActionTileLabel(title: title, icon: icon) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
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
