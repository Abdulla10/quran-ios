import SwiftUI

struct TasbihView: View {
    @ObservedObject var user: UserStore
    private let phrases = ["سبحان الله", "الحمد لله", "الله أكبر", "لا إله إلا الله", "أستغفر الله",
                           "سبحان الله وبحمده", "لا حول ولا قوة إلا بالله", "اللهم صل على محمد"]
    @State private var phrase = "سبحان الله"
    @State private var count = 0
    @State private var target = 33

    var body: some View {
        VStack(spacing: 24) {
            Picker("الذكر", selection: $phrase) { ForEach(phrases, id: \.self) { Text($0) } }
                .pickerStyle(.menu)
            Picker("الهدف", selection: $target) {
                Text("٣٣").tag(33); Text("٩٩").tag(99); Text("١٠٠").tag(100); Text("مفتوح").tag(0)
            }
            .pickerStyle(.segmented)
            Spacer()
            Button(action: increment) {
                ZStack {
                    Circle().fill(Color.qEmerald)
                    EightPointStar().stroke(Color.qGold, lineWidth: 2).padding(18)
                    if target > 0 {
                        Circle().trim(from: 0, to: CGFloat(min(count, target)) / CGFloat(target))
                            .stroke(Color.qGold, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90)).padding(4)
                    }
                    VStack(spacing: 6) {
                        Text(ArabicNumber.string(count)).font(.system(size: 56, weight: .bold, design: .rounded))
                        Text(phrase).font(.headline)
                    }
                    .foregroundColor(.qIvory)
                }
                .frame(width: 250, height: 250)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("تسبيح، العدد \(count)")
            .accessibilityIdentifier("tasbih-button")
            Spacer()
            Button("تصفير العداد", role: .destructive) { count = 0; user.setTasbih(phrase, count: 0) }
        }
        .padding()
        .background(Color.qBackground.ignoresSafeArea())
        .navigationTitle("السبحة")
        .onAppear { count = user.tasbihCount(phrase) }
        .onChange(of: phrase) { p in count = user.tasbihCount(p) }
    }

    private func increment() {
        count += 1
        user.setTasbih(phrase, count: count)
        if target > 0 && count % target == 0 {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}
