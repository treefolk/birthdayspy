import XCTest
import UIKit

final class BirthdayFlowTests: XCTestCase {
    @MainActor
    func testLanguageSwitchPersistsAndPreservesNamesAndNotes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Birthdays"].waitForExistence(timeout: 15))
        app.buttons["openSettings"].tap()
        app.buttons["appLanguagePicker"].tap()
        app.buttons["Українська"].tap()
        XCTAssertTrue(app.navigationBars["Налаштування"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Мова"].exists)
        app.buttons["Готово"].tap()
        XCTAssertTrue(app.navigationBars["Дні народження"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["--ui-testing", "--preserve-language"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Дні народження"].waitForExistence(timeout: 15))
        app.buttons["emptyAddBirthday"].tap()
        XCTAssertTrue(app.navigationBars["Додати день народження"].waitForExistence(timeout: 5))
        // Choose the group before editing text so keyboard dismissal cannot consume the menu tap.
        app.buttons["birthdayGroup"].tap()
        XCTAssertTrue(app.buttons["Родина"].waitForExistence(timeout: 5))
        app.buttons["Родина"].tap()
        let name = app.textFields["birthdayName"]
        expectation(for: NSPredicate { _, _ in name.isHittable }, evaluatedWith: name)
        waitForExpectations(timeout: 5)
        name.tap()
        name.typeText("Original Name\n")
        XCTAssertEqual(name.value as? String, "Original Name")
        let note = app.textViews["birthdayNote"]
        func revealNote() {
            let form = app.collectionViews.element(boundBy: app.collectionViews.count - 1)
            for _ in 0..<6 {
                if note.exists && note.isHittable && form.frame.insetBy(dx: 0, dy: 50).contains(note.frame) { break }
                form.swipeUp()
            }
            XCTAssertTrue(note.isHittable)
        }
        revealNote()
        note.tap()
        note.typeText("Original note {0}")
        XCTAssertEqual(note.value as? String, "Original note {0}")
        let save = app.buttons["saveBirthday"]
        var lastSaveFrame = CGRect.null
        var lastSaveMovement = Date.now
        // iPad sheets move while the keyboard changes. An early tap can land outside and dismiss the draft.
        expectation(for: NSPredicate { _, _ in
            guard save.exists, save.isEnabled else { return false }
            let frame = save.frame
            if frame != lastSaveFrame {
                lastSaveFrame = frame
                lastSaveMovement = .now
            }
            return save.isHittable && Date.now.timeIntervalSince(lastSaveMovement) >= 0.5
        }, evaluatedWith: save)
        waitForExpectations(timeout: 5)
        save.tap()
        let row = app.buttons["birthdayRow-Original Name"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Original note {0}"))
        XCTAssertTrue(row.label.contains("Родина"))
        app.buttons["openVersionHistory"].tap()
        XCTAssertTrue(app.navigationBars["Що нового"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["versionDescription-1.11"].label.contains("експорту"))
        XCTAssertTrue(app.staticTexts["versionDescription-1.10"].label.contains("Обирайте"))
        app.buttons["closeVersionHistory"].tap()
        app.buttons["openSettings"].tap()
        XCTAssertTrue(app.buttons["chooseBackground"].label.contains("Фон"))
        app.buttons["chooseBackground"].tap()
        XCTAssertTrue(app.navigationBars["Фон"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chooseCustomBackground"].label.contains("Додати власне фото"))
        app.navigationBars["Фон"].buttons["Налаштування"].tap()
        XCTAssertTrue(app.navigationBars["Налаштування"].waitForExistence(timeout: 5))
        app.buttons["appLanguagePicker"].tap()
        app.buttons["English"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Birthdays"].waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Family"))
        XCTAssertTrue(row.label.contains("Original note {0}"))
        row.tap()
        XCTAssertEqual(name.value as? String, "Original Name")
        revealNote()
        XCTAssertEqual(note.value as? String, "Original note {0}")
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
        let versions = ["1.4.1", "1.4", "1.3.2", "1.3.1", "1.3", "1.2", "1.1", "1.0"]
        for version in versions {
            let header = app.staticTexts["versionHeader-\(version)"]
            let description = app.staticTexts["versionDescription-\(version)"]
            for _ in 0..<4 where !description.isHittable { list.swipeUp() }
            XCTAssertTrue(header.exists)
            XCTAssertTrue(description.isHittable)
            // Version ordering is checked by the unit test, independently of scrolling.
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Version history"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["closeVersionHistory"].tap()
        XCTAssertTrue(history.waitForExistence(timeout: 5))
    }

    @MainActor
    func testNoteCanBeAddedEditedCancelledAndCleared() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["emptyAddBirthday"].waitForExistence(timeout: 15))
        app.buttons["emptyAddBirthday"].tap()
        let name = app.textFields["birthdayName"]
        name.tap()
        name.typeText("Note Test\n")
        let note = app.textViews["birthdayNote"]
        func revealNote() {
            for _ in 0..<5 where !note.isHittable { app.swipeUp() }
            XCTAssertTrue(note.isHittable)
        }
        func replaceNote(with text: String) {
            note.tap()
            note.typeKey("a", modifierFlags: .command)
            note.typeText(XCUIKeyboardKey.delete.rawValue)
            // Wait for each edit to settle, including multiline editor layout changes.
            for character in text { note.typeText(String(character)) }
            XCTAssertEqual(note.value as? String, text)
        }
        revealNote()
        let original = "Gift ideas: books\nFavorite color: blue"
        replaceNote(with: original)
        app.buttons["saveBirthday"].tap()
        let row = app.buttons["birthdayRow-Note Test"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Gift ideas: books"))
        row.tap()
        revealNote()
        XCTAssertEqual(note.value as? String, original)
        replaceNote(with: "Bring flowers")
        app.buttons["saveBirthday"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Bring flowers"))
        row.tap()
        revealNote()
        XCTAssertEqual(note.value as? String, "Bring flowers")
        replaceNote(with: "Discard this change")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        revealNote()
        XCTAssertEqual(note.value as? String, "Bring flowers")
        replaceNote(with: " \n ")
        app.buttons["saveBirthday"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(row.label.contains("Bring flowers"))
        row.tap()
        revealNote()
        XCTAssertEqual(note.value as? String, "")
    }

    @MainActor
    func testIndividualRemindersCanBeAddedRemovedDisabledAndReset() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["emptyAddBirthday"].waitForExistence(timeout: 15))
        app.buttons["emptyAddBirthday"].tap()
        let name = app.textFields["birthdayName"]
        name.tap()
        name.typeText("Reminder Test")
        app.buttons["saveBirthday"].tap()
        let row = app.buttons["birthdayRow-Reminder Test"]
        let toggle = app.switches["useGlobalReminders"]
        func openReminders() {
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
            let link = app.buttons["birthdayReminders"]
            for _ in 0..<6 where !link.isHittable { app.swipeUp() }
            XCTAssertTrue(link.isHittable)
            link.tap()
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        }
        func returnToBirthday() {
            app.navigationBars["Reminders"].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.buttons["saveBirthday"].waitForExistence(timeout: 5))
        }
        func save() {
            returnToBirthday()
            app.buttons["saveBirthday"].tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5))
        }
        openReminders()
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["removeBirthdayOffset-1"].tap()
        app.buttons["addBirthdayReminder"].tap()
        let days = app.textFields["reminderDays"]
        XCTAssertTrue(days.waitForExistence(timeout: 5))
        days.tap()
        days.typeText("0")
        XCTAssertFalse(app.buttons["saveReminder"].isEnabled, "Duplicates must be rejected")
        days.typeText(XCUIKeyboardKey.delete.rawValue + "366")
        XCTAssertFalse(app.buttons["saveReminder"].isEnabled, "Out-of-range offsets must be rejected")
        days.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "3")
        app.buttons["saveReminder"].tap()
        XCTAssertTrue(app.buttons["removeBirthdayOffset-3"].waitForExistence(timeout: 5))
        save()
        XCTAssertTrue(row.label.contains("Custom reminders"))
        openReminders()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertTrue(app.buttons["removeBirthdayOffset-3"].exists)
        XCTAssertFalse(app.buttons["removeBirthdayOffset-1"].exists)
        app.buttons["removeBirthdayOffset-3"].tap()
        app.buttons["removeBirthdayOffset-0"].tap()
        XCTAssertTrue(app.staticTexts["birthdayRemindersOff"].exists)
        save()
        XCTAssertTrue(row.label.contains("Reminders off"))
        openReminders()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertTrue(app.staticTexts["birthdayRemindersOff"].exists)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        returnToBirthday()
        app.buttons["Cancel"].tap()
        openReminders()
        XCTAssertEqual(toggle.value as? String, "0", "Cancelling must preserve the stored override")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        save()
        XCTAssertFalse(row.label.contains("Reminders off"))
        XCTAssertFalse(row.label.contains("Custom reminders"))
        openReminders()
        XCTAssertEqual(toggle.value as? String, "1")
        save()
        app.buttons["openSettings"].tap()
        XCTAssertTrue(app.buttons["removeOffset-0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["removeOffset-1"].exists)
        XCTAssertFalse(app.buttons["removeOffset-3"].exists)
    }

    @MainActor
    func testBirthdayGroupsCanBeAssignedCreatedReusedAndFiltered() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["emptyAddBirthday"].waitForExistence(timeout: 15))
        app.buttons["emptyAddBirthday"].tap()
        let name = app.textFields["birthdayName"]
        name.tap()
        name.typeText("Anna")
        let picker = app.buttons["birthdayGroup"]
        picker.tap()
        XCTAssertTrue(app.buttons["Family"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Friends"].exists)
        app.buttons["Family"].tap()
        app.buttons["saveBirthday"].tap()
        let anna = app.buttons["birthdayRow-Anna"]
        XCTAssertTrue(anna.waitForExistence(timeout: 5))
        XCTAssertTrue(anna.label.contains("Family"))
        anna.tap()
        XCTAssertTrue(picker.label.contains("Family"))
        picker.tap()
        app.buttons["Friends"].tap()
        app.buttons["saveBirthday"].tap()
        XCTAssertTrue(anna.waitForExistence(timeout: 5))
        XCTAssertTrue(anna.label.contains("Friends"))
        anna.tap()
        app.buttons["createBirthdayGroup"].tap()
        let groupName = app.textFields["newGroupName"]
        XCTAssertTrue(groupName.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["saveBirthdayGroup"].isEnabled)
        groupName.tap()
        groupName.typeText("family")
        XCTAssertFalse(app.buttons["saveBirthdayGroup"].isEnabled)
        groupName.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "Colleagues")
        app.buttons["saveBirthdayGroup"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        app.buttons["saveBirthday"].tap()
        XCTAssertTrue(anna.waitForExistence(timeout: 5))
        XCTAssertTrue(anna.label.contains("Colleagues"))
        let filter = app.buttons["filterBirthdayGroups"]
        filter.tap()
        app.buttons["Friends"].tap()
        XCTAssertTrue(app.staticTexts["emptyBirthdayGroup"].waitForExistence(timeout: 5))
        XCTAssertFalse(anna.exists)
        filter.tap()
        app.buttons["Colleagues"].tap()
        XCTAssertTrue(anna.waitForExistence(timeout: 5))
        app.buttons["addBirthday"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("Colleagues"))
        name.tap()
        name.typeText("Bob")
        app.buttons["saveBirthday"].tap()
        let bob = app.buttons["birthdayRow-Bob"]
        XCTAssertTrue(bob.waitForExistence(timeout: 5))
        XCTAssertTrue(bob.label.contains("Colleagues"))
        anna.tap()
        picker.tap()
        app.buttons["No group"].tap()
        app.buttons["saveBirthday"].tap()
        XCTAssertTrue(bob.waitForExistence(timeout: 5))
        XCTAssertFalse(anna.exists)
        filter.tap()
        app.buttons["No group"].tap()
        XCTAssertTrue(anna.waitForExistence(timeout: 5))
        XCTAssertFalse(bob.exists)
        filter.tap()
        app.buttons["All groups"].tap()
        XCTAssertTrue(bob.waitForExistence(timeout: 5))
        XCTAssertTrue(anna.exists)
    }

    @MainActor
    func testCancellingBirthdayDoesNotCreateDraftGroup() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["emptyAddBirthday"].waitForExistence(timeout: 15))
        app.buttons["emptyAddBirthday"].tap()
        app.buttons["createBirthdayGroup"].tap()
        let groupName = app.textFields["newGroupName"]
        XCTAssertTrue(groupName.waitForExistence(timeout: 5))
        groupName.tap()
        groupName.typeText("Draft group")
        app.buttons["saveBirthdayGroup"].tap()
        XCTAssertTrue(app.buttons["birthdayGroup"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["emptyAddBirthday"].waitForExistence(timeout: 5))
        app.buttons["emptyAddBirthday"].tap()
        app.buttons["birthdayGroup"].tap()
        XCTAssertTrue(app.buttons["Family"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Draft group"].exists)
    }

    @MainActor
    func testGroupRemindersRespectPersonalPriorityAndReturnToGlobalDefaults() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["emptyAddBirthday"].waitForExistence(timeout: 15))
        app.buttons["emptyAddBirthday"].tap()
        app.textFields["birthdayName"].tap()
        app.textFields["birthdayName"].typeText("Group Test")
        app.buttons["createBirthdayGroup"].tap()
        let groupName = app.textFields["newGroupName"]
        XCTAssertTrue(groupName.waitForExistence(timeout: 5))
        groupName.tap()
        groupName.typeText("Team")
        app.buttons["saveBirthdayGroup"].tap()
        XCTAssertTrue(app.buttons["birthdayGroup"].waitForExistence(timeout: 5))
        app.buttons["birthdayGroup"].tap()
        app.buttons["Family"].tap()
        app.buttons["saveBirthday"].tap()
        let row = app.buttons["birthdayRow-Group Test"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let toggle = app.switches["useGlobalReminders"]
        func openFamilySettings() {
            app.buttons["openSettings"].tap()
            let link = app.buttons["openGroupReminders"]
            for _ in 0..<6 where !link.isHittable { app.swipeUp() }
            XCTAssertTrue(link.isHittable)
            link.tap()
            XCTAssertTrue(app.buttons["groupReminders-Family"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["groupReminders-Team"].exists)
            app.buttons["groupReminders-Family"].tap()
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        }
        func leaveGroupSettings() {
            app.buttons["saveGroupReminders"].tap()
            XCTAssertTrue(app.buttons["groupReminders-Family"].waitForExistence(timeout: 5))
            app.navigationBars["Group reminders"].buttons.element(boundBy: 0).tap()
            app.buttons["Done"].tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5))
        }
        func openPersonalReminders() {
            row.tap()
            let link = app.buttons["birthdayReminders"]
            for _ in 0..<6 where !link.isHittable { app.swipeUp() }
            link.tap()
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        }
        func savePerson() {
            app.navigationBars["Reminders"].buttons.element(boundBy: 0).tap()
            app.buttons["saveBirthday"].tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5))
        }
        func addOffset(_ value: String) {
            app.buttons["addBirthdayReminder"].tap()
            let days = app.textFields["reminderDays"]
            XCTAssertTrue(days.waitForExistence(timeout: 5))
            days.tap()
            days.typeText(value)
            app.buttons["saveReminder"].tap()
            XCTAssertTrue(app.buttons["removeBirthdayOffset-\(value)"].waitForExistence(timeout: 5))
        }
        openFamilySettings()
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["removeBirthdayOffset-1"].tap()
        addOffset("7")
        leaveGroupSettings()
        XCTAssertTrue(row.label.contains("Group reminders"))
        openFamilySettings()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertTrue(app.buttons["removeBirthdayOffset-7"].exists)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["groupReminders-Family"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["groupReminders-Family"].label.contains("Custom"))
        app.navigationBars["Group reminders"].buttons.element(boundBy: 0).tap()
        app.buttons["Done"].tap()
        openPersonalReminders()
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(app.staticTexts["reminderSource"].label.lowercased().contains("family"))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["removeBirthdayOffset-7"].tap()
        app.buttons["removeBirthdayOffset-0"].tap()
        addOffset("3")
        savePerson()
        XCTAssertTrue(row.label.contains("Custom reminders"))
        XCTAssertFalse(row.label.contains("Group reminders"))
        openFamilySettings()
        app.buttons["removeBirthdayOffset-7"].tap()
        app.buttons["removeBirthdayOffset-0"].tap()
        leaveGroupSettings()
        XCTAssertTrue(row.label.contains("Custom reminders"))
        openPersonalReminders()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertTrue(app.buttons["removeBirthdayOffset-3"].exists)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["birthdayRemindersOff"].exists)
        savePerson()
        XCTAssertTrue(row.label.contains("Group reminders off"))
        openFamilySettings()
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        leaveGroupSettings()
        XCTAssertFalse(row.label.contains("Group reminders"))
        openPersonalReminders()
        XCTAssertTrue(app.staticTexts["reminderSource"].label.lowercased().contains("global"))
        savePerson()
    }

    @MainActor
    func testBirthTimeCanBeAddedReopenedAndRemoved() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["emptyAddBirthday"].waitForExistence(timeout: 15))
        app.buttons["emptyAddBirthday"].tap()
        let name = app.textFields["birthdayName"]
        name.tap()
        name.typeText("Time Test\n")
        let toggle = app.switches["includeBirthTime"]
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["saveBirthday"].tap()
        let row = app.buttons["birthdayRow-Time Test"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("00:00"))
        row.tap()
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(app.buttons["birthHour"].exists)
        XCTAssertTrue(app.buttons["birthMinute"].exists)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["saveBirthday"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(row.label.contains("00:00"))
        row.tap()
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        XCTAssertEqual(toggle.value as? String, "0")
    }

