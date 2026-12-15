import XCTest

final class QuranUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["المصحف"].waitForExistence(timeout: 20), "لم تظهر الواجهة الرئيسية بعد التحقق")
    }

    func testAllTabsOpen() {
        for tab in ["الفهرس", "البحث", "الاستماع", "المزيد", "المصحف"] {
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5), tab)
        }
    }

    func testOpenSuraFromIndexShowsMushafPage() {
        app.tabBars.buttons["الفهرس"].tap()
        let sura = app.buttons["sura-2"]
        XCTAssertTrue(sura.waitForExistence(timeout: 5))
        sura.tap()
        XCTAssertTrue(app.otherElements["mushaf-page-2"].waitForExistence(timeout: 5))
    }

    func testSwipeThroughPagesWithoutCrash() {
        app.tabBars.buttons["المصحف"].tap()
        for _ in 0..<15 { app.swipeRight() }
        for _ in 0..<5 { app.swipeLeft() }
        XCTAssertTrue(app.tabBars.buttons["المصحف"].exists)
    }

    func testSearchReturnsResults() {
        app.tabBars.buttons["البحث"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("الرحمن الرحيم")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'نتيجة'")).firstMatch.waitForExistence(timeout: 5))
    }

    func testTasbihCounts() {
        app.tabBars.buttons["المزيد"].tap()
        app.buttons["more-circle.hexagongrid"].tap()
        let button = app.buttons["tasbih-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        button.tap()
        XCTAssertTrue(button.label.contains("2") || button.label.contains("٢"))
    }

    func testIntegrityReportShowsChecks() {
        app.tabBars.buttons["المزيد"].tap()
        app.buttons["more-gearshape"].tap()
        app.buttons["تقرير التدقيق"].tap()
        XCTAssertTrue(app.staticTexts["بصمة كل آية على حدة"].waitForExistence(timeout: 5))
    }

    func testLaunchPerformance() {
        measure(metrics: [XCTApplicationLaunchMetric()]) { XCUIApplication().launch() }
    }
}
