import CoreLocation
import SwiftUI

struct PrayerTimesView: View {
    @StateObject private var location = LocationService()
    @AppStorage(SettingsKey.prayerMethod) private var methodRaw = CalculationMethod.dubai.rawValue
    @AppStorage(SettingsKey.asrMethod) private var asrRaw = AsrMethod.standard.rawValue
    @State private var date = Date()

    private var method: CalculationMethod { CalculationMethod(rawValue: methodRaw) ?? .dubai }
    private var asr: AsrMethod { AsrMethod(rawValue: asrRaw) ?? .standard }

    private func timeString(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_AE@numbers=arab")
        f.timeZone = location.timeZone
        f.dateFormat = "h:mm a"
        return f.string(from: d)
    }

    var body: some View {
        List {
            Section {
                if let loc = location.location {
                    let day = PrayerCalculator.calculate(date: date, latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude,
                                                         timeZone: location.timeZone, method: method, asr: asr)
                    if let p = location.placeName { Label(p, systemImage: "mappin.and.ellipse").foregroundColor(.qSecondary) }
                    DatePicker("التاريخ", selection: $date, displayedComponents: .date)
                    ForEach(day.ordered, id: \.0) { name, time in
                        HStack {
                            Text(name).font(.headline)
                            Spacer()
                            Text(time.map { timeString($0) } ?? "غير متاح لهذا الموقع")
                                .monospacedDigit()
                                .foregroundColor(isNext(time, in: day) ? Color.qGoldText : Color.qText)
                                .fontWeight(isNext(time, in: day) ? .bold : .regular)
                        }
                    }
                } else {
                    Button { location.request() } label: { Label("تحديد موقعي لحساب المواقيت", systemImage: "location") }
                    if let e = location.errorMessage { Text(e).font(.footnote).foregroundColor(.red) }
                }
            }
            Section("طريقة الحساب") {
                Picker("الطريقة", selection: $methodRaw) {
                    ForEach(CalculationMethod.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("العصر", selection: $asrRaw) {
                    ForEach(AsrMethod.allCases) { Text($0.title).tag($0.rawValue) }
                }
            }
            Section {
                Text("المواقيت محسوبة فلكياً على جهازك، وقد تختلف دقيقة أو دقيقتين عن التقويم الرسمي في بلدك بسبب الاحتياطات المعتمدة محلياً. يُرجى الرجوع إلى الجهة الرسمية عند الاختلاف.")
                    .font(.footnote).foregroundColor(.qSecondary)
            }
        }
        .navigationTitle("مواقيت الصلاة")
        .onAppear { location.request() }
    }

    private func isNext(_ time: Date?, in day: PrayerDay) -> Bool {
        guard Calendar.current.isDateInToday(date), let time else { return false }
        let next = day.ordered.compactMap(\.1).first { $0 > Date() }
        return next == time
    }
}

struct QiblaView: View {
    @StateObject private var location = LocationService()

    var body: some View {
        VStack(spacing: 24) {
            if let loc = location.location {
                let bearing = Qibla.bearing(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude)
                let heading = location.heading.map { $0.trueHeading >= 0 ? $0.trueHeading : $0.magneticHeading }
                let accuracy = location.heading?.headingAccuracy ?? -1
                ZStack {
                    Circle().stroke(Color.qGold.opacity(0.5), lineWidth: 2)
                    ForEach(0..<72) { i in
                        Rectangle().fill(Color.qSecondary).frame(width: 1, height: i % 18 == 0 ? 14 : 6)
                            .offset(y: -135).rotationEffect(.degrees(Double(i) * 5))
                    }
                    Text("ش").font(.headline).offset(y: -112)
                    VStack(spacing: 0) {
                        Image(systemName: "location.north.fill").font(.system(size: 40)).foregroundColor(.qEmerald)
                        Rectangle().fill(Color.qEmerald).frame(width: 4, height: 90)
                    }
                    .offset(y: -45)
                    .rotationEffect(.degrees(bearing))
                    EightPointStar().fill(Color.qGold).frame(width: 26, height: 26)
                }
                .frame(width: 280, height: 280)
                .rotationEffect(.degrees(-(heading ?? 0)))
                .animation(.easeOut(duration: 0.25), value: heading)

                Text("اتجاه القبلة: \(ArabicNumber.string(Int(bearing.rounded())))° من الشمال الجغرافي").font(.headline)
                Text("المسافة إلى الكعبة المشرفة: \(ArabicNumber.string(Int(Qibla.distanceKm(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude)))) كم")
                    .foregroundColor(.qSecondary)
                if heading == nil {
                    Text("البوصلة غير متاحة؛ الزاوية أعلاه محسوبة من الشمال الجغرافي.").font(.footnote).foregroundColor(.qSecondary)
                } else if accuracy < 0 || accuracy > 20 {
                    Label("دقة البوصلة ضعيفة الآن (±\(ArabicNumber.string(accuracy < 0 ? 0 : Int(accuracy)))°). حرّك الجهاز على شكل الرقم 8 وابتعد عن المعادن والأجهزة الكهربائية.",
                          systemImage: "exclamationmark.triangle").font(.footnote).foregroundColor(.orange)
                } else {
                    Text("دقة البوصلة: ±\(ArabicNumber.string(Int(accuracy)))°").font(.footnote).foregroundColor(.qSecondary)
                }
            } else {
                Button { location.request() } label: { Label("تحديد موقعي", systemImage: "location") }
                if let e = location.errorMessage { Text(e).font(.footnote).foregroundColor(.red) }
            }
            Text("بوصلة الهاتف تتأثر بالمجالات المغناطيسية القريبة، فاعتمدها تقريباً وتحقق من الاتجاه عند الحاجة.")
                .font(.caption).foregroundColor(.qSecondary).multilineTextAlignment(.center)
        }
        .padding()
        .navigationTitle("القبلة")
        .onAppear { location.request(); location.startHeading() }
        .onDisappear { location.stopHeading() }
    }
}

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
