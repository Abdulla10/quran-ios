import UIKit
import XCTest

/// زر التبويب: في الآيفون داخل شريط التبويب السفلي، وفي الآيباد (iOS 18) شريط علوي يظهر كأزرار
func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement {
    let bar = app.tabBars.buttons[name]
    return bar.exists ? bar : app.buttons[name].firstMatch
}

final class QuranUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-startFullScreen", "NO"]
        app.launch()
        XCTAssertTrue(tab(app, "المصحف").waitForExistence(timeout: 120), "لم تظهر الواجهة الرئيسية بعد التحقق")
    }

    func testAllTabsOpen() {
        for name in ["الفهرس", "البحث", "الاستماع", "المزيد", "المصحف"] {
            tab(app, name).tap()
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10), name)
        }
    }

    func testOpenSuraFromIndexShowsMushafPage() {
        tab(app, "الفهرس").tap()
        let sura = app.buttons["sura-2"]
        XCTAssertTrue(sura.waitForExistence(timeout: 5))
        sura.tap()
        XCTAssertTrue(app.descendants(matching: .any)["mushaf-page-2"].firstMatch.waitForExistence(timeout: 5))
    }

    /// التقليب من اليمين إلى اليسار: السحب نحو اليمين ينقل إلى الصفحة التالية كما في المصحف الورقي
    func testPageTurnDirectionIsRightToLeft() {
        app.terminate()
        app.launchArguments += ["-startFullScreen", "NO", "-lastPage", "50", "-readerMode", "mushaf"]
        app.launch()
        XCTAssertTrue(tab(app, "المصحف").waitForExistence(timeout: 120))
        if XCUIDevice.shared.orientation.isLandscape { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.descendants(matching: .any)["mushaf-page-50"].firstMatch.waitForExistence(timeout: 10))
        app.swipeRight()
        XCTAssertTrue(app.descendants(matching: .any)["mushaf-page-51"].firstMatch.waitForExistence(timeout: 10), "السحب لليمين يجب أن يفتح الصفحة التالية")
        app.swipeLeft()
        XCTAssertTrue(app.descendants(matching: .any)["mushaf-page-50"].firstMatch.waitForExistence(timeout: 10))
    }

    /// الوضع الأفقي: على الآيباد تظهر صفحتان متقابلتان (الفردية يميناً)، وعلى الآيفون صفحة واحدة بلا قص
    func testLandscapeLayout() {
        app.terminate()
        app.launchArguments += ["-startFullScreen", "NO", "-lastPage", "50", "-readerMode", "mushaf"]
        app.launch()
        XCTAssertTrue(tab(app, "المصحف").waitForExistence(timeout: 120))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(3)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let right = app.descendants(matching: .any)["mushaf-page-49"].firstMatch, left = app.descendants(matching: .any)["mushaf-page-50"].firstMatch
            XCTAssertTrue(right.waitForExistence(timeout: 10) && left.exists, "صفحتان متقابلتان")
            XCTAssertGreaterThan(right.frame.midX, left.frame.midX, "الصفحة الفردية على اليمين")
            XCTAssertLessThanOrEqual(right.frame.maxX, app.frame.maxX + 1)
            XCTAssertGreaterThanOrEqual(left.frame.minX, app.frame.minX - 1)
        } else {
            XCTAssertTrue(app.descendants(matching: .any)["mushaf-page-50"].firstMatch.waitForExistence(timeout: 10))
        }
    }

    func testSwipeThroughPagesWithoutCrash() {
        tab(app, "المصحف").tap()
        for _ in 0..<15 { app.swipeRight() }
        for _ in 0..<5 { app.swipeLeft() }
        XCTAssertTrue(tab(app, "المصحف").exists)
    }

    /// المصحف يفتح بملء الشاشة مباشرة، ولمسة على الصفحة تُظهر القوائم ولمسة ثانية تخفيها، والضغط المطوّل يفتح خيارات الآية
    func testOpensFullScreenAndTapTogglesBars() {
        app.terminate()
        let a = XCUIApplication()
        a.launchArguments += ["-startFullScreen", "YES", "-fullScreenHintShown", "YES", "-lastPage", "50", "-readerMode", "mushaf"]
        a.launch()
        let page = a.descendants(matching: .any)["mushaf-page-50"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 180))
        let splash = a.otherElements["splash"]
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: splash)], timeout: 60)
        sleep(1)
        let bookmark = a.buttons["bookmark-page"]
        XCTAssertFalse(bookmark.exists && bookmark.isHittable, "القوائم يجب أن تكون مخفية عند الفتح")
        let before = page.frame
        XCTAssertFalse(a.tabBars.firstMatch.exists && a.tabBars.firstMatch.isHittable, "لا شريط تبويب في ملء الشاشة")
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5), "اللمس يُظهر القوائم")
        XCTAssertTrue(tab(a, "الفهرس").waitForExistence(timeout: 5))
        XCTAssertTrue(a.descendants(matching: .any)["immersive-top"].exists, "شريط السورة والصفحة فوق")
        XCTAssertEqual(page.frame, before, "القوائم فوق الصفحة ولا تحرّكها")
        XCTAssertFalse(a.tabBars.firstMatch.exists && a.tabBars.firstMatch.isHittable, "القائمة الشفافة بدل شريط التبويب")
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: bookmark)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed, "لمسة ثانية تخفي القوائم")
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(forDuration: 1.2)
        XCTAssertTrue(a.buttons["إغلاق"].waitForExistence(timeout: 5), "الضغط المطوّل يفتح خيارات الآية")
    }

    /// زر العلامة المرجعية: الضغط يحفظ الصفحة ويظهر رسالة، والضغط مرة ثانية يشيلها
    func testBookmarkButtonTogglesAndShowsMessage() {
        app.terminate()
        app.launchArguments += ["-startFullScreen", "NO", "-lastPage", "77", "-readerMode", "mushaf"]
        app.launch()
        XCTAssertTrue(tab(app, "المصحف").waitForExistence(timeout: 120))
        let splash = app.otherElements["splash"]
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: splash)], timeout: 60)
        XCTAssertTrue(app.descendants(matching: .any)["mushaf-page-77"].firstMatch.waitForExistence(timeout: 10))
        let button = app.buttons["bookmark-page"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        // إذا بقيت علامة من محاولة سابقة نزيلها أولاً لنبدأ من صفحة غير محفوظة
        if button.label == "إزالة العلامة المرجعية للصفحة" { button.tap(); sleep(3) }
        let saved = NSPredicate(format: "label == %@", "إزالة العلامة المرجعية للصفحة")
        for _ in 0..<3 {
            if button.isHittable { button.tap() }
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: saved, object: button)], timeout: 5) == .completed { break }
        }
        XCTAssertEqual(button.label, "إزالة العلامة المرجعية للصفحة")
        tab(app, "الفهرس").tap()
        app.buttons["المحفوظات"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "صفحة ٧٧")).firstMatch.waitForExistence(timeout: 5))
        tab(app, "المصحف").tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        let removed = NSPredicate(format: "label == %@", "إضافة علامة مرجعية للصفحة")
        expectation(for: removed, evaluatedWith: button)
        waitForExpectations(timeout: 5)
    }

    func testSearchReturnsResults() {
        tab(app, "البحث").tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("الرحمن الرحيم")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'نتيجة'")).firstMatch.waitForExistence(timeout: 5))
    }


    func testIntegrityReportShowsChecks() {
        tab(app, "المزيد").tap()
        app.buttons["more-gearshape"].tap()
        let link = app.buttons["تقرير التدقيق"]
        for _ in 0..<6 where !link.isHittable { app.swipeUp() }
        link.tap()
        let check = app.staticTexts["بصمة كل آية على حدة"]
        for _ in 0..<8 where !check.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(check.exists)
    }

    func testLaunchPerformance() {
        measure(metrics: [XCTApplicationLaunchMetric()]) { XCUIApplication().launch() }
    }

    /// الاستماع: تشغيل سورة يُظهر المشغل المصغر، ويفتح واجهة التشغيل الكاملة بخياراتها
    func testListeningMiniAndFullPlayer() {
        tab(app, "الاستماع").tap()
        let play = app.buttons["play-sura-2"]
        let splash = app.otherElements["splash"]
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: splash)], timeout: 60)
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()
        let mini = app.buttons["mini-player"]
        XCTAssertTrue(mini.waitForExistence(timeout: 10), "المشغل المصغر يظهر أثناء التلاوة")
        tab(app, "الفهرس").tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 5), "المشغل المصغر يبقى ظاهراً عند التنقل")
        mini.tap()
        XCTAssertTrue(app.staticTexts["player-position"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["rate-menu"].exists || app.otherElements["rate-menu"].exists)
        XCTAssertTrue(app.buttons["sleep-menu"].exists || app.otherElements["sleep-menu"].exists)
        app.buttons["إغلاق"].firstMatch.tap()
        let position = app.staticTexts["player-position"]
        let notExists = NSPredicate(format: "exists == false")
        if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: notExists, object: position)], timeout: 5) != .completed {
            app.swipeDown(velocity: .fast)
            _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: notExists, object: position)], timeout: 5)
        }
        let stop = app.buttons["إيقاف التلاوة"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "زر الإيقاف في المشغل المصغر")
        stop.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: mini)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 10), .completed, "المشغل المصغر يختفي بعد الإيقاف")
    }

    /// قوائم الاستماع: إنشاء قائمة من سورتين وظهورها
    func testCreatePlaylist() {
        tab(app, "الاستماع").tap()
        let link = app.buttons["playlists-link"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
        app.buttons["new-playlist"].firstMatch.tap()
        let name = app.textFields["playlist-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Test 1")
        app.buttons["pick-sura-1"].firstMatch.tap()
        app.buttons["pick-sura-2"].firstMatch.tap()
        app.buttons["save-playlist"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Test 1"].waitForExistence(timeout: 5))
    }

    /// الأذكار صفحة صفحة: آية الكرسي ثم الإخلاص، والضغط ثلاث مرات ينقل تلقائياً للذكر التالي
    func testAdhkarPagesAutoAdvanceAfterCount() {
        tab(app, "المزيد").tap()
        let tile = app.descendants(matching: .any)["more-sun.and.horizon"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let morning = app.buttons["adhkar-morning"]
        XCTAssertTrue(morning.waitForExistence(timeout: 5))
        morning.tap()
        let label = app.staticTexts["dhikr-page-label"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        let clean = label.label.unicodeScalars.filter { !(0x2066...0x2069).contains($0.value) }
        XCTAssertEqual(String(String.UnicodeScalarView(clean)), "١ | ٢٥")
        tapVisibleCounter()   // آية الكرسي مرة واحدة
        expectation(for: NSPredicate(format: "label CONTAINS %@", "٢"), evaluatedWith: label)
        waitForExpectations(timeout: 5)
        for _ in 0..<3 {
            tapVisibleCounter()
            usleep(300_000)
        }
        expectation(for: NSPredicate(format: "label CONTAINS %@", "٣"), evaluatedWith: label)
        waitForExpectations(timeout: 5)
    }

    /// فهرس الصفحات: يظهر ويفتح الصفحة المختارة في المصحف
    func testPagesIndexOpensPage() {
        tab(app, "الفهرس").tap()
        let seg = app.buttons["الصفحات"].firstMatch
        XCTAssertTrue(seg.waitForExistence(timeout: 10))
        seg.tap()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "page-row-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "صفوف الصفحات ظاهرة")
        let id = row.identifier
        let page = Int(id.replacingOccurrences(of: "page-row-", with: "")) ?? 0
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["mushaf-page-\(page)"].firstMatch.waitForExistence(timeout: 10), "فُتحت صفحة \(page)")
    }

    /// صفحات الأذكار المجاورة موجودة في الشجرة، فنضغط عدّاد الصفحة الظاهرة فقط
    private func tapVisibleCounter() {
        let all = app.buttons.matching(identifier: "dhikr-counter")
        for k in 0..<all.count where all.element(boundBy: k).isHittable {
            all.element(boundBy: k).tap()
            return
        }
        XCTFail("لا يوجد عدّاد ظاهر")
    }
}
