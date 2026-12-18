import SwiftUI
import UIKit

enum Palette {
    static let emerald = UIColor(hex: 0x064E3B)
    static let gold = UIColor(hex: 0xD4AF37)
    static let ivory = UIColor(hex: 0xF8F5E9)
    static let night = UIColor(hex: 0x0B1210)

    // الوضع الليلي: خلفية خضراء داكنة جداً (لا سواد خالص) ونص عاجي فاتح بتباين عالٍ
    static let background = UIColor { $0.userInterfaceStyle == .dark ? Palette.night : UIColor(hex: 0xF2EDDC) }
    static let pageSurface = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x0C1512) : Palette.ivory }
    static let card = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x16231F) : UIColor(hex: 0xFFFDF7) }
    static let text = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xF3EEDF) : UIColor(hex: 0x10201A) }
    /// نص المصحف ليلاً: عاجي فاتح جداً (تباين ~١٦:١ مع خلفية الصفحة)
    static let quranText = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xFBF7EC) : UIColor(hex: 0x0E1A15) }
    static let secondaryText = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xA7B4AD) : UIColor(hex: 0x4E6057) }
    static let primary = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x3DB48D) : Palette.emerald }
    /// لون الإطارات والزخارف: ذهبي أهدأ ليلاً حتى لا يزاحم النص
    static let frame = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xB89A4A) : UIColor(hex: 0xC39B2E) }
    /// ذهبي داكن للنصوص الصغيرة على الخلفية الفاتحة (تباين كافٍ)
    static let goldText = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0xD9BC66) : UIColor(hex: 0x8A6A12) }
    static let highlight = UIColor { $0.userInterfaceStyle == .dark ? Palette.gold.withAlphaComponent(0.20) : Palette.gold.withAlphaComponent(0.20) }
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
    static let qPageSurface = Color(Palette.pageSurface)
    static let qFrame = Color(Palette.frame)
    static let qGoldText = Color(Palette.goldText)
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
