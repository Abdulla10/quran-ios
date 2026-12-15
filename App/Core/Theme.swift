import SwiftUI
import UIKit

enum Palette {
    static let emerald = UIColor(hex: 0x064E3B)
    static let gold = UIColor(hex: 0xD4AF37)
    static let ivory = UIColor(hex: 0xF8F5E9)
    static let night = UIColor(hex: 0x0B1210)

    static let background = UIColor { $0.userInterfaceStyle == .dark ? Palette.night : Palette.ivory }
    static let card = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x14201C) : UIColor.white }
    static let text = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xF3EFE0) : UIColor(hex: 0x10201A) }
    static let secondaryText = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xA9B5AE) : UIColor(hex: 0x52645B) }
    static let primary = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x2E9C78) : Palette.emerald }
    static let highlight = UIColor { $0.userInterfaceStyle == .dark ? Palette.gold.withAlphaComponent(0.28) : Palette.gold.withAlphaComponent(0.30) }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    static let qEmerald = Color(Palette.emerald)
    static let qGold = Color(Palette.gold)
    static let qIvory = Color(Palette.ivory)
    static let qNight = Color(Palette.night)
    static let qBackground = Color(Palette.background)
    static let qCard = Color(Palette.card)
    static let qText = Color(Palette.text)
    static let qSecondary = Color(Palette.secondaryText)
    static let qPrimary = Color(Palette.primary)
}

enum QuranFont {
    /// يُضبط من بيان الملفات بعد التحقق
    static var postscriptName = "KFGQPCHAFSUthmanicScript-Regula"

    static func ui(_ size: CGFloat) -> UIFont {
        UIFont(name: postscriptName, size: size) ?? UIFont.systemFont(ofSize: size)
    }

    static func swiftUI(_ size: CGFloat) -> Font { Font.custom(postscriptName, fixedSize: size) }
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.qCard)
                    .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
            )
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.qGold.opacity(0.35), lineWidth: 0.8))
    }
}

extension View {
    func qCard() -> some View { modifier(CardStyle()) }
}
