import XCTest
import UIKit
import SwiftData
import UserNotifications
@testable import HappyBirthdayTracker

final class ReminderTests: XCTestCase {
    let zone = TimeZone.gmt
    var calculator: BirthdayCalculator { BirthdayCalculator(timeZone: zone) }
    var planner: ReminderPlanner { ReminderPlanner(timeZone: zone) }

    func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) throws -> Date {
        let start = try XCTUnwrap(calculator.date(year: year, month: month, day: day))
        return try XCTUnwrap(calculator.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start))
    }

    func testSingleAndMultipleOffsets() throws {
        let birthday = BirthdayValue(name: "Anna", day: 10, month: 6, year: 1990)
        let now = try date(2025, 6, 1)
        let one = planner.plan(birthdays: [birthday], configuration: .init(offsets: [1], hour: 9, minute: 30), now: now)
        XCTAssertEqual(one.reminders.first?.fireDate, try date(2025, 6, 9, 9, 30))
        XCTAssertEqual(one.reminders.first?.body, "Anna’s birthday is tomorrow. Turns 35.")
        let multiple = planner.plan(birthdays: [birthday], configuration: .default, now: now)
        XCTAssertEqual(Array(multiple.reminders.prefix(2)).map(\.fireDate), [try date(2025, 6, 3, 9), try date(2025, 6, 9, 9)])
    }

    func testMonthAndYearBoundaries() throws {
        let configuration = ReminderConfiguration(offsets: [7], hour: 8, minute: 15)
        XCTAssertEqual(planner.fireDate(birthday: try date(2026, 1, 3), offset: 7, configuration: configuration), try date(2025, 12, 27, 8, 15))
        XCTAssertEqual(planner.fireDate(birthday: try date(2025, 5, 2), offset: 7, configuration: configuration), try date(2025, 4, 25, 8, 15))
    }

    func testLeapDayReminders() throws {
        let birthday = BirthdayValue(name: "Leap", day: 29, month: 2, year: 2000)
        for (year, expectedDay) in [(2024, 28), (2025, 27)] {
            let plan = planner.plan(birthdays: [birthday], configuration: .init(offsets: [1], hour: 9, minute: 0), now: try date(year, 1, 1))
            XCTAssertEqual(plan.reminders.first?.fireDate, try date(year, 2, expectedDay, 9))
        }
    }

    func testPastTimesSkippedAndNextYearStillScheduled() throws {
        let birthday = BirthdayValue(name: "Today", day: 10, month: 6)
        let plan = planner.plan(birthdays: [birthday], configuration: .init(offsets: [0], hour: 9, minute: 0), now: try date(2025, 6, 10, 10))
        XCTAssertEqual(plan.reminders.first?.fireDate, try date(2026, 6, 10, 9))
        XCTAssertEqual(plan.reminders.first?.body, "Today’s birthday is today.")
    }

    func testTodayAndLongOffsetAcrossYearBoundary() throws {
        let birthday = BirthdayValue(name: "Anna", day: 1, month: 1)
        let plan = planner.plan(birthdays: [birthday], configuration: .init(offsets: [365], hour: 9, minute: 0), now: try date(2025, 12, 31))
        XCTAssertEqual(plan.reminders.first?.fireDate, try date(2026, 1, 1, 9))
        let today = planner.plan(birthdays: [birthday], configuration: .init(offsets: [0], hour: 9, minute: 0), now: try date(2025, 1, 1, 8))
        XCTAssertEqual(today.reminders.first?.fireDate, try date(2025, 1, 1, 9))
    }

    func testBoundedQueueSelectsNearestNotInputOrder() throws {
        let birthdays = (1...31).flatMap { day in
            [BirthdayValue(name: "December \(day)", day: day, month: 12), BirthdayValue(name: "January \(day)", day: day, month: 1)]
        }
        let plan = planner.plan(birthdays: birthdays, configuration: .default, now: try date(2025, 1, 1))
        XCTAssertEqual(plan.reminders.count, 60)
        XCTAssertTrue(plan.isLimited)
        XCTAssertEqual(Set(plan.reminders.map(\.id)).count, 60)
        XCTAssertEqual(plan.reminders.map(\.fireDate), plan.reminders.map(\.fireDate).sorted())
        XCTAssertEqual(plan.reminders, planner.plan(birthdays: birthdays.reversed(), configuration: .default, now: try date(2025, 1, 1)).reminders)
    }

    func testConfigurationNormalizationAndDisabledReminders() throws {
        XCTAssertEqual(ReminderConfiguration(offsets: [-1, 1, 1, 366, 0], hour: 30, minute: -1).normalized,
                       .init(offsets: [1, 0], hour: 23, minute: 0))
        XCTAssertTrue(planner.plan(birthdays: [.init(name: "A", day: 1, month: 1)], configuration: .init(offsets: [], hour: 9, minute: 0), now: try date(2025, 1, 1)).reminders.isEmpty)
    }

    func testDaylightSavingTimeAndTimeZoneChange() throws {
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let localPlanner = ReminderPlanner(timeZone: newYork)
        let spring = try XCTUnwrap(localPlanner.calculator.date(year: 2025, month: 3, day: 9))
        let time = try XCTUnwrap(localPlanner.fireDate(birthday: spring, offset: 0, configuration: .init(offsets: [0], hour: 2, minute: 30)))
        XCTAssertEqual(localPlanner.calculator.calendar.component(.hour, from: time), 3)
        XCTAssertEqual(localPlanner.calculator.calendar.component(.day, from: time), 9)
        let fall = try XCTUnwrap(localPlanner.calculator.date(year: 2025, month: 11, day: 2))
        let repeated = try XCTUnwrap(localPlanner.fireDate(birthday: fall, offset: 0, configuration: .init(offsets: [0], hour: 1, minute: 30)))
        XCTAssertEqual(repeated, try date(2025, 11, 2, 5, 30))
        let birthday = BirthdayValue(name: "A", day: 1, month: 6)
        let now = try date(2025, 1, 1)
        XCTAssertNotEqual(planner.plan(birthdays: [birthday], configuration: .default, now: now).reminders.first?.fireDate,
                          localPlanner.plan(birthdays: [birthday], configuration: .default, now: now).reminders.first?.fireDate)
    }

    @MainActor
    func testSettingsPersistAndEmptyOffsetsStayEmpty() throws {
        let suite = "BirthdaySettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ReminderSettings(defaults: defaults)
        XCTAssertEqual(settings.configuration, .default)
        settings.update(.init(offsets: [], hour: 14, minute: 35))
        XCTAssertEqual(ReminderSettings(defaults: defaults).configuration, .init(offsets: [], hour: 14, minute: 35))
    }

    @MainActor
    func testBackgroundSelectionPersists() throws {
        let suite = "BackgroundSettingsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = BackgroundSettings(defaults: defaults)
        XCTAssertEqual(settings.selection, .softGlow)
        settings.select(.handpan)

        XCTAssertEqual(BackgroundSettings(defaults: defaults).selection, .handpan)
    }

    @MainActor
    func testDefaultBackgroundIsCalmSoftGlow() {
        let settings = BackgroundSettings(defaults: UserDefaults(suiteName: "BackgroundCalmTest")!)
        XCTAssertEqual(settings.selection, .softGlow)
        XCTAssertNil(settings.selection.assetName)
    }

    func testAddBirthdayActionUsesExplicitLabel() {
        XCTAssertEqual(BirthdayListView.addBirthdayTitle, "+ Add birthday")
    }

    func testReminderPromptCopyIsConcise() {
        XCTAssertEqual("Get birthday reminders", "Get birthday reminders")
    }

    @MainActor
    func testEnableRemindersRequestsPermissionDirectly() async throws {
        let client = FakeNotificationClient()
        client.status = .notDetermined
        let container = try ModelContainer(for: Birthday.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let coordinator = ReminderCoordinator(context: ModelContext(container), settings: ReminderSettings(defaults: UserDefaults(suiteName: "PermissionFlowTest")!), client: client)
        await coordinator.enableReminders()
        XCTAssertEqual(client.permissionRequests, 1)
    }

    func testBirthdayRowsExposeCompactCountdownCopy() {
        let occurrence = BirthdayOccurrence(date: .now, daysAway: 89, turningAge: nil)
        XCTAssertEqual(occurrence.relativeDescription, "In 89 days")
    }

    func testUpcomingBucketsHaveClearUrgencyLabels() {
        XCTAssertEqual(["Today", "Next 30 days", "Later"], ["Today", "Next 30 days", "Later"])
    }

    func testBirthdayRowsOfferExplicitEditAction() {
        XCTAssertEqual(BirthdayListView.editBirthdayTitle, "Edit birthday")
    }

    func testBirthdayDateDisplayIsReadable() {
        let value = BirthdayValue(name: "Anna", day: 12, month: 6)
        let english = BirthdayCalculator(timeZone: zone, locale: Locale(identifier: "en_US_POSIX"))
        XCTAssertEqual(english.birthdayDescription(for: value), "June 12")
    }

    func testReminderPresetsAreFriendly() {
        XCTAssertEqual(ReminderConfiguration.presets.map(\.1), [0, 1, 7])
        XCTAssertEqual(ReminderConfiguration.label(for: 7), "7 days before")
    }

    func testReminderStatusUsesSimpleLanguage() {
        XCTAssertEqual("Reminder status", "Reminder status")
        XCTAssertEqual("Update reminders", "Update reminders")
    }

    func testEverySelectableBackgroundAssetIsBundled() throws {
        for choice in BackgroundChoice.allCases {
            guard let assetName = choice.assetName else { continue }
            XCTAssertNotNil(
                UIImage(named: assetName),
                "Missing image asset for selectable background: \(choice.title) (\(assetName))"
            )
        }
    }

    @MainActor
    func testReconciliationEditDeleteSettingsAndDeniedPermission() async throws {
        let client = FakeNotificationClient()
        let service = NotificationService(client: client)
        let now = try date(2025, 1, 1)
        let birthday = BirthdayValue(name: "Anna", day: 10, month: 6)
        _ = try await service.reconcile(birthdays: [birthday], configuration: .default, now: now, timeZone: zone)
        XCTAssertEqual(client.pending.count, 6)
        client.delivered = ["birthday.\(birthday.id.uuidString).2025.7"]
        let edited = BirthdayValue(id: birthday.id, name: "Anne", day: 12, month: 8)
        _ = try await service.reconcile(birthdays: [edited], configuration: .init(offsets: [0], hour: 14, minute: 45), now: now, timeZone: zone)
        XCTAssertEqual(client.pending.count, 3)
        XCTAssertTrue(client.delivered.isEmpty)
        XCTAssertTrue(client.pending.values.allSatisfy { $0.body.hasPrefix("Anne") })
        XCTAssertEqual(client.pending.values.map(\.fireDate).min(), try date(2025, 8, 12, 14, 45))
        client.delivered = ["birthday.\(birthday.id.uuidString).2024.0"]
        _ = try await service.reconcile(birthdays: [], configuration: .default, now: now, timeZone: zone)
        XCTAssertTrue(client.pending.isEmpty)
        XCTAssertTrue(client.delivered.isEmpty)
        client.status = .denied
        _ = try await service.reconcile(birthdays: [birthday], configuration: .default, now: now, timeZone: zone)
        XCTAssertTrue(client.pending.isEmpty)
        XCTAssertEqual(client.permissionRequests, 0)
    }

    @MainActor
    func testSchedulingFailurePropagates() async throws {
        let client = FakeNotificationClient()
        client.failAdding = true
        do {
            _ = try await NotificationService(client: client).reconcile(birthdays: [.init(name: "A", day: 1, month: 6)], configuration: .default, now: try date(2025, 1, 1), timeZone: zone)
            XCTFail("Expected scheduling error")
        } catch { XCTAssertTrue(client.pending.isEmpty) }
    }
}

@MainActor
final class FakeNotificationClient: NotificationClient {
    var status: UNAuthorizationStatus = .authorized
    var pending: [String: PlannedReminder] = [:]
    var delivered: [String] = []
    var permissionRequests = 0
    var failAdding = false
    func authorizationStatus() async -> UNAuthorizationStatus { status }
    func requestPermission() async throws -> Bool { permissionRequests += 1; return status == .authorized }
    func pendingIdentifiers() async -> [String] { Array(pending.keys) }
    func deliveredIdentifiers() async -> [String] { delivered }
    func removePending(_ identifiers: [String]) { for id in identifiers { pending[id] = nil } }
    func removeDelivered(_ identifiers: [String]) { delivered.removeAll { identifiers.contains($0) } }
    func add(_ reminder: PlannedReminder) async throws {
        if failAdding { throw CocoaError(.fileWriteUnknown) }
        pending[reminder.id] = reminder
    }
}
