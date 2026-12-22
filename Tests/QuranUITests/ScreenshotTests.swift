import UIKit
import XCTest

/// يلتقط صوراً حقيقية من داخل التطبيق وهو يعمل على المحاكي
final class ScreenshotTests: XCTestCase {
    private func launch(_ args: [String], fullScreen: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-startFullScreen", fullScreen ? "YES" : "NO", "-fullScreenHintShown", "YES"] + args
        app.launch()
        if fullScreen {
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "mushaf-page-")).firstMatch.waitForExistence(timeout: 180))
            // أول تشغيل ينزّل خطوط صفحات المصحف؛ الصور تُلتقط بعد اكتمالها
            let dl = app.descendants(matching: .any)["fonts-downloading"].firstMatch
            _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: dl)], timeout: 300)
            XCTAssertFalse(app.descendants(matching: .any)["fonts-failed"].firstMatch.exists, "تعذر تنزيل الخطوط")
        } else {
            XCTAssertTrue(tab(app, "المصحف").waitForExistence(timeout: 180))
        }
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
        let pagesSeg = app.buttons["الصفحات"].firstMatch
        if pagesSeg.waitForExistence(timeout: 5) {
            pagesSeg.tap(); sleep(2); shot("04ب-فهرس-الصفحات")
            app.buttons["السور"].firstMatch.tap(); sleep(1)
        }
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
        let playlistsLink = app.buttons["playlists-link"]
        if playlistsLink.waitForExistence(timeout: 5) {
            playlistsLink.tap(); sleep(2); shot("07ب-قوائم-الاستماع"); back(app)
        }
        let downloadsLink = app.buttons["downloads-link"]
        if downloadsLink.waitForExistence(timeout: 5) {
            downloadsLink.tap(); sleep(2); shot("07ج-التنزيلات"); back(app)
        }
        let playFatiha = app.buttons["play-sura-2"]
        if playFatiha.waitForExistence(timeout: 5) {
            playFatiha.tap(); sleep(6)
            shot("07د-المشغل-المصغر")
            let mini = app.buttons["mini-player"]
            if mini.waitForExistence(timeout: 5) {
                mini.tap(); sleep(4)
                shot("07هـ-واجهة-التشغيل")
                app.buttons["إغلاق"].firstMatch.tap(); sleep(1)
            }
            let stop = app.buttons["إيقاف التلاوة"].firstMatch
            if stop.exists { stop.tap(); sleep(1) }
        }

        tab(app, "المزيد").tap(); sleep(2)
        shot("08-المزيد")
        if openTile(app, "more-sun.and.horizon") {
            shot("09-الأذكار")
            let morning = app.buttons["adhkar-morning"]
            if morning.waitForExistence(timeout: 5) { morning.tap(); sleep(3); shot("10-أذكار-الصباح"); back(app) }
            back(app)
        }
        if openTile(app, "more-moon.stars") { shot("12-التقويم-الهجري"); back(app) }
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

    /// صفحات المراجعة البصرية لمحاذاة التطويل والوضع الليلي (اختبار مستقل حتى لا يتجاوز الوقت المسموح)
    func testCaptureMushafPages() {
        for (pg, theme) in [(1, "light"), (2, "light"), (108, "light"), (109, "dark"), (293, "light"), (345, "light"), (577, "light"), (604, "light")] {
            let app = launch(["-lastPage", "\(pg)", "-theme", theme, "-readerMode", "mushaf"], fullScreen: true)
            sleep(2)
            shot("19-صفحة-\(pg)-\(theme)")
            app.terminate()
        }
    }
}
