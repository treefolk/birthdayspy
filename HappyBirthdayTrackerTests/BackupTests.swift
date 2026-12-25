import XCTest
import SwiftData
import UIKit
@testable import HappyBirthdayTracker

final class BackupTests: XCTestCase {
    func testOnlySuccessfulExportsUpdateSavedDate() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let cancelled = Result<URL, Error>.failure(CocoaError(.userCancelled))
        BackupExportHistory.record(cancelled, in: defaults)
        XCTAssertNil(defaults.object(forKey: BackupExportHistory.key))
        let success = Result<URL, Error>.success(URL(fileURLWithPath: "/backup.json"))
        for timestamp in [100.0, 200.0] {
            BackupExportHistory.record(success, at: Date(timeIntervalSince1970: timestamp), in: defaults)
            BackupExportHistory.record(.failure(CocoaError(.fileWriteNoPermission)), in: defaults)
            BackupExportHistory.record(cancelled, in: defaults)
            XCTAssertEqual(UserDefaults(suiteName: suite)?.double(forKey: BackupExportHistory.key), timestamp)
        }
    }

    @MainActor private func store() throws -> ModelContainer {
        let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        container.mainContext.autosaveEnabled = false
        return container
    }
    @MainActor private func photo() throws -> Data {
        try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }.pngData())
    }
    @MainActor func testRoundTripPreservesIDsDatesPhotosAndNotes() throws {
        let source = try store(), destination = try store()
        let value = BirthdayValue(name: "Leap", day: 29, month: 2, year: 2000, hour: 23, minute: 59, note: "Gift: café voucher 🎂\nLoves books")
        let image = try photo()
        source.mainContext.insert(Birthday(value: value, photoData: image))
        source.mainContext.insert(Birthday(value: .init(name: "Unknown year", day: 4, month: 5)))
        try source.mainContext.save()
        let original = try BackupStore.export(context: source.mainContext)
        let decoded = try BirthdayBackup.decode(original.encoded())
        XCTAssertEqual(decoded.version, 6)
        XCTAssertEqual(decoded.birthdays, original.birthdays)
        XCTAssertEqual(try BackupStore.restore(decoded, context: destination.mainContext).additions.count, 2)
        let restored = try BackupStore.export(context: destination.mainContext)
        XCTAssertEqual(Set(restored.birthdays.map(\.id)), Set(original.birthdays.map(\.id)))
        XCTAssertEqual(restored.birthdays.first { $0.id == value.id }?.photoData, image)
        XCTAssertEqual(restored.birthdays.first { $0.id == value.id }?.value, value)
        XCTAssertEqual(try BackupStore.restore(decoded, context: destination.mainContext).duplicates.count, 2)
    }
    func testLegacyBackupHasUnknownTimeAndInvalidTimesAreRejected() throws {
        let legacy = #"{"format":"HappyBirthdayTracker","version":1,"birthdays":[{"id":"00000000-0000-0000-0000-000000000001","name":"Legacy","day":1,"month":1}]}"#
        let decoded = try BirthdayBackup.decode(Data(legacy.utf8))
        XCTAssertNil(decoded.birthdays.first?.value.hour)
        XCTAssertNil(decoded.birthdays.first?.value.minute)
        for (hour, minute) in [(24, 0), (-1, 0), (0, 60), (0, -1)] {
            let entry = BackupEntry(value: .init(name: "Invalid", day: 1, month: 1, hour: hour, minute: minute))
            XCTAssertThrowsError(try BirthdayBackup.decode(BirthdayBackup(birthdays: [entry]).encoded()))
        }
        let partial = BackupEntry(value: .init(name: "Partial", day: 1, month: 1, hour: 12))
        XCTAssertThrowsError(try BirthdayBackup.decode(BirthdayBackup(birthdays: [partial]).encoded()))
    }

    @MainActor func testOlderBackupsWithoutNotesStillRestore() throws {
        for version in [1, 2, 3, 4, 5] {
            let json = """
            {"format":"HappyBirthdayTracker","version":\(version),"birthdays":[{"id":"00000000-0000-0000-0000-000000000001","name":"Legacy","day":1,"month":1}]}
            """
            let backup = try BirthdayBackup.decode(Data(json.utf8))
            XCTAssertNil(backup.birthdays.first?.note)
            let destination = try store()
            _ = try BackupStore.restore(backup, context: destination.mainContext)
            let birthday = try XCTUnwrap(destination.mainContext.fetch(FetchDescriptor<Birthday>()).first)
            XCTAssertEqual(birthday.name, "Legacy")
            XCTAssertNil(birthday.note)
            XCTAssertNil(birthday.groupName)
            XCTAssertNil(birthday.reminderConfiguration)
        }
    }

    @MainActor func testBackupPreservesCustomOffAndInheritedReminders() throws {
        let source = try store(), destination = try store()
        let custom = ReminderConfiguration(offsets: [7, 0], hour: 16, minute: 45)
        let off = ReminderConfiguration(offsets: [], hour: 16, minute: 45)
        let values = [BirthdayValue(name: "Global", day: 1, month: 1),
                      BirthdayValue(name: "Custom", day: 2, month: 1, reminderConfiguration: custom),
                      BirthdayValue(name: "Off", day: 3, month: 1, reminderConfiguration: off)]
        for value in values { source.mainContext.insert(Birthday(value: value)) }
        try source.mainContext.save()
        let backup = try BirthdayBackup.decode(BackupStore.export(context: source.mainContext).encoded())
        _ = try BackupStore.restore(backup, context: destination.mainContext)
        let restored = try BackupStore.export(context: destination.mainContext).birthdays
        for value in values {
            XCTAssertEqual(restored.first { $0.id == value.id }?.value, value)
        }
        // A duplicate's custom reminders must not overwrite the stored preference.
        let duplicate = BirthdayBackup(birthdays: [.init(value: .init(id: values[1].id, name: "Changed", day: 2, month: 1, reminderConfiguration: off))])
        XCTAssertEqual(try BackupStore.restore(duplicate, context: destination.mainContext).duplicates.count, 1)
        XCTAssertEqual(try BackupStore.export(context: destination.mainContext).birthdays.first { $0.id == values[1].id }?.reminderConfiguration, custom)
    }

    func testBackupRejectsInvalidCustomReminders() throws {
        for configuration in [ReminderConfiguration(offsets: [-1], hour: 9, minute: 0),
                              .init(offsets: [366], hour: 9, minute: 0),
                              .init(offsets: [1, 1], hour: 9, minute: 0),
                              .init(offsets: [0], hour: 24, minute: 0),
                              .init(offsets: [0], hour: 9, minute: 60)] {
            let backup = BirthdayBackup(birthdays: [.init(value: .init(name: "Invalid", day: 1, month: 1, reminderConfiguration: configuration))])
            XCTAssertThrowsError(try BirthdayBackup.decode(backup.encoded()))
        }
    }

    @MainActor func testGroupsAndAssignmentsRoundTripAndMergeWithoutOverwritingDuplicates() throws {
        let source = try store(), destination = try store()
        try BirthdayGroupStore.include(["Work", "Empty Group"], context: source.mainContext)
        let value = BirthdayValue(name: "Anna", day: 1, month: 1, groupName: "Work")
        source.mainContext.insert(Birthday(value: value))
        source.mainContext.insert(Birthday(value: .init(name: "Bob", day: 2, month: 1, groupName: "Family")))
        try source.mainContext.save()
        let original = try BackupStore.export(context: source.mainContext)
        let backup = try BirthdayBackup.decode(original.encoded())
        XCTAssertEqual(backup.groups, original.groups)
        try BirthdayGroupStore.include(["WORK"], context: destination.mainContext)
        destination.mainContext.insert(Birthday(value: .init(id: value.id, name: "Anna", day: 1, month: 1, groupName: "Friends")))
        try destination.mainContext.save()
        let preview = try BackupStore.preview(backup, context: destination.mainContext)
        XCTAssertEqual(preview.groupAdditions, ["Empty Group"])
        XCTAssertEqual(preview.duplicates.count, 1)
        XCTAssertEqual(try destination.mainContext.fetchCount(FetchDescriptor<BirthdayCategory>()), 1, "Preview must not create groups")
        _ = try BackupStore.restore(backup, context: destination.mainContext)
        let restored = try BackupStore.export(context: destination.mainContext)
        XCTAssertEqual(restored.birthdays.first { $0.id == value.id }?.groupName, "Friends")
        XCTAssertEqual(restored.birthdays.first { $0.name == "Bob" }?.groupName, "Family")
        XCTAssertEqual(try destination.mainContext.fetchCount(FetchDescriptor<BirthdayCategory>()), 2)
        XCTAssertTrue(try BirthdayGroupStore.names(context: destination.mainContext).contains("Empty Group"))
        let fresh = try store()
        _ = try BackupStore.restore(backup, context: fresh.mainContext)
        XCTAssertEqual(try BackupStore.export(context: fresh.mainContext).birthdays.first { $0.id == value.id }?.value, value)
    }

    @MainActor func testGroupsOnlyBackupCanBeRestoredAndAssignmentsResolveByName() async throws {
        let destination = try store()
        let groupsOnly = BirthdayBackup(birthdays: [], groups: ["Neighbors"])
        let preview = try BackupStore.preview(groupsOnly, context: destination.mainContext)
        XCTAssertTrue(preview.hasChanges)
        XCTAssertTrue(preview.additions.isEmpty)
        _ = try await BackupStore.restoreAsync(groupsOnly, context: destination.mainContext)
        XCTAssertFalse(try BackupStore.preview(groupsOnly, context: destination.mainContext).hasChanges)
        let backup = BirthdayBackup(birthdays: [.init(value: .init(name: "Anna", day: 1, month: 1, groupName: " neighbors "))])
        _ = try BackupStore.restore(backup, context: destination.mainContext)
        XCTAssertEqual(try BackupStore.export(context: destination.mainContext).birthdays.first?.groupName, "Neighbors")
        XCTAssertEqual(try destination.mainContext.fetchCount(FetchDescriptor<BirthdayCategory>()), 1)
    }

    @MainActor func testInvalidGroupsRejectWholeBackupWithoutCreatingGroupsOrBirthdays() throws {
        let destination = try store()
        for invalid in [" ", "Two\nLines", String(repeating: "a", count: 61)] {
            let backup = BirthdayBackup(birthdays: [.init(value: .init(name: "Anna", day: 1, month: 1))], groups: ["Valid", invalid])
            XCTAssertThrowsError(try BirthdayBackup.decode(backup.encoded()))
            XCTAssertThrowsError(try BackupStore.restore(backup, context: destination.mainContext))
            let assigned = BirthdayBackup(birthdays: [.init(value: .init(name: "Anna", day: 1, month: 1, groupName: invalid))])
            XCTAssertThrowsError(try BirthdayBackup.decode(assigned.encoded()))
        }
        XCTAssertEqual(try destination.mainContext.fetchCount(FetchDescriptor<BirthdayCategory>()), 0)
        XCTAssertEqual(try destination.mainContext.fetchCount(FetchDescriptor<Birthday>()), 0)
    }

    @MainActor func testGroupReminderBackupsRestoreCustomOffAndPersonalPriority() throws {
        let source = try store(), destination = try store()
        let group = ReminderConfiguration(offsets: [7], hour: 14, minute: 35)
        let off = ReminderConfiguration(offsets: [], hour: 10, minute: 0)
        try BirthdayGroupStore.setReminders(group, for: "Family", context: source.mainContext)
        try BirthdayGroupStore.setReminders(off, for: "Team", context: source.mainContext)
        let personal = BirthdayValue(name: "Anna", day: 1, month: 1,
                                     reminderConfiguration: .init(offsets: [0], hour: 17, minute: 20), groupName: "Family")
        source.mainContext.insert(Birthday(value: personal))
        try source.mainContext.save()
        let original = try BackupStore.export(context: source.mainContext)
        let decoded = try BirthdayBackup.decode(original.encoded())
        XCTAssertEqual(decoded.groupReminders, original.groupReminders)
        let preview = try BackupStore.preview(decoded, context: destination.mainContext)
        XCTAssertEqual(preview.groupReminderAdditions.count, 2)
        _ = try BackupStore.restore(decoded, context: destination.mainContext)
        XCTAssertEqual(try BirthdayGroupStore.reminderConfigurations(context: destination.mainContext), ["family": group, "team": off])
        XCTAssertEqual(try BackupStore.export(context: destination.mainContext).birthdays.first?.value, personal)
        XCTAssertFalse(try BackupStore.preview(decoded, context: destination.mainContext).hasChanges)
    }

    @MainActor func testGroupReminderOnlyImportPreservesExistingPreferencesAndMembers() throws {
        let destination = try store()
        let incoming = ReminderConfiguration(offsets: [7], hour: 14, minute: 35)
        let original = ReminderConfiguration(offsets: [3], hour: 17, minute: 20)
        try BirthdayGroupStore.setReminders(original, for: "Team", context: destination.mainContext)
        try BirthdayGroupStore.include(["Default Team"], context: destination.mainContext)
        destination.mainContext.insert(Birthday(value: .init(name: "Local", day: 1, month: 1, groupName: "Friends")))
        try destination.mainContext.save()
        let backup = BirthdayBackup(birthdays: [], groupReminders: ["Family", "Friends", "TEAM", "Default Team"].map { .init(name: $0, configuration: incoming) })
        let preview = try BackupStore.preview(backup, context: destination.mainContext)
        XCTAssertTrue(preview.hasChanges)
        XCTAssertTrue(preview.additions.isEmpty)
        XCTAssertEqual(preview.groupReminderAdditions.map(\.name), ["Family"])
        _ = try BackupStore.restore(backup, context: destination.mainContext)
        let configs = try BirthdayGroupStore.reminderConfigurations(context: destination.mainContext)
        XCTAssertEqual(configs["family"], incoming)
        XCTAssertEqual(configs["team"], original)
        XCTAssertNil(configs["friends"])
        XCTAssertNil(configs["default team"])
    }

    @MainActor func testInvalidGroupRemindersRejectEntireBackup() throws {
        let destination = try store()
        let valid = GroupReminderBackup(name: "Family", configuration: .default)
        for invalid in [GroupReminderBackup(name: " ", configuration: .default),
                        .init(name: "Team", configuration: .init(offsets: [366], hour: 9, minute: 0)),
                        .init(name: "Team", configuration: .init(offsets: [0], hour: 24, minute: 0)),
                        .init(name: "family", configuration: .default)] {
            let backup = BirthdayBackup(birthdays: [], groups: ["New Group"], groupReminders: [valid, invalid])
            XCTAssertThrowsError(try BirthdayBackup.decode(backup.encoded()))
            XCTAssertThrowsError(try BackupStore.restore(backup, context: destination.mainContext))
        }
        XCTAssertEqual(try destination.mainContext.fetchCount(FetchDescriptor<BirthdayCategory>()), 0)
    }

    func testRejectsMalformedUnsupportedInvalidDatesAndNames() throws {
        for input in ["{}", "not json", "{\"format\":\"Other\",\"version\":1,\"birthdays\":[]}", "{\"format\":\"HappyBirthdayTracker\",\"version\":7,\"birthdays\":[]}"] {
            XCTAssertThrowsError(try BirthdayBackup.decode(Data(input.utf8)))
        }
        for value in [BirthdayValue(name: " ", day: 1, month: 1), .init(name: "Bad date", day: 31, month: 4), .init(name: "Future", day: 1, month: 1, year: 9999)] {
            XCTAssertThrowsError(try BirthdayBackup.decode(BirthdayBackup(birthdays: [.init(value: value)]).encoded()))
        }
        XCTAssertThrowsError(try BirthdayBackup.decode(BirthdayBackup(birthdays: [.init(value: .init(name: "Photo", day: 1, month: 1), photoData: Data([0, 1]))]).encoded()))
    }
    @MainActor func testDuplicatesPreserveExistingAndFirstFileEntry() throws {
        let container = try store(), context = container.mainContext
        let original = BirthdayValue(name: "Anna", day: 10, month: 6, year: 1990, note: "Keep my existing note")
        let image = try photo()
        context.insert(Birthday(value: original, photoData: image)); try context.save()
        let firstNew = BackupEntry(value: .init(name: "Bob", day: 3, month: 4), photoData: image)
        let backup = BirthdayBackup(birthdays: [
            .init(value: .init(id: original.id, name: "Changed", day: 1, month: 1, note: "Conflicting imported note")),
            .init(value: .init(name: " anna \n", day: 10, month: 6, year: 1990)),
            firstNew, .init(value: .init(name: "BOB", day: 3, month: 4)),
            .init(value: .init(name: "Anna", day: 10, month: 6))
        ])
        let preview = try BackupStore.preview(backup, context: context)
        XCTAssertEqual(preview.additions.count, 2); XCTAssertEqual(preview.duplicates.count, 3)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Birthday>()), 1, "Preview must not write")
        _ = try BackupStore.restore(backup, context: context)
        let entries = try BackupStore.export(context: context).birthdays
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries.first { $0.id == original.id }, BackupEntry(value: original, photoData: image))
        XCTAssertEqual(entries.first { $0.id == firstNew.id }, firstNew)
    }
    @MainActor func testInvalidImportIsAtomicAndConfirmationRechecksDuplicates() throws {
        let container = try store(), context = container.mainContext
        let value = BirthdayValue(name: "Existing", day: 1, month: 1)
        context.insert(Birthday(value: value)); try context.save()
        let valid = BackupEntry(value: .init(name: "New", day: 2, month: 2))
        let bad = BirthdayBackup(birthdays: [valid, .init(value: .init(name: "Bad", day: 30, month: 2))])
        XCTAssertThrowsError(try BackupStore.restore(bad, context: context))
        XCTAssertEqual(try BackupStore.export(context: context).birthdays, [.init(value: value)])
        let backup = BirthdayBackup(birthdays: [valid])
        XCTAssertEqual(try BackupStore.preview(backup, context: context).additions.count, 1)
        context.insert(Birthday(value: valid.value)); try context.save()
        XCTAssertEqual(try BackupStore.restore(backup, context: context).additions.count, 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Birthday>()), 2)
    }
    @MainActor func testAsyncRestoreValidatesAndRechecksDuplicates() async throws {
        let container = try store()
        let valid = BackupEntry(value: .init(name: "Leap", day: 29, month: 2, year: 2000, hour: 23, minute: 59, note: "Gift: café voucher 🎂\nLoves books"), photoData: try photo())
        let bad = BirthdayBackup(birthdays: [valid, .init(value: .init(name: "Invalid", day: 31, month: 4))])
        do {
            _ = try await BackupStore.restoreAsync(bad, context: container.mainContext)
            XCTFail("Expected invalid backup rejection")
        } catch { }
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Birthday>()), 0)
        let backup = BirthdayBackup(birthdays: [valid])
        let first = try await BackupStore.restoreAsync(backup, context: container.mainContext)
        XCTAssertEqual(first.additions.count, 1)
        let second = try await BackupStore.restoreAsync(backup, context: container.mainContext)
        XCTAssertEqual(second.duplicates.count, 1)
        XCTAssertEqual(try BackupStore.export(context: container.mainContext).birthdays, [valid])
    }

    @MainActor func testImportedBirthdaysReconcileReminders() async throws {
        let container = try store()
        let client = FakeNotificationClient()
        let suite = "BackupTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let coordinator = ReminderCoordinator(context: container.mainContext, settings: ReminderSettings(defaults: defaults), client: client)
        _ = try BackupStore.restore(.init(birthdays: [.init(value: .init(name: "Imported", day: 1, month: 6))]), context: container.mainContext)
        await coordinator.reconcile()
        XCTAssertFalse(client.pending.isEmpty)
        XCTAssertTrue(client.pending.values.allSatisfy { $0.body.hasPrefix("Imported") })
    }
}
