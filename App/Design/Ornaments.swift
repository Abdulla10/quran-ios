import SwiftUI

/// نجمة ثمانية (مربعان متداخلان) — زخرفة إسلامية هندسية
struct EightPointStar: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        var p = Path()
        for k in 0..<16 {
            let angle = Double(k) * .pi / 8 - .pi / 2
            let radius = k % 2 == 0 ? r : r * 0.72
            let pt = CGPoint(x: c.x + CGFloat(cos(angle)) * radius, y: c.y + CGFloat(sin(angle)) * radius)
            if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// نقش هندسي خفيف للخلفيات الزخرفية (لا يُستخدم خلف النص القرآني)
struct GeometricPattern: View {
    var color: Color = .qGold
    var spacing: CGFloat = 46
    var body: some View {
        Canvas { ctx, size in
            let star = EightPointStar()
            var y: CGFloat = 0
            var row = 0
            while y < size.height + spacing {
                var x: CGFloat = row % 2 == 0 ? 0 : spacing / 2
                while x < size.width + spacing {
                    let rect = CGRect(x: x - 9, y: y - 9, width: 18, height: 18)
                    ctx.stroke(star.path(in: rect), with: .color(color), lineWidth: 0.7)
                    x += spacing
                }
                y += spacing * 0.75
                row += 1
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// إطار اسم السورة في المصحف
struct SuraHeaderFrame: View {
    let title: String
    var fontSize: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).stroke(Color.qGold, lineWidth: 1.4)
            RoundedRectangle(cornerRadius: 4).stroke(Color.qGold.opacity(0.5), lineWidth: 0.7).padding(3)
            HStack {
                EightPointStar().fill(Color.qGold).frame(width: fontSize * 0.7, height: fontSize * 0.7)
                Spacer()
                Text(title)
                    .font(QuranFont.swiftUI(fontSize))
                    .foregroundColor(.qText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer()
                EightPointStar().fill(Color.qGold).frame(width: fontSize * 0.7, height: fontSize * 0.7)
            }
            .padding(.horizontal, 12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            EightPointStar().fill(Color.qGold).frame(width: 12, height: 12)
            Text(text).font(.headline).foregroundColor(.qText)
            Rectangle().fill(Color.qGold.opacity(0.4)).frame(height: 0.8)
        }
    }
}
