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
        XCTAssertTrue(app.otherElements["mushaf-page-2"].waitForExistence(timeout: 5))
    }

    func testSwipeThroughPagesWithoutCrash() {
        tab(app, "المصحف").tap()
        for _ in 0..<15 { app.swipeRight() }
        for _ in 0..<5 { app.swipeLeft() }
        XCTAssertTrue(tab(app, "المصحف").exists)
    }

    func testSearchReturnsResults() {
        tab(app, "البحث").tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("الرحمن الرحيم")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'نتيجة'")).firstMatch.waitForExistence(timeout: 5))
    }

    func testTasbihCounts() {
        tab(app, "المزيد").tap()
        app.buttons["more-circle.hexagongrid"].tap()
        let button = app.buttons["tasbih-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        button.tap()
        XCTAssertTrue(button.label.contains("2") || button.label.contains("٢"))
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