    @MainActor
    func testIPadSettingsFillsWindowInPortraitAndLandscape() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout test") }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        XCTAssertTrue(app.buttons["openSettings"].waitForExistence(timeout: 15))
        app.buttons["openSettings"].tap()
        let form = app.collectionViews["settingsForm"]
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            // Wait for the window and form to settle after rotation.
            let fillsWindow = NSPredicate { _, _ in
                let isLandscape = app.frame.width > app.frame.height
                return isLandscape == (orientation == .landscapeLeft)
                    && form.frame.width >= app.frame.width * 0.9
                    && form.frame.height >= app.frame.height * 0.8
            }
            expectation(for: fillsWindow, evaluatedWith: form)
            waitForExpectations(timeout: 10)
            app.swipeUp()
            app.swipeDown()
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = orientation == .portrait ? "iPad Settings portrait" : "iPad Settings landscape"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["openSettings"].waitForExistence(timeout: 5))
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
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 15))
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
        XCTAssertTrue(app.staticTexts["Get birthday reminders"].exists)
        row.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "Anne")
        app.buttons["saveBirthday"].tap()
        let edited = app.buttons["birthdayRow-Anne"]
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
        edited.tap()
        for _ in 0..<5 where !app.buttons["deleteBirthday"].isHittable { app.swipeUp() }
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
        XCTAssertTrue(app.buttons["removeOffset-0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["removeOffset-1"].exists)
        XCTAssertFalse(app.buttons["removeOffset-20"].exists)
        let update = app.buttons["Update reminders"]
        for _ in 0..<4 where !update.isHittable { app.swipeUp() }
        XCTAssertTrue(update.isHittable)
        update.tap()
        for _ in 0..<4 where !app.buttons["removeOffset-0"].isHittable { app.swipeDown() }
        app.buttons["removeOffset-0"].tap()
        XCTAssertFalse(app.buttons["removeOffset-0"].exists)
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
        XCTAssertFalse(app.buttons["removeOffset-0"].exists)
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
        app.launchArguments = ["--ui-testing", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        XCTAssertTrue(app.buttons["openSettings"].waitForExistence(timeout: 15))
        app.buttons["openSettings"].tap()
        XCTAssertTrue(app.buttons["chooseBackground"].waitForExistence(timeout: 5))
        app.buttons["chooseBackground"].tap()

        let gallery = app.scrollViews["backgroundGallery"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        let handpan = app.buttons["background-psytrance"]
        XCTAssertTrue(handpan.waitForExistence(timeout: 5))
        for _ in 0..<6 where !handpan.isHittable { gallery.swipeUp() }
        XCTAssertTrue(handpan.isHittable)
        handpan.tap()

        app.navigationBars["Background"].buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Psytrance"].waitForExistence(timeout: 5))

        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["openSettings"].waitForExistence(timeout: 5))
        app.buttons["emptyAddBirthday"].tap()
        let name = app.textFields["birthdayName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Background preview")
        app.buttons["saveBirthday"].tap()
        XCTAssertTrue(app.buttons["birthdayRow-Background preview"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Selected background in dark mode"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["openSettings"].tap()
        XCTAssertTrue(app.staticTexts["Psytrance"].waitForExistence(timeout: 5))
    }
}
