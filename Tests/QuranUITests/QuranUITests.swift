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
        app.launchArguments += ["-lastPage", "50", "-readerMode", "mushaf"]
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
        app.launchArguments += ["-lastPage", "50", "-readerMode", "mushaf"]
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

    /// زر العلامة المرجعية: الضغط يحفظ الصفحة ويظهر رسالة، والضغط مرة ثانية يشيلها
    func testBookmarkButtonTogglesAndShowsMessage() {
        app.terminate()
        app.launchArguments += ["-lastPage", "77", "-readerMode", "mushaf"]
        app.launch()
        XCTAssertTrue(tab(app, "المصحف").waitForExistence(timeout: 120))
        let splash = app.otherElements["splash"]
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: splash)], timeout: 60)
        XCTAssertTrue(app.descendants(matching: .any)["mushaf-page-77"].firstMatch.waitForExistence(timeout: 10))
        let button = app.buttons["bookmark-page"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        XCTAssertTrue(app.descendants(matching: .any)["bookmark-toast"].firstMatch.waitForExistence(timeout: 3))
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
}
