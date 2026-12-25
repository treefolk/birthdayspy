import XCTest
@testable import HappyBirthdayTracker

final class LocalizationTests: XCTestCase {
    func testPrivacyAndSupportDestinations() {
        XCTAssertEqual(BirthdaySpyLinks.email.absoluteString, "mailto:birthdayspy.support@gmail.com")
        for language in AppLanguage.allCases {
            let suffix = language == .ukrainian ? "uk/" : ""
            XCTAssertEqual(BirthdaySpyLinks.privacy(language).absoluteString, "https://treefolk.github.io/birthdayspy/privacy/" + suffix)
            XCTAssertEqual(BirthdaySpyLinks.support(language).absoluteString, "https://treefolk.github.io/birthdayspy/support/" + suffix)
        }
        for key in ["Privacy & Support", "Privacy Policy", "Help & FAQ", "Contact Support"] {
            XCTAssertNotEqual(AppLocalization.string(key, language: .ukrainian), key)
        }
    }

    func testEnglishDefaultAndPersistedLanguage() throws {
        let suite = "LanguageTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(AppLanguage.saved(in: defaults), .english)
        defaults.set("uk", forKey: AppLanguage.storageKey)
        XCTAssertEqual(AppLanguage.saved(in: try XCTUnwrap(UserDefaults(suiteName: suite))), .ukrainian)
        defaults.set("unsupported", forKey: AppLanguage.storageKey)
        XCTAssertEqual(AppLanguage.saved(in: defaults), .english)
        defaults.set("en", forKey: AppLanguage.storageKey)
        XCTAssertEqual(AppLanguage.saved(in: defaults), .english)
    }

