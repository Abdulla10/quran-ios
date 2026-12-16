import SwiftUI

/// الورد اليومي، الإحصائيات، الأهداف، والختمة
struct ProgressDashboardView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var user: UserStore
    @AppStorage(SettingsKey.dailyGoal) private var dailyGoal = 4
    @AppStorage(SettingsKey.weeklyGoal) private var weeklyGoal = 28
    @AppStorage(SettingsKey.monthlyGoal) private var monthlyGoal = 120
    @State private var khatmaDays = 30

    var body: some View {
        let _ = user.revision
        let today = user.pagesRead(on: Date())
        let cal = Calendar.current
        let weekStart = cal.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        let monthStart = cal.dateInterval(of: .month, for: Date())?.start ?? Date()
        let week = user.pagesRead(from: weekStart)
        let month = user.pagesRead(from: monthStart)
        let days = user.lastDays(14)
        return ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "الورد اليومي")
                    goalRow("اليوم", value: today, goal: dailyGoal)
                    goalRow("هذا الأسبوع", value: week, goal: weeklyGoal)
                    goalRow("هذا الشهر", value: month, goal: monthlyGoal)
                }
                .qCard()

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "إحصائيات القراءة")
                    HStack {
                        stat("أيام متتالية", user.streak())
                        stat("مجموع الصفحات", user.totalPagesRead())
                        stat("اليوم", today)
                    }
                    let maxV = max(1, days.map(\.pages).max() ?? 1)
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(days) { d in
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(d.pages > 0 ? Color.qPrimary : Color.qSecondary.opacity(0.25))
                                    .frame(height: max(4, CGFloat(d.pages) / CGFloat(maxV) * 90))
                                Text(String(d.day.suffix(2))).font(.system(size: 9)).foregroundColor(.qSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(d.day): \(d.pages) صفحة")
                        }
                    }
                    .frame(height: 110)
                    Text("تُحتسب الصفحة مقروءة بعد بقائك عليها أربع ثوانٍ على الأقل في المصحف.")
                        .font(.caption).foregroundColor(.qSecondary)
                }
                .qCard()

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "ختم القرآن الكريم")
                    if let k = user.activeKhatma {
                        let done = user.khatmaProgress(k)
                        let elapsed = max(1, (Calendar.current.dateComponents([.day], from: k.started, to: Date()).day ?? 0) + 1)
                        let remainingDays = max(1, k.targetDays - elapsed + 1)
                        ProgressView(value: Double(done), total: Double(QuranStore.pageCount))
                            .tint(.qGold)
                        Text("قرأت \(ArabicNumber.string(done)) من \(ArabicNumber.string(QuranStore.pageCount)) صفحة")
                        Text("المطلوب يومياً لإتمام الختمة في موعدها: \(ArabicNumber.string(Int(ceil(Double(QuranStore.pageCount - done) / Double(remainingDays))))) صفحة")
                            .font(.footnote).foregroundColor(.qSecondary)
                        Button("متابعة القراءة") { app.tab = .mushaf }
                    } else {
                        Stepper("مدة الختمة: \(ArabicNumber.string(khatmaDays)) يوماً", value: $khatmaDays, in: 1...365)
                        Text("بمعدل \(ArabicNumber.string(Int(ceil(Double(QuranStore.pageCount) / Double(khatmaDays))))) صفحة يومياً")
                            .font(.footnote).foregroundColor(.qSecondary)
                        Button("بدء ختمة جديدة") { user.startKhatma(targetDays: khatmaDays) }
                            .buttonStyle(.borderedProminent).tint(.qPrimary)
                    }
                    let finished = user.khatmas.filter { $0.finished != nil }
                    if !finished.isEmpty {
                        Text("الختمات المكتملة: \(ArabicNumber.string(finished.count))").foregroundColor(.qGoldText)
                    }
                }
                .qCard()

                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(text: "الأهداف")
                    Stepper("يومياً: \(ArabicNumber.string(dailyGoal)) صفحة", value: $dailyGoal, in: 1...604)
                    Stepper("أسبوعياً: \(ArabicNumber.string(weeklyGoal)) صفحة", value: $weeklyGoal, in: 1...604)
                    Stepper("شهرياً: \(ArabicNumber.string(monthlyGoal)) صفحة", value: $monthlyGoal, in: 1...1208)
                }
                .qCard()
            }
            .padding()
        }
        .background(Color.qBackground)
        .navigationTitle("الورد والإحصائيات")
    }

    private func goalRow(_ title: String, value: Int, goal: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(ArabicNumber.string(value)) / \(ArabicNumber.string(goal))")
                if value >= goal { Image(systemName: "checkmark.seal.fill").foregroundColor(.qGold) }
            }
            ProgressView(value: Double(min(value, goal)), total: Double(max(goal, 1))).tint(.qPrimary)
        }
    }

    private func stat(_ title: String, _ value: Int) -> some View {
        VStack(spacing: 4) {
            Text(ArabicNumber.string(value)).font(.title2.bold()).foregroundColor(.qPrimary)
            Text(title).font(.caption).foregroundColor(.qSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// خطة الحفظ ونظام مراجعة المحفوظ بالتكرار المتباعد
struct HifzView: View {
    let store: QuranStore
    @ObservedObject var user: UserStore
    @State private var sura = 1
    @State private var from = 1
    @State private var to = 1
    @State private var reviewing: HifzItem?

    var body: some View {
        let _ = user.revision
        let now = Date()
        let due = user.hifz.filter { $0.due <= now }
        let later = user.hifz.filter { $0.due > now }
        List {
            Section("إضافة محفوظ جديد") {
                Picker("السورة", selection: $sura) {
                    ForEach(store.suras) { Text("\(ArabicNumber.string($0.id)). \($0.name)").tag($0.id) }
                }
                .onChange(of: sura) { _ in from = 1; to = min(5, store.sura(sura)?.ayahCount ?? 1) }
                Stepper("من الآية \(ArabicNumber.string(from))", value: $from, in: 1...(store.sura(sura)?.ayahCount ?? 1))
                Stepper("إلى الآية \(ArabicNumber.string(to))", value: $to, in: from...(store.sura(sura)?.ayahCount ?? 1))
                Button("إضافة إلى خطة الحفظ") { user.addHifz(sura: sura, from: from, to: max(from, to)) }
            }
            Section("مستحق للمراجعة الآن (\(ArabicNumber.string(due.count)))") {
                if due.isEmpty { Text("لا توجد مراجعات مستحقة").foregroundColor(.qSecondary) }
                ForEach(due) { item in
                    Button { reviewing = item } label: { row(item) }
                }
            }
            Section("المراجعات القادمة") {
                ForEach(later) { item in row(item) }
                    .onDelete { idx in idx.map { later[$0].id }.forEach(user.removeHifz) }
            }
        }
        .navigationTitle("الحفظ والمراجعة")
        .sheet(item: $reviewing) { item in
            HifzReviewSheet(item: item, store: store) { grade in
                user.review(item, grade: grade)
                reviewing = nil
            }
        }
    }

    private func row(_ item: HifzItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(store.sura(item.sura)?.name ?? "") \(ArabicNumber.string(item.fromAya))–\(ArabicNumber.string(item.toAya))")
                .foregroundColor(.qText)
            Text("المراجعة: \(item.due.formatted(date: .abbreviated, time: .omitted)) • مرات المراجعة: \(ArabicNumber.string(item.reps))")
                .font(.caption).foregroundColor(.qSecondary)
        }
    }
}

struct HifzReviewSheet: View {
    let item: HifzItem
    let store: QuranStore
    var onGrade: (ReviewGrade) -> Void
    @State private var revealed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text("سمّع من حفظك ثم اكشف النص للتحقق").foregroundColor(.qSecondary)
                    if revealed {
                        Text(store.ayat(sura: item.sura, from: item.fromAya, to: item.toAya).map(\.text).joined(separator: " "))
                            .font(QuranFont.swiftUI(26)).lineSpacing(10).qCard()
                        HStack {
                            ForEach(ReviewGrade.allCases) { g in
                                Button(g.title) { onGrade(g) }.buttonStyle(.borderedProminent)
                                    .tint(g == .again ? Color.red : (g == .hard ? Color.orange : Color.qPrimary))
                            }
                        }
                    } else {
                        if let first = store.ayah(sura: item.sura, aya: item.fromAya) {
                            Text("البداية: \(first.text.split(separator: " ").prefix(3).joined(separator: " "))…")
                                .font(QuranFont.swiftUI(24))
                        }
                        Button("إظهار النص") { revealed = true }.buttonStyle(.borderedProminent).tint(.qPrimary)
                    }
                }
                .padding()
            }
            .navigationTitle("\(store.sura(item.sura)?.name ?? "") \(ArabicNumber.string(item.fromAya))–\(ArabicNumber.string(item.toAya))")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
