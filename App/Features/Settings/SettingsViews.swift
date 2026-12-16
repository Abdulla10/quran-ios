import SwiftUI
import UserNotifications

enum ReminderScheduler {
    static let identifier = "daily-quran-reminder"

    static func schedule(hour: Int, minute: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return false }
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        let content = UNMutableNotificationContent()
        content.title = "وردك من القرآن الكريم"
        content.body = "حان وقت قراءة وردك اليومي."
        content.sound = .default
        var comps = DateComponents()
        comps.hour = hour
        comps.minute = minute
        let req = UNNotificationRequest(identifier: identifier, content: content,
                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true))
        do { try await center.add(req); return true } catch { return false }
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @AppStorage(SettingsKey.theme) private var theme = ThemeChoice.system.rawValue
    @AppStorage(SettingsKey.keepAwake) private var keepAwake = true
    @AppStorage(SettingsKey.textFontSize) private var fontSize: Double = 28
    @AppStorage(SettingsKey.reminderOn) private var reminderOn = false
    @AppStorage(SettingsKey.reminderHour) private var hour = 20
    @AppStorage(SettingsKey.reminderMinute) private var minute = 0
    @State private var reminderError: String?

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
        } set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            hour = c.hour ?? 20
            minute = c.minute ?? 0
            if reminderOn { Task { await apply() } }
        }
    }

    var body: some View {
        Form {
            Section("المظهر") {
                Picker("الوضع", selection: $theme) {
                    ForEach(ThemeChoice.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading) {
                    Text("حجم الخط في القراءة النصية: \(ArabicNumber.string(Int(fontSize)))")
                    Slider(value: $fontSize, in: 18...56, step: 1)
                }
                Toggle("منع إطفاء الشاشة أثناء القراءة", isOn: $keepAwake)
            }
            Section("التذكير اليومي") {
                Toggle("تذكير بقراءة القرآن", isOn: $reminderOn)
                    .onChange(of: reminderOn) { on in
                        if on { Task { await apply() } } else { ReminderScheduler.cancel() }
                    }
                if reminderOn {
                    DatePicker("الوقت", selection: reminderTime, displayedComponents: .hourAndMinute)
                }
                if let reminderError { Text(reminderError).font(.footnote).foregroundColor(.red) }
            }
            Section("سلامة النص القرآني") {
                NavigationLink("تقرير التدقيق") { IntegrityReportView() }
            }
            Section("الخصوصية") {
                Text("لا يتطلب التطبيق حساباً ولا تسجيل دخول، ولا يحتوي إعلانات أو أدوات تتبع. تُحفظ بياناتك على جهازك فقط. يُستخدم الإنترنت فقط لتشغيل التلاوات أو تحميلها.")
                    .font(.footnote).foregroundColor(.qSecondary)
            }
            Section("المصادر") {
                NavigationLink("المصادر والتراخيص") { SourcesView() }
            }
        }
        .navigationTitle("الإعدادات")
    }

    private func apply() async {
        let ok = await ReminderScheduler.schedule(hour: hour, minute: minute)
        await MainActor.run {
            reminderError = ok ? nil : "لم يُسمح بالإشعارات. فعّلها من إعدادات الجهاز."
            if !ok { reminderOn = false }
        }
    }
}

struct SourcesView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        List {
            Section("النص القرآني والخط") {
                Text("مجمع الملك فهد لطباعة المصحف الشريف — المدينة المنورة")
                Text("رواية حفص عن عاصم • الرسم العثماني • مصحف المدينة النبوية (604 صفحات)")
                Text("الملف: \(app.manifest?.source.file ?? "-")").font(.caption.monospaced())
                Text("يُعرض النص والخط كما وردا في ملف المجمع دون أي تعديل، وفق شروط استخدام المجمع.")
                    .font(.footnote).foregroundColor(.qSecondary)
                Link("qurancomplex.gov.sa", destination: URL(string: "https://qurancomplex.gov.sa/")!)
            }
            Section("التحقق المتقاطع") {
                if app.manifest?.crossCheck.tanzilUsed == true {
                    Text("طوبق الهيكل الحرفي لكل آية مع نص مشروع Tanzil، واستُخدمت بياناته الوصفية لأرباع الأحزاب بعد مطابقتها لعلامات ۞ في مصحف المجمع.")
                    Text("Tanzil Quran Text — Tanzil Project. يُسمح بنسخ النص كما هو دون تغيير، مع ذكر المشروع والإحالة إلى موقعه.")
                        .font(.footnote).foregroundColor(.qSecondary)
                    Link("tanzil.net", destination: URL(string: "https://tanzil.net/")!)
                } else {
                    Text("لم يُجرَ التحقق المتقاطع مع مصدر ثانٍ في هذا الإصدار.").foregroundColor(.qSecondary)
                }
            }
            Section("التلاوات") {
                Text("ملفات صوتية مقسمة آية آية من موقع EveryAyah.")
                Link("everyayah.com", destination: URL(string: "https://everyayah.com/")!)
            }
            if TafsirStore.shared.isAvailable {
                Section("التفسير") { Text(TafsirStore.shared.name ?? "") }
            }
        }
        .navigationTitle("المصادر والتراخيص")
    }
}

struct IntegrityReportView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        List {
            switch app.outcome {
            case .verified(let m, let checks, _):
                Section {
                    Label(m.isApproved ? "معتمد بعد المراجعة البشرية" : "نسخة معاينة — لم يُعتمد النص بعد المراجعة البشرية",
                          systemImage: m.isApproved ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(m.isApproved ? Color.qPrimary : Color.orange)
                    info("المصدر", m.source.publisher)
                    info("الرواية", m.source.riwaya)
                    info("الملف", m.source.file)
                    info("السور / الآيات / الصفحات", "\(m.counts.suras) / \(m.counts.ayat) / \(m.counts.pages)")
                    info("مواضع السجود", "\(m.counts.sajdat)")
                    info("تاريخ الاستيراد", m.generatedAt)
                }
                Section("فحوص التشغيل") { ForEach(checks) { checkRow($0) } }
                Section("البصمات SHA-256") {
                    info("المصدر", m.source.sha256)
                    info("الخط", m.font.sha256)
                    info("قاعدة النص", m.database.sha256)
                    info("النص المجمّع", m.ayatCombinedSha256)
                }
            case .failed(let msg, let checks):
                Section { Text(msg).foregroundColor(.red) }
                Section("فحوص التشغيل") { ForEach(checks) { checkRow($0) } }
            case .none:
                ProgressView()
            }
        }
        .navigationTitle("تقرير التدقيق")
    }

    private func info(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption).foregroundColor(.qSecondary)
            Text(v).font(.footnote.monospaced()).textSelection(.enabled)
        }
    }

    private func checkRow(_ c: IntegrityCheck) -> some View {
        HStack(alignment: .top) {
            Image(systemName: c.passed ? "checkmark.circle.fill" : "xmark.octagon.fill").foregroundColor(c.passed ? Color.green : Color.red)
            VStack(alignment: .leading) {
                Text(c.name)
                if !c.detail.isEmpty { Text(c.detail).font(.caption2.monospaced()).foregroundColor(.qSecondary).lineLimit(2) }
            }
        }
    }
}
