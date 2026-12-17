import SwiftUI

/// رمز مكية/مدنية مرسوم بالكود (رسم أصلي): الكعبة للمكية، والقبة الخضراء للمدنية
struct RevelationIcon: View {
    let meccan: Bool
    var size: CGFloat = 34

    var body: some View {
        Canvas { ctx, sz in
            let k = sz.width / 100
            ctx.scaleBy(x: k, y: k)
            if meccan { Self.drawKaaba(&ctx) } else { Self.drawDome(&ctx) }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(meccan ? "سورة مكية" : "سورة مدنية")
    }

    /// صورة جاهزة تُرسم مرة واحدة وتُعاد في كل سطر (أسرع في القوائم الطويلة)
    @MainActor private static var imageCache: [String: Image] = [:]

    @MainActor
    static func cachedImage(meccan: Bool, size: CGFloat) -> some View {
        let key = "\(meccan)-\(Int(size))"
        let img: Image
        if let c = imageCache[key] {
            img = c
        } else {
            let r = ImageRenderer(content: RevelationIcon(meccan: meccan, size: size))
            r.scale = UIScreen.main.scale
            if let ui = r.uiImage {
                img = Image(uiImage: ui)
                imageCache[key] = img
            } else {
                return AnyView(RevelationIcon(meccan: meccan, size: size))
            }
        }
        return AnyView(img.resizable().frame(width: size, height: size)
            .accessibilityLabel(meccan ? "سورة مكية" : "سورة مدنية"))
    }

    private static func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
    }

    private static func poly(_ pts: [CGPoint]) -> Path {
        var p = Path()
        p.addLines(pts)
        p.closeSubpath()
        return p
    }

