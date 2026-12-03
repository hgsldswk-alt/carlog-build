import XCTest

final class FlowUITests: XCTestCase {
    private let outback = "home-car-1A000000-0000-0000-0000-000000000001"

    override func setUpWithError() throws {
        self.continueAfterFailure = false
        self.executionTimeAllowance = 900
    }

    func testSeedFlowAndPurchaseGates() {
        let app = self.launch()
        XCTAssertTrue(self.element(app, "hero-overdue").waitForExistence(timeout: 10))
        XCTAssertTrue(self.element(app, "hero-details").label.contains("300"))
        self.tap(app, "hero-complete")
        XCTAssertTrue(self.element(app, "hero-multi").waitForExistence(timeout: 6))
        XCTAssertTrue(self.element(app, "hero-details").label.contains("820"))
        let old = self.element(app, "hero-task").label
        self.tap(app, "home-log")
        self.tap(app, "log-task-oil")
        self.tap(app, "log-save")
        let task = self.element(app, "hero-task")
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label != %@", old), object: task)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 6), .completed)
        self.tap(app, self.outback)
        self.tap(app, "vehicle-service-card")
        XCTAssertTrue(self.element(app, "shop-screen").waitForExistence(timeout: 6))
        self.tap(app, "shop-close")
        self.tap(app, "vehicle-report")
        XCTAssertTrue(self.element(app, "report-pdf").waitForExistence(timeout: 8))
        self.tap(app, "report-close")
        self.tap(app, "vehicle-report")
        XCTAssertTrue(self.element(app, "paywall-screen").waitForExistence(timeout: 6))
        self.shot("paid-01-paywall")
        self.tap(app, "paywall-close")
        self.tap(app, "tab-home")
        self.tap(app, "home-add-car", horizontal: true)
        XCTAssertTrue(self.element(app, "paywall-screen").waitForExistence(timeout: 6))
    }

    func testPaywallCanCloseAndDeniedStateOffersSettings() {
        let app = self.launch(["-state-normal", "-paywall", "-denied"])
        XCTAssertTrue(self.element(app, "paywall-screen").waitForExistence(timeout: 8))
        self.tap(app, "paywall-close")
        XCTAssertTrue(app.buttons["notifications-settings"].firstMatch.waitForExistence(timeout: 8))
    }

    func testPaidHeroStates() {
        let states = ["normal", "today", "overdue", "clear", "garage", "manual", "multi"]
        for (index, state) in states.enumerated() {
            let app = self.launch(["-state-" + state, "-pro"])
            XCTAssertTrue(self.element(app, "hero-" + state).waitForExistence(timeout: 10), state)
            self.shot(String(format: "paid-%02d-state-%@", index + 2, state))
            app.terminate()
        }
    }

    func testStoreScreenshots() {
        for lang in ["en", "zh-Hans", "zh-Hant", "ja"] {
            let app = self.launch(["-state-store", "-pro"], lang: lang)
            XCTAssertTrue(self.element(app, "hero-multi").waitForExistence(timeout: 10))
            self.shot("store-" + lang + "-01-home")
            self.tap(app, "home-log")
            self.tap(app, "log-task-oil")
            self.shot("store-" + lang + "-02-log")
            self.tap(app, "log-close")
            self.tap(app, self.outback)
            XCTAssertTrue(self.element(app, "vehicle-screen").waitForExistence(timeout: 6))
            self.shot("store-" + lang + "-03-shop")
            self.tap(app, "vehicle-report")
            XCTAssertTrue(self.element(app, "report-pdf").waitForExistence(timeout: 8))
            self.shot("store-" + lang + "-04-resale")
            self.tap(app, "tab-records")
            XCTAssertTrue(app.textFields["history-search"].firstMatch.waitForExistence(timeout: 6))
            self.shot("store-" + lang + "-05-records")
            app.terminate()
        }
    }

