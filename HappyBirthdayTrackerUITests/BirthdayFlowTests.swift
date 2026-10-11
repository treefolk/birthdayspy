import XCTest

final class BirthdayFlowTests: XCTestCase {
    @MainActor
    func testTimelineStartsAtNextBirthdayAndScrollsBothWays() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-timeline"]
        app.launch()
        let calendar = Calendar(identifier: .gregorian)
        let month = calendar.component(.month, from: Date())
        let day = calendar.component(.day, from: Date())
        let nextMonth = day <= 15 ? month : month % 12 + 1
        let next = app.buttons["birthdayRow-Month \(nextMonth)"]
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        XCTAssertTrue(next.isHittable)
        let previousMonth = (nextMonth + 10) % 12 + 1
        let previous = app.buttons["pastBirthdayRow-Month \(previousMonth)"]
        app.swipeDown()
        XCTAssertTrue(previous.isHittable)
        let laterMonth = nextMonth % 12 + 1
        let later = app.buttons["birthdayRow-Month \(laterMonth)"]
        for _ in 0..<12 where !later.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        }
        XCTAssertTrue(later.isHittable)
    }

    @MainActor
    func testVersionHistoryOpensShowsNewestFirstAndCloses() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        let history = app.buttons["openVersionHistory"]
        XCTAssertTrue(history.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["openSettings"].exists)
        history.tap()
        XCTAssertTrue(app.navigationBars["What’s New"].waitForExistence(timeout: 5))
        let list = app.collectionViews["versionHistoryList"]
        let versions = ["1.4", "1.3.2", "1.3.1", "1.3", "1.2", "1.1", "1.0"]
        var previousY: CGFloat = -1
        for (index, version) in versions.enumerated() {
            let header = app.staticTexts["versionHeader-\(version)"]
            for _ in 0..<4 where !header.isHittable { list.swipeUp() }
            XCTAssertTrue(header.exists)
            XCTAssertTrue(app.staticTexts["versionDescription-\(version)"].exists)
            // Headers can scroll, so ordering is additionally verified by the unit test.
            if index < 2 {
                XCTAssertGreaterThan(header.frame.minY, previousY)
                previousY = header.frame.minY
            }
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Version history"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["closeVersionHistory"].tap()
        XCTAssertTrue(history.waitForExistence(timeout: 5))
    }

    @MainActor
    func testBackupControlsAvailable() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["openSettings"].waitForExistence(timeout: 15))
        app.buttons["openSettings"].tap()
        let importButton = app.buttons["importBackup"]
        for _ in 0..<6 where !importButton.isHittable { app.swipeUp() }
        XCTAssertTrue(importButton.isHittable)
        XCTAssertTrue(app.buttons["exportBackup"].isHittable)
        importButton.tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
    }

    @MainActor
    func testAddEditDeleteBirthday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["emptyAddBirthday"].waitForExistence(timeout: 15))
        app.buttons["emptyAddBirthday"].tap()
        let name = app.textFields["birthdayName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chooseBirthdayPhoto"].waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Anna")
        app.buttons["saveBirthday"].tap()
        let row = app.buttons["birthdayRow-Anna"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["birthdayMonth-1"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Birthday list"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        row.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "Anne")
        app.buttons["saveBirthday"].tap()
        let edited = app.buttons["birthdayRow-Anne"]
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
        edited.tap()
        app.buttons["deleteBirthday"].tap()
        app.sheets.buttons["Delete Birthday"].tap()
        XCTAssertTrue(app.buttons["emptyAddBirthday"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testLeapDaySurvivesTypingBirthYear() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-leap-day"]
        app.launch()
        let original = app.buttons["birthdayRow-Leap"]
        XCTAssertTrue(original.waitForExistence(timeout: 15))
        original.tap()
        app.switches["includeBirthYear"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let year = app.textFields["birthYear"]
        XCTAssertTrue(year.waitForExistence(timeout: 5))
        year.tap()
        for digit in ["2", "0", "0", "0"] { year.typeText(digit) }
        XCTAssertTrue(app.buttons["saveBirthday"].isEnabled)
        app.buttons["saveBirthday"].tap()
        let row = app.buttons["birthdayRow-Leap"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["birthdayDay"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["birthdayDay"].label.contains("29"))
    }

    @MainActor
    func testChangeReminderSettings() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["openSettings"].waitForExistence(timeout: 15))
        app.buttons["openSettings"].tap()
        XCTAssertTrue(app.buttons["removeOffset-7"].waitForExistence(timeout: 5))
        let update = app.buttons["Update reminders"]
        for _ in 0..<4 where !update.isHittable { app.swipeUp() }
        XCTAssertTrue(update.isHittable)
        update.tap()
        for _ in 0..<4 where !app.buttons["removeOffset-7"].isHittable { app.swipeDown() }
        app.buttons["removeOffset-7"].tap()
        XCTAssertFalse(app.buttons["removeOffset-7"].exists)
        app.buttons["addReminder"].tap()
        let days = app.textFields["reminderDays"]
        XCTAssertTrue(days.waitForExistence(timeout: 5))
        days.tap()
        days.typeText("3")
        app.buttons["saveReminder"].tap()
        XCTAssertTrue(app.buttons["removeOffset-3"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["openSettings"].tap()
        XCTAssertTrue(app.buttons["removeOffset-3"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["removeOffset-7"].exists)
    }

    @MainActor
    func testCustomBackgroundPickerCanBeCancelled() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["openSettings"].waitForExistence(timeout: 15))
        app.buttons["openSettings"].tap()
        app.buttons["chooseBackground"].tap()
        let choose = app.buttons["chooseCustomBackground"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["background-custom"].exists)
        choose.tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["background-custom"].exists)
        XCTAssertTrue(app.buttons["background-softGlow"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Custom background controls"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testChangeBackground() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["openSettings"].waitForExistence(timeout: 15))
        app.buttons["openSettings"].tap()
        XCTAssertTrue(app.buttons["chooseBackground"].waitForExistence(timeout: 5))
        app.buttons["chooseBackground"].tap()

        let gallery = app.scrollViews["backgroundGallery"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        let handpan = app.buttons["background-handpan"]
        XCTAssertTrue(handpan.waitForExistence(timeout: 5))
        for _ in 0..<6 where !handpan.isHittable { gallery.swipeUp() }
        XCTAssertTrue(handpan.isHittable)
        handpan.tap()

        app.navigationBars["Background"].buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Handpan"].waitForExistence(timeout: 5))

        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["openSettings"].waitForExistence(timeout: 5))
        app.buttons["openSettings"].tap()
        XCTAssertTrue(app.staticTexts["Handpan"].waitForExistence(timeout: 5))
    }
}