    func testAllTranslationsAreNonemptyAndPreservePlaceholders() throws {
        let regex = try NSRegularExpression(pattern: #"\{[0-9]+\}"#)
        func placeholders(_ text: String) -> [String] {
            regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map {
                String(text[Range($0.range, in: text)!])
            }.sorted()
        }
        XCTAssertGreaterThan(AppLocalization.ukrainian.count, 210)
        for (english, ukrainian) in AppLocalization.ukrainian {
            XCTAssertFalse(ukrainian.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, english)
            XCTAssertEqual(placeholders(english), placeholders(ukrainian), english)
            XCTAssertEqual(AppLocalization.string(english, language: .english), english)
            XCTAssertEqual(AppLocalization.string(english, language: .ukrainian), ukrainian)
        }
        for (key, forms) in AppLocalization.ukrainianDayForms {
            XCTAssertNotNil(AppLocalization.ukrainian[key], key)
            for form in [forms.one, forms.few, forms.many] {
                XCTAssertEqual(placeholders(key), placeholders(form), key)
            }
        }
    }

    func testUkrainianDayCountsUseCorrectFormsAtPluralBoundaries() {
        let examples: [(Int, String)] = [
            (0, "днів"), (1, "день"), (2, "дні"), (3, "дні"), (4, "дні"), (5, "днів"),
            (10, "днів"), (11, "днів"), (12, "днів"), (13, "днів"), (14, "днів"),
            (20, "днів"), (21, "день"), (22, "дні"), (24, "дні"), (25, "днів"),
            (31, "день"), (34, "дні"), (100, "днів"), (101, "день"), (102, "дні"),
            (111, "днів"), (112, "днів"), (114, "днів"), (121, "день"), (124, "дні"),
            (200, "днів"), (221, "день"), (222, "дні"), (311, "днів"), (365, "днів")
        ]
        for (count, noun) in examples {
            for (key, prefix) in [("In {0} days", "Через"), ("in {0} days", "через"), ("{0} days before", "За")] {
                XCTAssertEqual(AppLocalization.string(key, arguments: [String(count)], language: .ukrainian),
                               "\(prefix) \(count) \(noun)", "\(key): \(count)")
                XCTAssertEqual(AppLocalization.string(key, arguments: [String(count)], language: .english),
                               key.replacingOccurrences(of: "{0}", with: String(count)))
            }
        }
    }

    func testCountdownsAndNotificationsUseTheSameUkrainianDayForms() throws {
        let previous = UserDefaults.standard.object(forKey: AppLanguage.storageKey)
        defer { UserDefaults.standard.set(previous, forKey: AppLanguage.storageKey) }
        UserDefaults.standard.set("uk", forKey: AppLanguage.storageKey)
        XCTAssertEqual(BirthdayOccurrence(date: .now, daysAway: 21, turningAge: nil).relativeDescription, "Через 21 день")
        XCTAssertEqual(ReminderConfiguration.label(for: 22), "За 22 дні")
        let calculator = BirthdayCalculator(timeZone: .gmt)
        let now = try XCTUnwrap(calculator.date(year: 2026, month: 1, day: 1))
        let birthday = BirthdayValue(name: "Name {0}", day: 30, month: 6)
        let plan = ReminderPlanner(timeZone: .gmt).plan(birthdays: [birthday],
            configuration: .init(offsets: [21, 22, 25], hour: 9, minute: 0), now: now)
        XCTAssertEqual(Set(plan.reminders.map(\.body)), [
            "День народження Name {0} — через 21 день.",
            "День народження Name {0} — через 22 дні.",
            "День народження Name {0} — через 25 днів."
        ])
    }

    func testSubstitutionPreservesUserInputIncludingPlaceholderText() {
        let name = "Anna {1} 🥳"
        XCTAssertEqual(AppLocalization.string("{0}’s birthday is {1}.", arguments: [name, "завтра"], language: .ukrainian),
                       "День народження Anna {1} 🥳 — завтра.")
        XCTAssertEqual(AppLocalization.string("unknown", language: .ukrainian), "unknown")
    }

    @MainActor
    func testDatesValidationGroupsAndHistoryFollowChosenLanguage() throws {
        let previous = UserDefaults.standard.object(forKey: AppLanguage.storageKey)
        defer { UserDefaults.standard.set(previous, forKey: AppLanguage.storageKey) }
        UserDefaults.standard.set("uk", forKey: AppLanguage.storageKey)
        XCTAssertEqual(L("Background"), "Фон")
        XCTAssertEqual(L("Couldn’t update background"), "Не вдалося оновити фон")
        let calculator = BirthdayCalculator(timeZone: .gmt)
        let birthday = BirthdayValue(name: "English name", day: 10, month: 6, note: "Original note", groupName: "My group")
        XCTAssertTrue(calculator.birthdayDescription(for: birthday).contains("черв"))
        XCTAssertEqual(calculator.validationMessage(for: .init(name: "", day: 1, month: 1), now: .now), "Уведіть ім’я.")
        XCTAssertEqual(BirthdayOccurrence(date: .now, daysAway: 0, turningAge: nil).relativeDescription, "Сьогодні")
        XCTAssertEqual(ReminderConfiguration.label(for: 1), "За 1 день")
        XCTAssertEqual(ReminderConfiguration.presets.first?.0, "У день події")
        XCTAssertEqual(BirthdayGroups.displayName("Family"), "Родина")
        XCTAssertEqual(BirthdayGroups.displayName("My group"), "My group")
        XCTAssertEqual(BirthdayGroups.defaults, ["Family", "Friends"])
        XCTAssertEqual(birthday.name, "English name")
        XCTAssertEqual(birthday.note, "Original note")
        XCTAssertTrue(VersionHistory.entries.allSatisfy { $0.description.contains(where: { "аеиіоуя".contains($0) }) })
        UserDefaults.standard.set("en", forKey: AppLanguage.storageKey)
        XCTAssertEqual(ReminderConfiguration.presets.first?.0, "On the day")
        XCTAssertEqual(BirthdayListView.addBirthdayTitle, "+ Add birthday")
        let entries = VersionHistory.entries
        XCTAssertTrue(entries.first { $0.version == "1.11" }?.description.contains("last successful export") == true)
        XCTAssertTrue(entries.first { $0.version == "1.10" }?.description.hasPrefix("Choose English") == true)
    }

    func testLanguageDoesNotTranslateBackupPayloads() throws {
        let previous = UserDefaults.standard.object(forKey: AppLanguage.storageKey)
        defer { UserDefaults.standard.set(previous, forKey: AppLanguage.storageKey) }
        let value = BirthdayValue(name: "Settings", day: 10, month: 6, note: "Today {0}", groupName: "Friends")
        let backup = BirthdayBackup(birthdays: [.init(value: value)])
        UserDefaults.standard.set("en", forKey: AppLanguage.storageKey)
        let english = try backup.encoded()
        UserDefaults.standard.set("uk", forKey: AppLanguage.storageKey)
        let ukrainian = try backup.encoded()
        XCTAssertEqual(english, ukrainian)
        let restored = try BirthdayBackup.decode(ukrainian)
        XCTAssertEqual(restored.birthdays.first?.name, "Settings")
        XCTAssertEqual(restored.birthdays.first?.note, "Today {0}")
        XCTAssertEqual(restored.birthdays.first?.groupName, "Friends")
    }

    @MainActor
    func testLanguageSwitchReplacesPendingNotificationsWithoutChangingSchedule() async throws {
        let previous = UserDefaults.standard.object(forKey: AppLanguage.storageKey)
        defer { UserDefaults.standard.set(previous, forKey: AppLanguage.storageKey) }
        let client = FakeNotificationClient()
        let calculator = BirthdayCalculator(timeZone: .gmt)
        let now = try XCTUnwrap(calculator.date(year: 2026, month: 6, day: 1))
        let birthday = BirthdayValue(name: "My Name", day: 10, month: 6, year: 1990)
        UserDefaults.standard.set("en", forKey: AppLanguage.storageKey)
        let english = try await NotificationService(client: client).reconcile(birthdays: [birthday], configuration: .default, now: now, timeZone: .gmt)
        UserDefaults.standard.set("uk", forKey: AppLanguage.storageKey)
        let ukrainian = try await NotificationService(client: client).reconcile(birthdays: [birthday], configuration: .default, now: now, timeZone: .gmt)
        XCTAssertEqual(english.reminders.map(\.id), ukrainian.reminders.map(\.id))
        XCTAssertEqual(english.reminders.map(\.fireDate), ukrainian.reminders.map(\.fireDate))
        XCTAssertFalse(ukrainian.reminders.isEmpty)
        XCTAssertTrue(ukrainian.reminders.allSatisfy { $0.title == "Нагадування про день народження" && $0.body.contains("My Name") })
        let pending = await client.pendingReminders()
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: pending.map { ($0.id, $0) }), Dictionary(uniqueKeysWithValues: ukrainian.reminders.map { ($0.id, $0) }))
    }
}
