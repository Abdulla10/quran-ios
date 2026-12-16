import SwiftUI

struct HijriCalendarView: View {
    @AppStorage(SettingsKey.hijriAdjust) private var adjust = 0
    @State private var monthOffset = 0

    private var hijri: Calendar {
        var c = Calendar(identifier: .islamicUmmAlQura)
        c.locale = Locale(identifier: "ar")
        return c
    }

    private func adjusted(_ d: Date) -> Date { d.addingTimeInterval(Double(adjust) * 86_400) }

    var body: some View {
        let today = adjusted(Date())
        let base = hijri.date(byAdding: .month, value: monthOffset, to: today) ?? today
        let comps = hijri.dateComponents([.year, .month], from: base)
        let start = hijri.date(from: comps) ?? base
        let days = hijri.range(of: .day, in: .month, for: start)?.count ?? 30
        let firstWeekday = hijri.component(.weekday, from: start)
        let monthName = hijri.monthSymbols[(comps.month ?? 1) - 1]
        let greg: DateFormatter = {
            let f = DateFormatter(); f.locale = Locale(identifier: "ar"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "d MMM"; return f
        }()
        return ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Button { monthOffset -= 1 } label: { Image(systemName: "chevron.right") }
                    Spacer()
                    Text("\(monthName) \(ArabicNumber.string(comps.year ?? 0)) هـ").font(.title3.bold())
                    Spacer()
                    Button { monthOffset += 1 } label: { Image(systemName: "chevron.left") }
                }
                let symbols = ["أحد", "إثنين", "ثلاثاء", "أربعاء", "خميس", "جمعة", "سبت"]
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
                    ForEach(symbols, id: \.self) { Text($0).font(.caption2).foregroundColor(.qSecondary) }
                    ForEach(0..<(firstWeekday - 1), id: \.self) { _ in Color.clear.frame(height: 44) }
                    ForEach(1...days, id: \.self) { d in
                        let date = hijri.date(byAdding: .day, value: d - 1, to: start) ?? start
                        let isToday = hijri.isDate(date, inSameDayAs: today)
                        VStack(spacing: 2) {
                            Text(ArabicNumber.string(d)).font(.subheadline.bold())
                            Text(greg.string(from: date.addingTimeInterval(-Double(adjust) * 86_400))).font(.system(size: 8))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 8).fill(isToday ? Color.qGold.opacity(0.35) : Color.qCard))
                    }
                }
                Stepper("تعديل التاريخ الهجري: \(adjust > 0 ? "+" : "")\(ArabicNumber.string(adjust)) يوم", value: $adjust, in: -2...2)
                Text("التقويم محسوب وفق تقويم أم القرى. بداية الشهور الهجرية قد تختلف بحسب رؤية الهلال المعتمدة في بلدك، ويمكنك تعديلها يوماً أو يومين.")
                    .font(.footnote).foregroundColor(.qSecondary)
            }
            .padding()
        }
        .navigationTitle("التقويم الهجري")
    }
}
