import XCTest
import UIKit
import SwiftUI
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
        XCTAssertEqual(Array(multiple.reminders.prefix(2)).map(\.fireDate), [try date(2025, 6, 9, 9), try date(2025, 6, 10, 9)])
    }

    func testIndividualRemindersOverrideGlobalDaysAndTimeWithoutAffectingOthers() throws {
        let inherited = BirthdayValue(name: "Global", day: 10, month: 6)
        let custom = BirthdayValue(name: "Custom", day: 10, month: 6,
                                   reminderConfiguration: .init(offsets: [7, 0], hour: 14, minute: 35))
        let disabled = BirthdayValue(name: "Off", day: 10, month: 6,
                                     reminderConfiguration: .init(offsets: [], hour: 9, minute: 0))
        let now = try date(2025, 1, 1)
        let plan = planner.plan(birthdays: [inherited, custom, disabled], configuration: .default, now: now)
        XCTAssertEqual(Array(plan.reminders.filter { $0.birthdayID == inherited.id }.prefix(2)).map(\.fireDate),
                       [try date(2025, 6, 9, 9), try date(2025, 6, 10, 9)])
        XCTAssertEqual(Array(plan.reminders.filter { $0.birthdayID == custom.id }.prefix(2)).map(\.fireDate),
                       [try date(2025, 6, 3, 14, 35), try date(2025, 6, 10, 14, 35)])
        XCTAssertFalse(plan.reminders.contains { $0.birthdayID == disabled.id })
        let changed = planner.plan(birthdays: [inherited, custom, disabled],
                                   configuration: .init(offsets: [2], hour: 8, minute: 15), now: now)
        XCTAssertEqual(changed.reminders.first { $0.birthdayID == inherited.id }?.fireDate, try date(2025, 6, 8, 8, 15))
        XCTAssertEqual(changed.reminders.filter { $0.birthdayID == custom.id }, plan.reminders.filter { $0.birthdayID == custom.id })
        let defaultsOff = planner.plan(birthdays: [inherited, custom, disabled],
                                       configuration: .init(offsets: [], hour: 9, minute: 0), now: now)
        XCTAssertEqual(defaultsOff.reminders, plan.reminders.filter { $0.birthdayID == custom.id })
    }

    func testCustomReminderLeapDayAndNormalization() throws {
        let custom = BirthdayValue(name: "Leap", day: 29, month: 2,
                                   reminderConfiguration: .init(offsets: [1, 1, 366, -1], hour: 14, minute: 35))
        let plan = planner.plan(birthdays: [custom], configuration: .default, now: try date(2025, 1, 1))
        XCTAssertEqual(plan.reminders.first?.fireDate, try date(2025, 2, 27, 14, 35))
        XCTAssertEqual(plan.reminders.count, 3)
        XCTAssertEqual(Set(plan.reminders.map(\.id)).count, 3)
    }

    @MainActor func testIndividualReminderChangesCancelObsoleteNotificationsAndRestoreDefaults() async throws {
        let client = FakeNotificationClient()
        let service = NotificationService(client: client)
        let now = try date(2025, 1, 1)
        let original = BirthdayValue(name: "Anna", day: 10, month: 6)
        let other = BirthdayValue(name: "Bob", day: 12, month: 6)
        _ = try await service.reconcile(birthdays: [original, other], configuration: .default, now: now, timeZone: zone)
        let initial = client.pending
        let custom = BirthdayValue(id: original.id, name: "Anna", day: 10, month: 6,
                                   reminderConfiguration: .init(offsets: [3, 0], hour: 15, minute: 20))
        _ = try await service.reconcile(birthdays: [custom, other], configuration: .default, now: now, timeZone: zone)
        let requests = client.pending.values.filter { $0.birthdayID == original.id }
        XCTAssertEqual(requests.count, 6)
        XCTAssertFalse(requests.contains { $0.id.hasSuffix(".1") })
        XCTAssertEqual(requests.map(\.fireDate).min(), try date(2025, 6, 7, 15, 20))
        XCTAssertTrue(requests.allSatisfy { calculator.calendar.component(.hour, from: $0.fireDate) == 15 })
        XCTAssertEqual(client.pending.filter { $0.value.birthdayID == other.id }, initial.filter { $0.value.birthdayID == other.id })
        let off = BirthdayValue(id: original.id, name: "Anna", day: 10, month: 6,
                                reminderConfiguration: .init(offsets: [], hour: 15, minute: 20))
        _ = try await service.reconcile(birthdays: [off, other], configuration: .default, now: now, timeZone: zone)
        XCTAssertFalse(client.pending.values.contains { $0.birthdayID == original.id })
        _ = try await service.reconcile(birthdays: [original, other], configuration: .default, now: now, timeZone: zone)
        XCTAssertEqual(client.pending, initial)
    }

    func testReminderPriorityIsPersonalThenGroupThenGlobalIncludingDisabledSchedules() throws {
        let global = ReminderConfiguration(offsets: [1], hour: 9, minute: 0)
        let group = ReminderConfiguration(offsets: [7], hour: 14, minute: 35)
        let personal = ReminderConfiguration(offsets: [3], hour: 17, minute: 10)
        let off = ReminderConfiguration(offsets: [], hour: 10, minute: 0)
        let inherited = BirthdayValue(name: "Group", day: 10, month: 6, groupName: "FAMILY")
        let person = BirthdayValue(name: "Personal", day: 10, month: 6, reminderConfiguration: personal, groupName: "Family")
        let personOff = BirthdayValue(name: "Person Off", day: 10, month: 6, reminderConfiguration: off, groupName: "Family")
        let noGroup = BirthdayValue(name: "Global", day: 10, month: 6)
        let groupDefault = BirthdayValue(name: "Friends", day: 10, month: 6, groupName: "Friends")
        let birthdays = [inherited, person, personOff, noGroup, groupDefault]
        let now = try date(2025, 1, 1)
        let result = planner.plan(birthdays: birthdays, configuration: global, now: now, groupConfigurations: ["family": group])
        XCTAssertEqual(result.reminders.first { $0.birthdayID == inherited.id }?.fireDate, try date(2025, 6, 3, 14, 35))
        XCTAssertEqual(result.reminders.first { $0.birthdayID == person.id }?.fireDate, try date(2025, 6, 7, 17, 10))
        for value in [noGroup, groupDefault] {
            XCTAssertEqual(result.reminders.first { $0.birthdayID == value.id }?.fireDate, try date(2025, 6, 9, 9))
        }
        XCTAssertFalse(result.reminders.contains { $0.birthdayID == personOff.id })
        XCTAssertEqual(result.reminders.count, 12, "Schedules must replace each other, not combine")
        let groupOff = planner.plan(birthdays: birthdays, configuration: global, now: now, groupConfigurations: ["family": off])
        XCTAssertFalse(groupOff.reminders.contains { $0.birthdayID == inherited.id })
        XCTAssertEqual(groupOff.reminders.filter { $0.birthdayID == person.id }, result.reminders.filter { $0.birthdayID == person.id })
        let globalOff = planner.plan(birthdays: birthdays, configuration: off, now: now, groupConfigurations: ["family": group])
        XCTAssertEqual(globalOff.reminders.count, 6)
        let reset = planner.plan(birthdays: birthdays, configuration: global, now: now)
        XCTAssertEqual(reset.reminders.first { $0.birthdayID == inherited.id }?.fireDate, try date(2025, 6, 9, 9))
        XCTAssertEqual(reset.reminders.filter { $0.birthdayID == person.id }, result.reminders.filter { $0.birthdayID == person.id })
    }

    @MainActor func testMovingBetweenGroupsReplacesOldNotificationsAndPersonalStillWins() async throws {
        let client = FakeNotificationClient()
        let service = NotificationService(client: client)
        let global = ReminderConfiguration(offsets: [1], hour: 9, minute: 0)
        let group = ReminderConfiguration(offsets: [7], hour: 14, minute: 35)
        let now = try date(2025, 1, 1)
        let id = UUID()
        let family = BirthdayValue(id: id, name: "Anna", day: 10, month: 6, groupName: "Family")
        _ = try await service.reconcile(birthdays: [family], configuration: global, now: now, timeZone: zone, groupConfigurations: ["family": group])
        XCTAssertTrue(client.pending.keys.allSatisfy { $0.hasSuffix(".7") })
        let friends = BirthdayValue(id: id, name: "Anna", day: 10, month: 6, groupName: "Friends")
        _ = try await service.reconcile(birthdays: [friends], configuration: global, now: now, timeZone: zone, groupConfigurations: ["family": group])
        XCTAssertEqual(client.pending.count, 3)
        XCTAssertTrue(client.pending.keys.allSatisfy { $0.hasSuffix(".1") })
        XCTAssertEqual(client.pending.values.map(\.fireDate).min(), try date(2025, 6, 9, 9))
        let custom = BirthdayValue(id: id, name: "Anna", day: 10, month: 6,
                                   reminderConfiguration: .init(offsets: [0], hour: 17, minute: 20), groupName: "Family")
        _ = try await service.reconcile(birthdays: [custom], configuration: global, now: now, timeZone: zone, groupConfigurations: ["family": group])
        XCTAssertTrue(client.pending.keys.allSatisfy { $0.hasSuffix(".0") })
        XCTAssertEqual(client.pending.values.map(\.fireDate).min(), try date(2025, 6, 10, 17, 20))
        _ = try await service.reconcile(birthdays: [family], configuration: global, now: now, timeZone: zone, groupConfigurations: ["family": group])
        XCTAssertTrue(client.pending.keys.allSatisfy { $0.hasSuffix(".7") })
    }

    @MainActor func testCoordinatorUsesSavedGroupSchedulesAndReconcilesGroupChanges() async throws {
        let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let suite = "GroupReminders.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ReminderSettings(defaults: defaults)
        settings.update(.init(offsets: [1], hour: 9, minute: 0))
        let client = FakeNotificationClient()
        let coordinator = ReminderCoordinator(context: context, settings: settings, client: client)
        let birthday = Birthday(value: .init(name: "Anna", day: 10, month: 6, groupName: "Family"))
        context.insert(birthday)
        try BirthdayGroupStore.setReminders(.init(offsets: [7], hour: 14, minute: 35), for: "Family", context: context)
        try context.save()
        await coordinator.reconcile()
        XCTAssertFalse(client.pending.isEmpty)
        XCTAssertTrue(client.pending.keys.allSatisfy { $0.hasSuffix(".7") })
        XCTAssertTrue(client.pending.values.allSatisfy { BirthdayCalculator().calendar.component(.hour, from: $0.fireDate) == 14 })
        try BirthdayGroupStore.setReminders(.init(offsets: [], hour: 14, minute: 35), for: "Family", context: context)
        try context.save()
        await coordinator.reconcile()
        XCTAssertTrue(client.pending.isEmpty)
        try BirthdayGroupStore.setReminders(nil, for: "Family", context: context)
        try context.save()
        await coordinator.reconcile()
        XCTAssertFalse(client.pending.isEmpty)
        XCTAssertTrue(client.pending.keys.allSatisfy { $0.hasSuffix(".1") })
        XCTAssertTrue(client.pending.values.allSatisfy { BirthdayCalculator().calendar.component(.hour, from: $0.fireDate) == 9 })
    }

    @MainActor func testGroupRemindersPersistOffAndResetForDefaultAndCustomGroups() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".store")
        defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
        func open() throws -> ModelContainer {
            try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        }
        let custom = ReminderConfiguration(offsets: [7, 0], hour: 16, minute: 45)
        do {
            let container = try open()
            try BirthdayGroupStore.include(["Team"], context: container.mainContext)
            for name in ["Family", "Team"] { try BirthdayGroupStore.setReminders(custom, for: name, context: container.mainContext) }
            try container.mainContext.save()
        }
        do {
            let container = try open()
            XCTAssertEqual(try BirthdayGroupStore.reminderConfigurations(context: container.mainContext), ["family": custom, "team": custom])
            try BirthdayGroupStore.setReminders(.init(offsets: [], hour: 16, minute: 45), for: "family", context: container.mainContext)
            try BirthdayGroupStore.setReminders(nil, for: "Team", context: container.mainContext)
            try container.mainContext.save()
        }
        let container = try open()
        let configs = try BirthdayGroupStore.reminderConfigurations(context: container.mainContext)
        XCTAssertEqual(configs["family"]?.offsets, [])
        XCTAssertNil(configs["team"])
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<BirthdayCategory>()), 2)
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
        XCTAssertEqual(settings.selection, .psytrance)
        settings.select(.psytrance)

        XCTAssertEqual(BackgroundSettings(defaults: defaults).selection, .psytrance)
    }

    @MainActor
    func testDefaultBackgroundIsRemainingArtwork() {
        let settings = BackgroundSettings(defaults: UserDefaults(suiteName: "BackgroundCalmTest")!)
        XCTAssertEqual(settings.selection, .psytrance)
        XCTAssertEqual(settings.selection.assetName, "BackgroundPsytrance")
    }

    @MainActor
    func testAddBirthdayActionUsesExplicitLabel() {
        XCTAssertEqual(BirthdayListView.addBirthdayTitle, "+ Add birthday")
    }



    @MainActor
    func testEnableRemindersRequestsPermissionDirectly() async throws {
        let client = FakeNotificationClient()
        client.status = .notDetermined
        let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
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

    @MainActor
    func testDefaultReminderMigrationPreservesTimeAndCustomChoices() throws {
        let cases: [([Int], [Int])] = [([7, 1], [1, 0]), ([20, 7, 1], [1, 0]),
                                      ([20], [1, 0]), ([20, 3, 1], [3, 1]), ([], [])]
        XCTAssertEqual(ReminderConfiguration.default.offsets, [1, 0])
        for (old, expected) in cases {
            let suite = "ReminderMigration.\(UUID())"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            defaults.set(try JSONEncoder().encode(ReminderConfiguration(offsets: old, hour: 14, minute: 35)),
                         forKey: "reminderConfiguration.v1")
            let settings = ReminderSettings(defaults: defaults)
            XCTAssertEqual(settings.configuration, .init(offsets: expected, hour: 14, minute: 35))
            XCTAssertEqual(ReminderSettings(defaults: defaults).configuration, settings.configuration)
            settings.update(.init(offsets: [3], hour: 8, minute: 15))
            XCTAssertEqual(ReminderSettings(defaults: defaults).configuration.offsets, [3])
        }
    }

    func testReminderPresetsAreFriendly() {
        XCTAssertEqual(ReminderConfiguration.presets.map(\.1), [0, 1])
        XCTAssertEqual(ReminderConfiguration.label(for: 7), "7 days before")
    }



    @MainActor
    func testCoordinatorReportsNearestReminderAndCapacity() async throws {
        let suite = "ReminderStatus.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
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
    func testLegacyBackgroundSelectionsFallBackToDefault() throws {
        let suite = "RemovedBackgroundTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for removed in ["softPaper", "pastelWatercolor"] {
            defaults.set(removed, forKey: BackgroundChoice.storageKey)
            XCTAssertEqual(BackgroundSettings(defaults: defaults).selection, .psytrance)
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
        XCTAssertEqual(settings.selection, .psytrance)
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
        reopened.select(.psytrance)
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
        XCTAssertEqual(reopened.selection, .psytrance)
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
        XCTAssertEqual(BackgroundSettings(defaults: defaults, customImageURL: url).selection, .psytrance)
        let settings = BackgroundSettings(defaults: defaults, customImageURL: url)
        let data = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in }.pngData())
        try settings.saveCustomBackground(data)
        settings.select(.psytrance)
        try settings.removeCustomBackground()
        XCTAssertEqual(settings.selection, .psytrance)
        try Data([1, 2, 3]).write(to: url)
        defaults.set("custom", forKey: BackgroundChoice.storageKey)
        XCTAssertEqual(BackgroundSettings(defaults: defaults, customImageURL: url).selection, .psytrance)
        // A failed write must leave the existing selection intact.
        let blocked = BackgroundSettings(defaults: defaults, customImageURL: url.appendingPathComponent("blocked.jpg"))
        blocked.select(.psytrance)
        XCTAssertThrowsError(try blocked.saveCustomBackground(data))
        XCTAssertEqual(blocked.selection, .psytrance)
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

    @MainActor
    func testRemovedBackgroundsFallBackToRemainingArtwork() throws {
        let suite = "RemovedBackgroundTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(BackgroundChoice.defaultChoice, .psytrance)
        XCTAssertEqual(Set(BackgroundChoice.allCases), [.custom, .softGlow, .psytrance])
        for removed in ["birthdayCartoon", "japaneseKawaii", "retroPop", "clayCharacters",
                        "celestialNight", "scandinavianFolk", "techno", "drumAndBass", "handpan"] {
            defaults.set(removed, forKey: BackgroundChoice.storageKey)
            XCTAssertEqual(BackgroundSettings(defaults: defaults).selection, .psytrance)
        }
        defaults.set("softGlow", forKey: BackgroundChoice.storageKey)
        XCTAssertEqual(BackgroundSettings(defaults: defaults).selection, .softGlow)
    }

    @MainActor
    func testTextThemeFollowsBackgroundBrightness() throws {
        let suite = "BackgroundContrastTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = directory.appendingPathComponent("custom.jpg")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let settings = BackgroundSettings(defaults: defaults, customImageURL: url)
        XCTAssertEqual(settings.preferredColorScheme, .dark)
        for (color, expected) in [(UIColor.black, ColorScheme.dark), (UIColor.white, ColorScheme.light)] {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
            }
            try settings.saveCustomBackground(try XCTUnwrap(image.pngData()))
            XCTAssertEqual(settings.preferredColorScheme, expected)
            XCTAssertEqual(BackgroundSettings(defaults: defaults, customImageURL: url).preferredColorScheme, expected)
        }
        settings.select(.softGlow)
        XCTAssertNil(settings.preferredColorScheme)
        settings.select(.psytrance)
        XCTAssertEqual(settings.preferredColorScheme, .dark)
    }

    func testSettingsUsesFullScreenOnIPadInAllSizeClasses() {
        XCTAssertTrue(SettingsPresentation.usesFullScreen(for: .pad))
        XCTAssertFalse(SettingsPresentation.usesFullScreen(for: .phone))
        XCTAssertFalse(SettingsPresentation.usesFullScreen(for: .mac))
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
        let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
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
