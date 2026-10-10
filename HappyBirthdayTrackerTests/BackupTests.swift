import XCTest
import SwiftData
import UIKit
@testable import HappyBirthdayTracker

final class BackupTests: XCTestCase {
    @MainActor private func store() throws -> ModelContainer {
        let container = try ModelContainer(for: Birthday.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        container.mainContext.autosaveEnabled = false
        return container
    }
    @MainActor private func photo() throws -> Data {
        try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }.pngData())
    }
    @MainActor func testRoundTripPreservesIDsDatesAndPhotos() throws {
        let source = try store(), destination = try store()
        let value = BirthdayValue(name: "Leap", day: 29, month: 2, year: 2000)
        let image = try photo()
        source.mainContext.insert(Birthday(value: value, photoData: image))
        source.mainContext.insert(Birthday(value: .init(name: "Unknown year", day: 4, month: 5)))
        try source.mainContext.save()
        let original = try BackupStore.export(context: source.mainContext)
        let decoded = try BirthdayBackup.decode(original.encoded())
        XCTAssertEqual(decoded.birthdays, original.birthdays)
        XCTAssertEqual(try BackupStore.restore(decoded, context: destination.mainContext).additions.count, 2)
        let restored = try BackupStore.export(context: destination.mainContext)
        XCTAssertEqual(Set(restored.birthdays.map(\.id)), Set(original.birthdays.map(\.id)))
        XCTAssertEqual(restored.birthdays.first { $0.id == value.id }?.photoData, image)
        XCTAssertEqual(try BackupStore.restore(decoded, context: destination.mainContext).duplicates.count, 2)
    }
    func testRejectsMalformedUnsupportedInvalidDatesAndNames() throws {
        for input in ["{}", "not json", "{\"format\":\"Other\",\"version\":1,\"birthdays\":[]}", "{\"format\":\"HappyBirthdayTracker\",\"version\":2,\"birthdays\":[]}"] {
            XCTAssertThrowsError(try BirthdayBackup.decode(Data(input.utf8)))
        }
        for value in [BirthdayValue(name: " ", day: 1, month: 1), .init(name: "Bad date", day: 31, month: 4), .init(name: "Future", day: 1, month: 1, year: 9999)] {
            XCTAssertThrowsError(try BirthdayBackup.decode(BirthdayBackup(birthdays: [.init(value: value)]).encoded()))
        }
        XCTAssertThrowsError(try BirthdayBackup.decode(BirthdayBackup(birthdays: [.init(value: .init(name: "Photo", day: 1, month: 1), photoData: Data([0, 1]))]).encoded()))
    }
    @MainActor func testDuplicatesPreserveExistingAndFirstFileEntry() throws {
        let container = try store(), context = container.mainContext
        let original = BirthdayValue(name: "Anna", day: 10, month: 6, year: 1990)
        let image = try photo()
        context.insert(Birthday(value: original, photoData: image)); try context.save()
        let firstNew = BackupEntry(value: .init(name: "Bob", day: 3, month: 4), photoData: image)
        let backup = BirthdayBackup(birthdays: [
            .init(value: .init(id: original.id, name: "Changed", day: 1, month: 1)),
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
        let valid = BackupEntry(value: .init(name: "Leap", day: 29, month: 2, year: 2000), photoData: try photo())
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
