import XCTest

/// تدقيق إمكانية الوصول من Apple: التباين، مساحات اللمس، ووصف العناصر لقارئ الشاشة
final class AccessibilityTests: XCTestCase {
    private func audit(_ app: XCUIApplication, _ screen: String) throws {
        if #available(iOS 17.0, *) {
            var issues: [String] = []
            try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription]) { issue in
                // عناصر النظام خارج التطبيق (لوحة المفاتيح، شريط الحالة) لا تُحتسب
                guard let el = issue.element else { return true }
                // عنصر مخفي جزئياً تحت شريط التبويب عند حافة القائمة: يقيس التدقيق تباينه مع الشريط لا مع خلفيته الحقيقية
                let bar = app.tabBars.firstMatch
                if bar.exists, el.frame.maxY > bar.frame.minY - 1 { return true }
                if !app.windows.firstMatch.frame.contains(el.frame) { return true }
                issues.append("\(screen): \(issue.compactDescription) — \(el.label)")
                return true
            }
            let report = XCTAttachment(string: issues.joined(separator: "\n"))
            report.name = "تدقيق-الوصول-\(screen)"
            report.lifetime = .keepAlways
            add(report)
            XCTAssertTrue(issues.isEmpty, issues.joined(separator: "\n"))
        }
    }

    func testAccessibilityAuditLightAndDark() throws {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-startFullScreen", "NO", "-lastPage", "50", "-theme", theme, "-readerMode", "mushaf"]
            app.launch()
            XCTAssertTrue(tab(app, "المصحف").waitForExistence(timeout: 120))
            sleep(2)
            try audit(app, "المصحف-\(theme)")
            for name in ["الفهرس", "الاستماع", "المزيد"] {
                tab(app, name).tap()
                sleep(2)
                try audit(app, "\(name)-\(theme)")
            }
            app.terminate()
        }
    }
}
