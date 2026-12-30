import XCTest

final class EditorUITests: XCTestCase {
    @MainActor
    func testCanvasEditorAddEditUndoRedoAndSave() throws {
        let app = openOptionsEditor()
        attachScreenshot(of: app, named: "editor-options")

        // Text entry is presented as a sheet from the contextual toolbar.
        let addText = app.buttons["Add text"]
        XCTAssertTrue(addText.waitForExistence(timeout: 10))
        addText.tap()
        let field = app.descendants(matching: .any)["newSlideText"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        attachScreenshot(of: app, named: "editor-add-text-sheet")
        field.tap()
        field.typeText("Munnar")
        XCTAssertEqual(field.value as? String, "Munnar", "Text entry must reach the sheet before confirmation")
        attachScreenshot(of: app, named: "editor-entered-text")
        app.buttons["confirmSlideText"].tap()

        // The new layer is selected; Edit opens the same text sheet with its current value.
        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let selected = app.descendants(matching: .any)["selectedTextField"]
        XCTAssertTrue(selected.waitForExistence(timeout: 10))
        XCTAssertEqual(selected.value as? String, "Munnar")
        attachScreenshot(of: app, named: "editor-edit-text-sheet")
        // Replace the known value whether focus selects all text or leaves the caret at its end.
        selected.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        selected.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Munnar".count) + "Munnar again")
        app.buttons["Apply text"].tap()

        let undo = app.buttons["Undo edit"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        undo.tap()
        edit.tap()
        XCTAssertEqual(selected.value as? String, "Munnar")
        app.buttons["Cancel"].tap()
        let redo = app.buttons["Redo edit"]
        XCTAssertTrue(redo.isEnabled)
        redo.tap()
        edit.tap()
        XCTAssertEqual(selected.value as? String, "Munnar again")
        app.buttons["Cancel"].tap()

        app.buttons["Save to Photos"].tap()
        let allowSave = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allowSave.waitForExistence(timeout: 5) { allowSave.tap() }
        XCTAssertTrue(app.alerts["Saved to Photos"].waitForExistence(timeout: 90))
    }

    @MainActor
    func testEditedOptionSurvivesSwitchingAndSave() throws {
        let app = openOptionsEditor()
        app.buttons["Add text"].tap()
        let field = app.descendants(matching: .any)["newSlideText"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Keep this moment")
        app.buttons["confirmSlideText"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 15))

        let optionButtons = app.buttons.matching(NSPredicate(format:
            "label CONTAINS ' slides' AND NOT (label BEGINSWITH 'Share') AND NOT (label BEGINSWITH 'Save')"))
        let current = try XCTUnwrap(optionButtons.allElementsBoundByIndex.first { $0.isSelected })
        let currentLabel = current.label
        let other = try XCTUnwrap(optionButtons.allElementsBoundByIndex.first { !$0.isSelected })
        other.tap()
        XCTAssertTrue(app.buttons["Add text"].waitForExistence(timeout: 15), "The other option should open its own editor")
        app.buttons[currentLabel].tap()
        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 15))
        edit.tap()
        let restored = app.descendants(matching: .any)["selectedTextField"]
        XCTAssertTrue(restored.waitForExistence(timeout: 10))
        XCTAssertEqual(restored.value as? String, "Keep this moment")
        app.buttons["Cancel"].tap()
        attachScreenshot(of: app, named: "editor-restored-option")
        app.buttons["Save to Photos"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        XCTAssertTrue(app.alerts["Saved to Photos"].waitForExistence(timeout: 60))
    }

    @MainActor
    func testAdjustPhotoWarmthIsUndoable() throws {
        let app = openOptionsEditor()
        attachScreenshot(of: app, named: "editor-options-adjustment")

        // Select the photo on the visible canvas, then adjust it in the compact bottom sheet.
        let slide = app.images["slide-1"]
        XCTAssertTrue(slide.waitForExistence(timeout: 30))
        slide.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let adjust = app.buttons["adjustPhotoButton"]
        XCTAssertTrue(adjust.waitForExistence(timeout: 10))
        adjust.tap()
        let warmth = app.sliders["Warmth"]
        XCTAssertTrue(warmth.waitForExistence(timeout: 10))
        attachScreenshot(of: app, named: "editor-adjust-sheet")
        // Authored options already carry automatic warmth; a nearby target can be a no-op
        // within XCTest's slider tolerance. Use an endpoint and verify a real adjustment.
        let originalWarmth = warmth.value as? String
        warmth.adjust(toNormalizedSliderPosition: 0)
        XCTAssertNotEqual(warmth.value as? String, originalWarmth)
        app.buttons["Done"].tap()

        let undo = app.buttons["Undo edit"]
        let enabled = NSPredicate(format: "enabled == true")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: undo)], timeout: 5), .completed)
        undo.tap()
        let disabled = NSPredicate(format: "enabled == false")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: disabled, object: undo)], timeout: 5), .completed)
    }

    /// Every look offered opens, the look sharpens, and a sticker lands on it. Nothing is saved to Photos.
    @MainActor
    func testBrowseLooksAndAddASticker() throws {
        let app = openOptionsEditor()
        attachScreenshot(of: app, named: "looks-for-you")
        let title = app.descendants(matching: .any)["selectedStyle"]
        let covers = app.buttons.matching(NSPredicate(format: "label ENDSWITH ' slides'"))
        XCTAssertTrue((5...10).contains(covers.count), "\(covers.count) looks is not a short list")
        for place in 0..<covers.count {
            let cover = covers.element(boundBy: place), mood = cover.label
            cover.tap()
            XCTAssertTrue(app.images["slide-1"].waitForExistence(timeout: 20), "\(mood) opens")
            let drawing = app.descendants(matching: .any)["Updating preview"]
            XCTAssertTrue(drawing.waitForNonExistence(timeout: 60), "\(mood) finishes drawing")
            attachScreenshot(of: app, named: "looks-\(mood)-\(title.label.prefix(24))")
        }
        app.buttons["Sticker"].tap()
        let sticker = app.buttons["Add heart sticker"]
        XCTAssertTrue(sticker.waitForExistence(timeout: 10))
        attachScreenshot(of: app, named: "sticker-sheet")
        sticker.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Selected sticker"].waitForExistence(timeout: 10))
        attachScreenshot(of: app, named: "sticker-added")
    }

    /// Remix gives a different post, and undo brings the first one back. Nothing is saved to Photos.
    @MainActor
    func testRemixAndUndo() throws {
        let app = openOptionsEditor()
        let drawing = app.descendants(matching: .any)["Updating preview"]
        XCTAssertTrue(drawing.waitForNonExistence(timeout: 60))
        attachScreenshot(of: app, named: "remix-before")
        for round in 1...3 {
            app.buttons["Remix"].tap()
            XCTAssertTrue(drawing.waitForNonExistence(timeout: 60))
            attachScreenshot(of: app, named: "remix-\(round)")
        }
        for _ in 1...3 { app.buttons["Undo edit"].tap() }
        XCTAssertTrue(drawing.waitForNonExistence(timeout: 60))
        XCTAssertFalse(app.buttons["Undo edit"].isEnabled)
        attachScreenshot(of: app, named: "remix-undone")
    }

    @MainActor
    private func openOptionsEditor() -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        // The importer seed creates a deterministic three-photo incoming batch and opens Review.
        app.launchArguments = ["--seed-incoming-batch", "--bundled-themes", "-ak14.modelAssist", "NO"]
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Review your selection"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.staticTexts["exactSetCount"].label, "All 3 photos will be used")
        let generate = app.buttons["Create options"]
        XCTAssertTrue(generate.waitForExistence(timeout: 20))
        generate.tap()
        XCTAssertTrue(app.descendants(matching: .any)["selectedStyle"].waitForExistence(timeout: 300))
        XCTAssertTrue(app.buttons["Save to Photos"].waitForExistence(timeout: 30))
        return app
    }

    @MainActor
    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
