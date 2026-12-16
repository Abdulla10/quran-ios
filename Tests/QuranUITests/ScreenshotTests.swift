import UIKit
import XCTest

/// يلتقط صوراً حقيقية من داخل التطبيق وهو يعمل على المحاكي
final class ScreenshotTests: XCTestCase {
    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += args
        app.launch()
        XCTAssertTrue(tab(app, "المصحف").waitForExistence(timeout: 180))
        let splash = app.otherElements["splash"]
        let gone = NSPredicate(format: "exists == false")
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: splash)], timeout: 60)
        sleep(2)
        return app
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func back(_ app: XCUIApplication) {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        if b.exists { b.tap(); sleep(1) }
    }

    private func openTile(_ app: XCUIApplication, _ id: String) -> Bool {
        let tile = app.buttons[id]
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        guard tile.waitForExistence(timeout: 5) else { return false }
        tile.tap()
        sleep(2)
        return true
    }

    /// السماح بالموقع عند ظهور نافذة النظام (الموقع محدد مسبقاً على المحاكي: العين)
    private func allowLocation() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow While Using App", "Allow Once", "السماح أثناء استخدام التطبيق"] {
            let b = springboard.buttons[label]
            if b.waitForExistence(timeout: 4) { b.tap(); return }
        }
    }

    func testCaptureScreenshots() {
        continueAfterFailure = true
        var app = launch(["-lastPage", "50", "-theme", "light", "-readerMode", "mushaf"])
        shot("01-المصحف")

        // السطر الرابع من الصفحة (بعد عنوان السورة والبسملة) — آية فعلية
        app.staticTexts["mushaf-line-50-4"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(3)
        shot("02-خيارات-الآية")
        app.swipeDown(velocity: .fast)
        sleep(2)
        shot("03-تظليل-الآية")

        tab(app, "الفهرس").tap(); sleep(2)
        shot("04-الفهرس")
        app.buttons["الأجزاء"].firstMatch.tap(); sleep(2)
        shot("05-الأجزاء")

        tab(app, "البحث").tap(); sleep(1)
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap()
            field.typeText("الرحمن الرحيم")
            sleep(4)
            shot("06-البحث")
            // إلغاء البحث حتى يظهر شريط التبويب (في الآيباد يختفي أثناء البحث)
            let cancel = app.buttons["إلغاء"].firstMatch
            if cancel.exists { cancel.tap() } else {
                let key = app.keyboards.buttons["search"].firstMatch
                if key.exists { key.tap() }
            }
            sleep(2)
        }

        tab(app, "الاستماع").tap(); sleep(2)
        shot("07-الاستماع")

        tab(app, "المزيد").tap(); sleep(2)
        shot("08-المزيد")
        if openTile(app, "more-sun.and.horizon") {
            shot("09-الأذكار")
            let morning = app.buttons["أذكار الصباح"]
            if morning.waitForExistence(timeout: 5) { morning.tap(); sleep(3); shot("10-أذكار-الصباح"); back(app) }
            back(app)
        }
        if openTile(app, "more-circle.hexagongrid") {
            let b = app.buttons["tasbih-button"]
            for _ in 0..<7 { b.tap() }
            sleep(1)
            shot("11-السبحة")
            back(app)
        }
        if openTile(app, "more-moon.stars") { shot("12-التقويم-الهجري"); back(app) }
        if openTile(app, "more-clock") {
            allowLocation()
            sleep(4)
            shot("12ب-مواقيت-الصلاة")
            back(app)
        }
        if openTile(app, "more-location.north.line") {
            allowLocation()
            sleep(4)
            shot("12ج-القبلة")
            back(app)
        }
        if openTile(app, "more-chart.bar.xaxis") { shot("13-الورد-والإحصائيات"); back(app) }
        if openTile(app, "more-gearshape") {
            shot("14-الإعدادات")
            let link = app.buttons["تقرير التدقيق"]
            for _ in 0..<5 where !link.isHittable { app.swipeUp() }
            if link.exists { link.tap(); sleep(2); shot("15-تقرير-التدقيق") }
        }

        app.terminate()
        app = launch(["-lastPage", "1", "-theme", "dark", "-readerMode", "mushaf"])
        shot("16-الفاتحة-الوضع-الليلي")
        app.swipeRight(); sleep(2)
        shot("16ب-البقرة-الوضع-الليلي")
        tab(app, "الفهرس").tap(); sleep(2)
        shot("16ج-الفهرس-ليلاً")
        tab(app, "المزيد").tap(); sleep(2)
        shot("16د-المزيد-ليلاً")

        app.terminate()
        app = launch(["-lastPage", "3", "-theme", "light", "-readerMode", "text"])
        shot("17-القراءة-النصية")

        // الوضع الأفقي: صفحتان متقابلتان على الآيباد، وصفحة بعرض الشاشة على الآيفون
        app.terminate()
        app = launch(["-lastPage", "50", "-theme", "light", "-readerMode", "mushaf"])
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(4)
        shot("18-الوضع-الأفقي")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
    }
}