    func testReviewDemo() {
        let app = self.launch(["-state-normal"])
        XCTAssertTrue(self.element(app, "home-screen").waitForExistence(timeout: 10))
        sleep(2)
        sleep(4)

        self.tap(app, "home-log")
        XCTAssertTrue(self.element(app, "log-screen").waitForExistence(timeout: 6))
        sleep(2)
        self.tap(app, "log-task-oil")
        sleep(2)
        self.tap(app, "log-save")
        sleep(2)

        self.tap(app, "tab-records")
        let record = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history-entry-")).firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 6))
        XCTAssertTrue(record.label.contains("Oil change"))
        sleep(2)
        sleep(4)
        self.tap(app, record.identifier)
        XCTAssertTrue(self.element(app, "detail-screen").waitForExistence(timeout: 6))
        sleep(2)
        sleep(4)
        self.tap(app, "detail-close")
        sleep(2)

        self.tap(app, "tab-home")
        sleep(2)
        self.tap(app, self.outback)
        XCTAssertTrue(self.element(app, "vehicle-screen").waitForExistence(timeout: 6))
        sleep(2)
        self.tap(app, "vehicle-report")
        XCTAssertTrue(self.element(app, "report-pdf").waitForExistence(timeout: 8))
        XCTAssertTrue(self.element(app, "report-share").exists)
        sleep(2)
        sleep(6)
        self.tap(app, "report-cover")
        XCTAssertTrue(self.element(app, "share-send").waitForExistence(timeout: 8))
        sleep(2)
        sleep(4)
        self.tap(app, "share-close")
        sleep(2)
        if !app.buttons["report-close"].firstMatch.isHittable {
            app.swipeDown()
            sleep(2)
        }
        self.tap(app, "report-close")
        sleep(2)

        self.tap(app, "vehicle-report")
        XCTAssertTrue(self.element(app, "paywall-screen").waitForExistence(timeout: 6))
        let purchase = app.buttons["paywall-buy"].firstMatch
        let restore = app.buttons["paywall-restore"].firstMatch
        XCTAssertTrue(purchase.waitForExistence(timeout: 6))
        XCTAssertTrue(restore.exists)
        sleep(2)
        if !purchase.isHittable || !restore.isHittable {
            app.swipeUp()
            sleep(2)
        }
        XCTAssertTrue(purchase.isHittable)
        sleep(6)
        if !app.buttons["paywall-close"].firstMatch.isHittable {
            app.swipeDown()
            sleep(2)
        }
        self.tap(app, "paywall-close")
        sleep(2)

        self.tap(app, "tab-settings")
        XCTAssertTrue(self.element(app, "settings-screen").waitForExistence(timeout: 6))
        sleep(2)
        let contact = app.buttons["settings-feedback"].firstMatch
        for _ in 0..<4 {
            if contact.exists && contact.isHittable { break }
            app.swipeUp()
            sleep(2)
        }
        XCTAssertTrue(contact.exists && contact.isHittable)
        sleep(4)
    }

    private func launch(_ extra: [String] = [], lang: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        let locale = ["en": "en_US", "zh-Hans": "zh_CN", "zh-Hant": "zh_TW", "ja": "ja_JP"][lang] ?? "en_US"
        app.launchArguments = ["-ui-testing", "-seed", "-AppleLanguages", "(" + lang + ")", "-AppleLocale", locale,
                               "-UIUserInterfaceStyle", "Light"] + extra
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ app: XCUIApplication, _ id: String, horizontal: Bool = false) {
        let button = app.buttons.matching(identifier: id).firstMatch
        let start = Date.now
        while Date.now.timeIntervalSince(start) < 2 && (!button.exists || !button.isHittable) {
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.12))
        }
        for _ in 0..<4 {
            if button.exists && button.isHittable { button.tap(); return }
            if horizontal {
                app.scrollViews["car-strip"].firstMatch.swipeLeft()
            } else {
                app.swipeUp()
            }
        }
        XCTFail("Button unavailable: " + id)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        self.add(attachment)
    }
}
