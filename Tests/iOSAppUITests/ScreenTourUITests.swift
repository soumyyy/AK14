import XCTest

/// Walks the main flow and keeps a screenshot of every screen for design review.
final class ScreenTourUITests: XCTestCase {
    @MainActor
    func testStudioFlow() throws {
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-ak14.modelAssist", "NO"]
        app.terminate()
        app.launch()
        let portrait = NSPredicate { _, _ in app.frame.height > app.frame.width }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: portrait, object: app)], timeout: 10), .completed)
        XCTAssertTrue(app.staticTexts["Choose photos for your story."].waitForExistence(timeout: 30))
        snap(app, "studio-01-photos")
        app.buttons["dateRangeFilter"].tap()
        XCTAssertTrue(app.staticTexts["From"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["To"].exists)
        snap(app, "studio-01-date-range")
        app.buttons["Done"].tap()
        app.terminate()
        app.launchArguments = ["--seed-incoming-batch", "-ak14.modelAssist", "NO"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Review your selection"].waitForExistence(timeout: 30))
        snap(app, "studio-02-review")
        app.buttons["Create options"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["selectedStyle"].waitForExistence(timeout: 120))
        XCTAssertTrue(app.buttons["Save to Photos"].waitForExistence(timeout: 20))
        let canvas = app.descendants(matching: .any)["editorCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 20))
        XCTAssertEqual(canvas.frame.minX, app.frame.minX, accuracy: 1)
        XCTAssertEqual(canvas.frame.width, app.frame.width, accuracy: 1)
        XCTAssertTrue(app.buttons["Add text"].isHittable)
        XCTAssertTrue(app.buttons["Share slides"].isHittable)
        snap(app, "studio-03-carousel")
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = NSPredicate { _, _ in app.frame.width > app.frame.height }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: landscape, object: app)], timeout: 10), .completed)
        let largePreview = NSPredicate { _, _ in canvas.frame.height >= 180 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: largePreview, object: canvas)], timeout: 10), .completed)
        XCTAssertTrue(app.buttons["Add text"].isHittable)
        XCTAssertTrue(app.buttons["Save to Photos"].isHittable)
        snap(app, "studio-04-landscape")
    }

    @MainActor
    func testScreenTour() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-ak14.modelAssist", "NO"]
        app.launch()
        snap(app, "01-launch")
        let access = app.buttons["photosPermissionCTA"]
        if access.waitForExistence(timeout: 5) { access.tap() }
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if system.buttons["Allow Full Access"].waitForExistence(timeout: 5) { system.buttons["Allow Full Access"].tap() }
        XCTAssertTrue(app.staticTexts["Choose photos for your story."].waitForExistence(timeout: 20))
        if app.buttons["Find photos"].waitForExistence(timeout: 10) { app.buttons["Find photos"].tap() }
        XCTAssertTrue(app.buttons["photo-1"].waitForExistence(timeout: 20))
        app.buttons["Selection options"].tap()
        let selectNone = app.buttons["Select none"]
        XCTAssertTrue(selectNone.waitForExistence(timeout: 10))
        selectNone.tap()
        app.buttons["photo-1"].tap()
        app.buttons["photo-2"].tap()
        XCTAssertTrue(app.staticTexts["2 photos selected"].waitForExistence(timeout: 10))
        snap(app, "02-choose-photos")
        app.swipeUp(); snap(app, "03-choose-photos-scrolled"); app.swipeDown()
        let review = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue with '")).firstMatch
        XCTAssertTrue(review.waitForExistence(timeout: 15)); review.tap()
        XCTAssertTrue(app.staticTexts["Review your selection"].waitForExistence(timeout: 60))
        snap(app, "04-review")
        app.swipeUp(); snap(app, "05-review-scrolled")
        let generate = app.buttons["Create options"]
        XCTAssertTrue(generate.waitForExistence(timeout: 20)); generate.tap()
        Thread.sleep(forTimeInterval: 1.5); snap(app, "06-generating")
        XCTAssertTrue(app.descendants(matching: .any)["selectedStyle"].waitForExistence(timeout: 300))
        Thread.sleep(forTimeInterval: 2); snap(app, "07-options")
        let slide = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Slide '")).firstMatch
        if slide.waitForExistence(timeout: 10) { slide.tap(); Thread.sleep(forTimeInterval: 1); snap(app, "08-photo-selected") }
        if app.buttons["adjustPhotoButton"].waitForExistence(timeout: 5) {
            app.buttons["adjustPhotoButton"].tap(); Thread.sleep(forTimeInterval: 1); snap(app, "09-adjust")
        }
    }

    @MainActor private func snap(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }
}