    private static func lin(_ stops: [(Double, Color)], _ x0: CGFloat, _ x1: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: stops.map { Gradient.Stop(color: $0.1, location: $0.0) }),
                        startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0))
    }

    private static let gold = hex(0xD4AF37)

    static func drawDome(_ ctx: inout GraphicsContext) {
        let edge = hex(0xA79C86)
        // الطوق والأسطوانة
        let cornice = Path(CGRect(x: 14, y: 62, width: 72, height: 6))
        ctx.fill(cornice, with: .color(hex(0xF3EFE5)))
        ctx.stroke(cornice, with: .color(edge), lineWidth: 0.8)
        let drum = Path(CGRect(x: 18, y: 68, width: 64, height: 22))
        ctx.fill(drum, with: lin([(0, hex(0xF1ECE0)), (1, hex(0xCFC6B2))], 18, 82))
        ctx.stroke(drum, with: .color(edge), lineWidth: 0.8)
        for x in [CGFloat(29), 50, 71] {
            var w = Path()
            w.move(to: CGPoint(x: x - 4, y: 87))
            w.addLine(to: CGPoint(x: x - 4, y: 76))
            w.addCurve(to: CGPoint(x: x + 4, y: 76), control1: CGPoint(x: x - 4, y: 71.5), control2: CGPoint(x: x + 4, y: 71.5))
            w.addLine(to: CGPoint(x: x + 4, y: 87))
            w.closeSubpath()
            ctx.fill(w, with: .color(hex(0x4A4336)))
        }
        // القبة
        var d = Path()
        d.move(to: CGPoint(x: 20, y: 63))
        d.addCurve(to: CGPoint(x: 50, y: 14), control1: CGPoint(x: 13, y: 40), control2: CGPoint(x: 33, y: 22))
        d.addCurve(to: CGPoint(x: 80, y: 63), control1: CGPoint(x: 67, y: 22), control2: CGPoint(x: 87, y: 40))
        d.closeSubpath()
        ctx.fill(d, with: lin([(0, hex(0x3FAE55)), (0.35, hex(0x2E9A45)), (1, hex(0x0B5A24))], 20, 80))
        let dome = d
        ctx.drawLayer { l in
            l.clip(to: dome)
            for x in [CGFloat(30), 40, 60, 70] {
                var r = Path()
                r.move(to: CGPoint(x: 50, y: 14))
                r.addCurve(to: CGPoint(x: x, y: 63), control1: CGPoint(x: x + (50 - x) * 0.15, y: 26), control2: CGPoint(x: x, y: 40))
                l.stroke(r, with: .color(hex(0x0A4A1E, 0.45)), lineWidth: 0.9)
            }
            l.fill(Path(CGRect(x: 0, y: 0, width: 100, height: 100)),
                   with: .radialGradient(Gradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0)]),
                                         center: CGPoint(x: 36, y: 32), startRadius: 1, endRadius: 18))
        }
        ctx.stroke(d, with: .color(hex(0x0A4A1E)), lineWidth: 0.9)
        // القمة والهلال
        ctx.fill(Path(CGRect(x: 49.2, y: 5, width: 1.6, height: 10)), with: .color(gold))
        ctx.fill(Path(ellipseIn: CGRect(x: 47.8, y: 7.8, width: 4.4, height: 4.4)), with: .color(gold))
        var c = Path(ellipseIn: CGRect(x: 47.4, y: 1.4, width: 5.2, height: 5.2))
        c.addEllipse(in: CGRect(x: 49.1, y: 1.1, width: 4.6, height: 4.6))
        ctx.fill(c, with: .color(gold), style: FillStyle(eoFill: true))
    }

    static func drawKaaba(_ ctx: inout GraphicsContext) {
        func top(_ x: CGFloat) -> CGFloat { 34 + (x - 14) * 10 / 44 }
        ctx.fill(poly([CGPoint(x: 14, y: 34), CGPoint(x: 44, y: 22), CGPoint(x: 88, y: 30), CGPoint(x: 58, y: 44)]),
                 with: .color(hex(0x3B3B3B)))
        ctx.fill(poly([CGPoint(x: 14, y: 34), CGPoint(x: 58, y: 44), CGPoint(x: 58, y: 92), CGPoint(x: 14, y: 82)]),
                 with: lin([(0, hex(0x1E1E1E)), (1, hex(0x0A0A0A))], 14, 58))
        ctx.fill(poly([CGPoint(x: 58, y: 44), CGPoint(x: 88, y: 30), CGPoint(x: 88, y: 78), CGPoint(x: 58, y: 92)]),
                 with: lin([(0, hex(0x2C2C2C)), (1, hex(0x1A1A1A))], 58, 88))
        // الحزام الذهبي
        ctx.fill(poly([CGPoint(x: 14, y: 44), CGPoint(x: 58, y: 54), CGPoint(x: 58, y: 61), CGPoint(x: 14, y: 51)]),
                 with: .color(gold))
        ctx.fill(poly([CGPoint(x: 58, y: 54), CGPoint(x: 88, y: 40), CGPoint(x: 88, y: 47), CGPoint(x: 58, y: 61)]),
                 with: .color(hex(0xB8962E)))
        let dot = hex(0x6E5A1C)
        for i in 1...8 {
            let x = 14 + CGFloat(i) * 44 / 9
            ctx.fill(Path(ellipseIn: CGRect(x: x - 0.7, y: top(x) + 12.8, width: 1.4, height: 1.4)), with: .color(dot))
        }
        for i in 1...5 {
            let x = 58 + CGFloat(i) * 30 / 6
            let y = 54 - (x - 58) * 14 / 30 + 3.5
            ctx.fill(Path(ellipseIn: CGRect(x: x - 0.7, y: y - 0.7, width: 1.4, height: 1.4)), with: .color(dot))
        }
        // الباب
        ctx.fill(poly([CGPoint(x: 43, y: top(43) + 30), CGPoint(x: 52, y: top(52) + 30),
                       CGPoint(x: 52, y: top(52) + 48), CGPoint(x: 43, y: top(43) + 48)]), with: .color(gold))
        var e = Path()
        e.move(to: CGPoint(x: 58, y: 44))
        e.addLine(to: CGPoint(x: 58, y: 92))
        ctx.stroke(e, with: .color(hex(0x555555)), lineWidth: 0.5)
    }
}
