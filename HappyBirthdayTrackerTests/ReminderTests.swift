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

    @MainActor
    func testAddBirthdayActionUsesExplicitLabel() {
        XCTAssertEqual(BirthdayListView.addBirthdayTitle, "+ Add birthday")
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



    @MainActor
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



    @MainActor
    func testCoordinatorReportsNearestReminderAndCapacity() async throws {
        let suite = "ReminderStatus.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = try ModelContainer(for: Birthday.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        for index in 0..<40 { context.insert(Birthday(value: .init(name: "Person \(index)", day: 20, month: 10))) }
        try context.save()
        let client = FakeNotificationClient()
        let coordinator = ReminderCoordinator(context: context, settings: ReminderSettings(defaults: defaults), client: client)
        await coordinator.reconcile()
        XCTAssertEqual(coordinator.scheduledCount, 60)
        XCTAssertTrue(coordinator.isLimited)
        XCTAssertEqual(coordinator.nextReminder, client.pending.values.map(\.fireDate).min())
        XCTAssertEqual(coordinator.scheduledThrough, client.pending.values.map(\.fireDate).max())
        XCTAssertNotEqual(coordinator.nextReminder, coordinator.scheduledThrough)
        client.status = .denied
        await coordinator.reconcile()
        XCTAssertNil(coordinator.nextReminder)
        XCTAssertNil(coordinator.scheduledThrough)
        XCTAssertFalse(coordinator.isLimited)
    }

    @MainActor
    func testPhotoReplacementIgnoresLateTransfer() async {
        let photo = BirthdayPhotoState(data: Data([0]))
        var first: CheckedContinuation<Data, Error>?
        var second: CheckedContinuation<Data, Error>?
        photo.load { try await withCheckedThrowingContinuation { first = $0 } }
        for _ in 0..<1000 where first == nil { await Task.yield() }
        XCTAssertNotNil(first)
        XCTAssertTrue(photo.isLoading)
        photo.load { try await withCheckedThrowingContinuation { second = $0 } }
        for _ in 0..<1000 where second == nil { await Task.yield() }
        XCTAssertNotNil(second)
        second?.resume(returning: Data([2]))
        for _ in 0..<1000 where photo.isLoading { await Task.yield() }
        XCTAssertEqual(photo.data, Data([2]))
        first?.resume(returning: Data([1]))
        for _ in 0..<100 { await Task.yield() }
        XCTAssertEqual(photo.data, Data([2]))
        XCTAssertFalse(photo.isLoading)
    }

    @MainActor
    func testPhotoRemovalInvalidatesPendingTransfer() async {
        let photo = BirthdayPhotoState(data: Data([0]))
        var transfer: CheckedContinuation<Data, Error>?
        photo.load { try await withCheckedThrowingContinuation { transfer = $0 } }
        for _ in 0..<1000 where transfer == nil { await Task.yield() }
        XCTAssertNotNil(transfer)
        photo.remove()
        transfer?.resume(returning: Data([1]))
        for _ in 0..<100 { await Task.yield() }
        XCTAssertNil(photo.data)
        XCTAssertFalse(photo.isLoading)
        XCTAssertNil(photo.errorMessage)
    }

    @MainActor
    func testRemovedBackgroundSelectionsFallBackToSoftGlow() throws {
        let suite = "RemovedBackgroundTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for removed in ["softPaper", "pastelWatercolor"] {
            defaults.set(removed, forKey: BackgroundChoice.storageKey)
            XCTAssertEqual(BackgroundSettings(defaults: defaults).selection, .softGlow)
        }
    }

    @MainActor
    func testCustomBackgroundPersistsCanBeReplacedAndRemoved() throws {
        let suite = "CustomBackgroundTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = directory.appendingPathComponent("custom.jpg")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let settings = BackgroundSettings(defaults: defaults, customImageURL: url)
        settings.select(.custom)
        XCTAssertEqual(settings.selection, .softGlow)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 1500))
        }
        try settings.saveCustomBackground(try XCTUnwrap(image.pngData()))
        XCTAssertEqual(settings.selection, .custom)
        let saved = try XCTUnwrap(settings.customImageData)
        let resized = try XCTUnwrap(UIImage(data: saved))
        XCTAssertLessThanOrEqual(max(resized.size.width, resized.size.height), 2048)
        XCTAssertEqual(resized.size.width / resized.size.height, 2, accuracy: 0.01)
        XCTAssertEqual(try Data(contentsOf: url), saved)
        let reopened = BackgroundSettings(defaults: defaults, customImageURL: url)
        XCTAssertEqual(reopened.selection, .custom)
        XCTAssertEqual(reopened.customImageData, saved)
        reopened.select(.handpan)
        XCTAssertEqual(reopened.customImageData, saved)
        let replacement = UIGraphicsImageRenderer(size: CGSize(width: 50, height: 100)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 50, height: 100))
        }
        try reopened.saveCustomBackground(try XCTUnwrap(replacement.pngData()))
        XCTAssertEqual(reopened.selection, .custom)
        XCTAssertNotEqual(reopened.customImageData, saved)
        XCTAssertThrowsError(try reopened.saveCustomBackground(Data([1, 2, 3])))
        XCTAssertEqual(reopened.selection, .custom)
        XCTAssertEqual(try Data(contentsOf: url), reopened.customImageData)
        try reopened.removeCustomBackground()
        XCTAssertNil(reopened.customImageData)
        XCTAssertEqual(reopened.selection, .softGlow)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertNil(BackgroundSettings(defaults: defaults, customImageURL: url).customImageData)
        try reopened.removeCustomBackground()
    }

    @MainActor
    func testCustomBackgroundMissingFileFallsBackAndRemovalPreservesBuiltInSelection() throws {
        let suite = "MissingCustomBackgroundTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = directory.appendingPathComponent("custom.jpg")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        defaults.set("custom", forKey: BackgroundChoice.storageKey)
        XCTAssertEqual(BackgroundSettings(defaults: defaults, customImageURL: url).selection, .softGlow)
        let settings = BackgroundSettings(defaults: defaults, customImageURL: url)
        let data = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in }.pngData())
        try settings.saveCustomBackground(data)
        settings.select(.handpan)
        try settings.removeCustomBackground()
        XCTAssertEqual(settings.selection, .handpan)
        try Data([1, 2, 3]).write(to: url)
        defaults.set("custom", forKey: BackgroundChoice.storageKey)
        XCTAssertEqual(BackgroundSettings(defaults: defaults, customImageURL: url).selection, .softGlow)
        // A failed write must leave the existing selection intact.
        let blocked = BackgroundSettings(defaults: defaults, customImageURL: url.appendingPathComponent("blocked.jpg"))
        blocked.select(.handpan)
        XCTAssertThrowsError(try blocked.saveCustomBackground(data))
        XCTAssertEqual(blocked.selection, .handpan)
        XCTAssertNil(blocked.customImageData)
    }

    func testVersionHistoryMatchesAppVersionAndKeepsNewestFirst() throws {
        let entries = VersionHistory.entries
        XCTAssertFalse(entries.isEmpty)
        XCTAssertEqual(entries.first?.version, try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String))
        XCTAssertEqual(Set(entries.map(\.version)).count, entries.count)
        XCTAssertTrue(entries.allSatisfy { !$0.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        let versions = entries.map(\.version)
        XCTAssertEqual(versions, versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending })
        XCTAssertTrue(Set(["1.0", "1.1", "1.2"]).isSubset(of: Set(versions)))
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

    func testTimeEditorPreservesEveryClockTimeOnDSTDays() {
        for hour in 0...23 {
            for minute in [0, 30, 59] {
                let configuration = ReminderConfiguration(offsets: [0], hour: hour, minute: minute)
                let date = ReminderTimeEditor.date(for: configuration)
                XCTAssertEqual(ReminderTimeEditor.calendar.component(.hour, from: date), hour)
                XCTAssertEqual(ReminderTimeEditor.calendar.component(.minute, from: date), minute)
            }
        }
    }

    @MainActor
    func testReconciliationRetainsUnchangedRequestsAndReportsPartialFailure() async throws {
        let container = try ModelContainer(for: Birthday.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let client = FakeNotificationClient()
        let suite = "PartialFailure.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ReminderSettings(defaults: defaults)
        let coordinator = ReminderCoordinator(context: container.mainContext, settings: settings, client: client)
        container.mainContext.insert(Birthday(value: .init(name: "A", day: 1, month: 6)))
        try container.mainContext.save()
        await coordinator.reconcile()
        let original = client.pending
        XCTAssertFalse(original.isEmpty)
        client.addAttempts = 0
        await coordinator.reconcile()
        XCTAssertEqual(client.addAttempts, 0, "Unchanged requests must be retained")
        settings.update(.init(offsets: [7, 1, 0], hour: 9, minute: 0))
        client.failAfter = 1
        await coordinator.reconcile()
        XCTAssertNotNil(coordinator.errorMessage)
        XCTAssertEqual(client.pending.count, original.count + 1)
        for (id, reminder) in original { XCTAssertEqual(client.pending[id], reminder) }
        XCTAssertEqual(coordinator.scheduledCount, client.pending.count)
        XCTAssertEqual(coordinator.nextReminder, client.pending.values.map(\.fireDate).min())
        XCTAssertEqual(coordinator.scheduledThrough, client.pending.values.map(\.fireDate).max())
        client.failAfter = nil
        await coordinator.reconcile()
        XCTAssertNil(coordinator.errorMessage)
        XCTAssertEqual(coordinator.scheduledCount, client.pending.count)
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
    var addAttempts = 0
    var failAfter: Int?
    func authorizationStatus() async -> UNAuthorizationStatus { status }
    func requestPermission() async throws -> Bool { permissionRequests += 1; return status == .authorized }
    func pendingReminders() async -> [PlannedReminder] { Array(pending.values) }
    func deliveredIdentifiers() async -> [String] { delivered }
    func removePending(_ identifiers: [String]) { for id in identifiers { pending[id] = nil } }
    func removeDelivered(_ identifiers: [String]) { delivered.removeAll { identifiers.contains($0) } }
    func add(_ reminder: PlannedReminder) async throws {
        defer { addAttempts += 1 }
        if failAdding || failAfter.map({ addAttempts >= $0 }) == true { throw CocoaError(.fileWriteUnknown) }
        pending[reminder.id] = reminder
    }
}
