import Foundation

/// طرق الحساب المعتمدة (زوايا الفجر والعشاء)
enum CalculationMethod: String, CaseIterable, Identifiable {
    case ummAlQura, dubai, mwl, egypt, karachi, isna
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ummAlQura: return "أم القرى (مكة المكرمة)"
        case .dubai: return "دبي (الهيئة العامة للشؤون الإسلامية)"
        case .mwl: return "رابطة العالم الإسلامي"
        case .egypt: return "الهيئة المصرية العامة للمساحة"
        case .karachi: return "جامعة العلوم الإسلامية بكراتشي"
        case .isna: return "أمريكا الشمالية (ISNA)"
        }
    }
    var fajrAngle: Double {
        switch self {
        case .ummAlQura: return 18.5
        case .dubai: return 18.2
        case .mwl: return 18
        case .egypt: return 19.5
        case .karachi: return 18
        case .isna: return 15
        }
    }
    /// زاوية العشاء، أو nil إذا كانت العشاء بعد المغرب بمدة ثابتة
    var ishaAngle: Double? {
        switch self {
        case .ummAlQura: return nil
        case .dubai: return 18.2
        case .mwl: return 17
        case .egypt: return 17.5
        case .karachi: return 18
        case .isna: return 15
        }
    }
}

enum AsrMethod: String, CaseIterable, Identifiable {
    case standard, hanafi
    var id: String { rawValue }
    var title: String { self == .standard ? "الجمهور (ظل المثل)" : "الحنفي (ظل المثلين)" }
    var shadowFactor: Double { self == .standard ? 1 : 2 }
}

struct PrayerDay: Equatable {
    let fajr: Date?
    let sunrise: Date?
    let dhuhr: Date?
    let asr: Date?
    let maghrib: Date?
    let isha: Date?

    var ordered: [(String, Date?)] {
        [("الفجر", fajr), ("الشروق", sunrise), ("الظهر", dhuhr), ("العصر", asr), ("المغرب", maghrib), ("العشاء", isha)]
    }
}

/// حساب فلكي لمواقيت الصلاة (معادلات موقع الشمس القياسية).
/// النتائج تقريبية بدقة دقيقة إلى دقيقتين، وقد تختلف عن التقويم الرسمي المحلي بسبب الاحتياطات.
enum PrayerCalculator {
    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    private static func deg(_ r: Double) -> Double { r * 180 / .pi }
    private static func fix(_ a: Double, _ b: Double) -> Double { let r = a - b * floor(a / b); return r < 0 ? r + b : r }

    static func julianDay(year: Int, month: Int, day: Int) -> Double {
        var y = Double(year), m = Double(month)
        if m <= 2 { y -= 1; m += 12 }
        let a = floor(y / 100)
        let b = 2 - a + floor(a / 4)
        return floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + Double(day) + b - 1524.5
    }

    /// (الميل الشمسي بالدرجات، معادلة الزمن بالساعات)
    static func sunPosition(_ jd: Double) -> (declination: Double, equation: Double) {
        let d = jd - 2451545.0
        let g = fix(357.529 + 0.98560028 * d, 360)
        let q = fix(280.459 + 0.98564736 * d, 360)
        let l = fix(q + 1.915 * sin(rad(g)) + 0.020 * sin(rad(2 * g)), 360)
        let e = 23.439 - 0.00000036 * d
        let ra = fix(deg(atan2(cos(rad(e)) * sin(rad(l)), cos(rad(l)))) / 15, 24)
        let eqt = q / 15 - ra
        let decl = deg(asin(sin(rad(e)) * sin(rad(l))))
        return (decl, eqt)
    }

    static func calculate(date: Date, latitude: Double, longitude: Double, timeZone: TimeZone,
                          method: CalculationMethod, asr: AsrMethod) -> PrayerDay {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day else {
            return PrayerDay(fajr: nil, sunrise: nil, dhuhr: nil, asr: nil, maghrib: nil, isha: nil)
        }
        let jd = julianDay(year: y, month: m, day: d) - longitude / (15 * 24)

        func midDay(_ t: Double) -> Double { fix(12 - sunPosition(jd + t).equation, 24) }
        func angleTime(_ angle: Double, _ t: Double, ccw: Bool) -> Double? {
            let decl = sunPosition(jd + t).declination
            let noon = midDay(t)
            let cosT = (-sin(rad(angle)) - sin(rad(decl)) * sin(rad(latitude))) / (cos(rad(decl)) * cos(rad(latitude)))
            guard cosT >= -1, cosT <= 1 else { return nil }   // خطوط العرض العليا
            let tt = deg(acos(cosT)) / 15
            return noon + (ccw ? -tt : tt)
        }
        func asrTime(_ t: Double) -> Double? {
            let decl = sunPosition(jd + t).declination
            let angle = -deg(atan(1 / (asr.shadowFactor + tan(rad(abs(latitude - decl))))))
            return angleTime(angle, t, ccw: false)
        }

        // ساعات بالتوقيت العالمي: الوقت الشمسي المحلي - خط الطول/15
        let shift = longitude / 15
        let fajr = angleTime(method.fajrAngle, 5.0 / 24, ccw: true).map { $0 - shift }
        let sunrise = angleTime(0.833, 6.0 / 24, ccw: true).map { $0 - shift }
        let dhuhr = midDay(12.0 / 24) - shift
        let asrT = asrTime(13.0 / 24).map { $0 - shift }
        let sunset = angleTime(0.833, 18.0 / 24, ccw: false).map { $0 - shift }
        var isha: Double?
        if let a = method.ishaAngle {
            isha = angleTime(a, 18.0 / 24, ccw: false).map { $0 - shift }
        } else if let s = sunset {
            let ramadan = Calendar(identifier: .islamicUmmAlQura).component(.month, from: date) == 9
            isha = s + (ramadan ? 2.0 : 1.5)
        }

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let midnightUTC = utc.date(from: DateComponents(year: y, month: m, day: d)) ?? date
        func toDate(_ h: Double?) -> Date? {
            guard let h, h.isFinite else { return nil }
            let seconds = (h * 3600).rounded()
            // تقريب إلى أقرب دقيقة
            return midnightUTC.addingTimeInterval((seconds / 60).rounded() * 60)
        }
        return PrayerDay(fajr: toDate(fajr), sunrise: toDate(sunrise), dhuhr: toDate(dhuhr + 1.0 / 60),
                         asr: toDate(asrT), maghrib: toDate(sunset), isha: toDate(isha))
    }
}

/// اتجاه القبلة (زاوية الدائرة العظمى نحو الكعبة المشرفة)
enum Qibla {
    static let kaabaLatitude = 21.422487
    static let kaabaLongitude = 39.826206

    static func bearing(latitude: Double, longitude: Double) -> Double {
        let p1 = latitude * .pi / 180, p2 = kaabaLatitude * .pi / 180
        let dl = (kaabaLongitude - longitude) * .pi / 180
        let x = sin(dl)
        let y = cos(p1) * tan(p2) - sin(p1) * cos(dl)
        var b = atan2(x, y) * 180 / .pi
        if b < 0 { b += 360 }
        return b
    }

    static func distanceKm(latitude: Double, longitude: Double) -> Double {
        let r = 6371.0
        let p1 = latitude * .pi / 180, p2 = kaabaLatitude * .pi / 180
        let dp = p2 - p1, dl = (kaabaLongitude - longitude) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }
}
