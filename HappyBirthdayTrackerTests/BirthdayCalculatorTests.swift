import XCTest
import SwiftData
@testable import HappyBirthdayTracker

final class BirthdayCalculatorTests: XCTestCase {
    let calculator = BirthdayCalculator(timeZone: TimeZone(secondsFromGMT: 0) ?? .gmt)

    func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try XCTUnwrap(calculator.date(year: year, month: month, day: day))
    }

    func testOptionalBirthTimeValidationAndOccurrence() throws {
        let now = try date(2025, 6, 10)
        let plain = BirthdayValue(name: "A", day: 10, month: 6, year: 2000)
        for (hour, minute) in [(0, 0), (23, 59), (12, 30)] {
            let timed = BirthdayValue(id: plain.id, name: plain.name, day: plain.day, month: plain.month,
                                      year: plain.year, hour: hour, minute: minute)
            XCTAssertNil(calculator.validationMessage(for: timed, now: now))
            XCTAssertEqual(calculator.nextOccurrence(for: timed, from: now), calculator.nextOccurrence(for: plain, from: now))
        }
        XCTAssertNil(calculator.birthTimeDescription(for: plain))
        XCTAssertEqual(calculator.birthTimeDescription(for: .init(name: "A", day: 1, month: 1, hour: 0, minute: 0)), "00:00")
        XCTAssertEqual(calculator.birthTimeDescription(for: .init(name: "A", day: 1, month: 1, hour: 23, minute: 59)), "23:59")
        XCTAssertNotNil(calculator.validationMessage(for: .init(name: "A", day: 1, month: 1, minute: 30), now: now))
    }

    @MainActor func testBirthTimePersistsUpdatesAndClears() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".store")
        defer {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let id = UUID()
        do {
            let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
            let birthday = Birthday(value: .init(id: id, name: "A", day: 1, month: 1, hour: 0, minute: 0))
            container.mainContext.insert(birthday)
            try container.mainContext.save()
        }
        let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        let birthday = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Birthday>()).first)
        XCTAssertEqual(birthday.id, id)
        XCTAssertEqual(birthday.value.hour, 0)
        XCTAssertEqual(birthday.value.minute, 0)
        birthday.update(from: .init(id: id, name: "A", day: 1, month: 1, hour: 23, minute: 59))
        try container.mainContext.save()
        XCTAssertEqual(birthday.value.hour, 23)
        XCTAssertEqual(birthday.value.minute, 59)
        birthday.update(from: .init(id: id, name: "A", day: 1, month: 1))
        try container.mainContext.save()
        XCTAssertNil(birthday.birthHour)
        XCTAssertNil(birthday.birthMinute)
    }

    @MainActor func testNotePersistsAfterReopeningAndCanBeEditedAndCleared() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".store")
        defer {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let id = UUID()
        let original = "Gift ideas: café voucher 🎂\nFavorite color: blue"
        let edited = "Book a table\nBring flowers"
        func open() throws -> ModelContainer {
            try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        }
        do {
            let container = try open()
            let birthday = Birthday(value: .init(id: id, name: "Anna", day: 1, month: 1, note: original))
            container.mainContext.insert(birthday)
            try container.mainContext.save()
        }
        do {
            let container = try open()
            let birthday = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Birthday>()).first)
            XCTAssertEqual(birthday.value.note, original)
            birthday.update(from: .init(id: id, name: "Anna", day: 1, month: 1, note: edited))
            try container.mainContext.save()
        }
        do {
            let container = try open()
            let birthday = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Birthday>()).first)
            XCTAssertEqual(birthday.value.note, edited)
            birthday.update(from: .init(id: id, name: "Anna", day: 1, month: 1))
            try container.mainContext.save()
        }
        let reopened = try open()
        let birthday = try XCTUnwrap(reopened.mainContext.fetch(FetchDescriptor<Birthday>()).first)
        XCTAssertEqual(birthday.id, id)
        XCTAssertNil(birthday.note)
        XCTAssertNil(birthday.value.note)
    }

    @MainActor func testCustomRemindersPersistIncludingOffAndReturnToGlobalDefaults() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".store")
        defer {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let id = UUID()
        let custom = ReminderConfiguration(offsets: [7, 0], hour: 16, minute: 45)
        let off = ReminderConfiguration(offsets: [], hour: 16, minute: 45)
        func open() throws -> ModelContainer {
            try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        }
        do {
            let container = try open()
            let birthday = Birthday(value: .init(id: id, name: "Anna", day: 1, month: 1))
            XCTAssertNil(birthday.reminderConfiguration)
            container.mainContext.insert(birthday)
            birthday.update(from: .init(id: id, name: "Anna", day: 1, month: 1, reminderConfiguration: custom))
            try container.mainContext.save()
        }
        do {
            let container = try open()
            let birthday = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Birthday>()).first)
            XCTAssertEqual(birthday.value.reminderConfiguration, custom)
            birthday.update(from: .init(id: id, name: "Anna", day: 1, month: 1, reminderConfiguration: off))
            try container.mainContext.save()
        }
        do {
            let container = try open()
            let birthday = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Birthday>()).first)
            XCTAssertEqual(birthday.value.reminderConfiguration, off)
            birthday.update(from: .init(id: id, name: "Anna", day: 1, month: 1))
            try container.mainContext.save()
        }
        let container = try open()
        let birthday = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Birthday>()).first)
        XCTAssertNil(birthday.value.reminderConfiguration)
        XCTAssertNil(birthday.reminderOffsets)
        XCTAssertNil(birthday.reminderHour)
        XCTAssertNil(birthday.reminderMinute)
    }

    func testGroupNamesDefaultsValidationAndFiltering() {
        XCTAssertEqual(BirthdayGroups.names(in: []), ["Family", "Friends"])
        XCTAssertEqual(BirthdayGroups.names(in: [" friends ", "Colleagues", "COLLEAGUES", " family ", "Neighbors"]),
                       ["Family", "Friends", "Colleagues", "Neighbors"])
        for invalid in ["", " \n ", "Two\nLines", String(repeating: "a", count: 61)] {
            XCTAssertFalse(BirthdayGroups.isValid(invalid))
        }
        XCTAssertTrue(BirthdayGroups.isValid("  Café friends 🎂  "))
        XCTAssertEqual(BirthdayGroups.canonical(" family ", in: []), "Family")
        XCTAssertEqual(BirthdayGroups.canonical("WORK", in: ["Work"]), "Work")
        XCTAssertTrue(BirthdayGroups.matches("Family", filter: nil))
        XCTAssertTrue(BirthdayGroups.matches(nil, filter: ""))
        XCTAssertFalse(BirthdayGroups.matches("Friends", filter: ""))
        XCTAssertTrue(BirthdayGroups.matches("Friends", filter: "friends"))
        XCTAssertFalse(BirthdayGroups.matches(nil, filter: "Family"))
        XCTAssertFalse(BirthdayGroups.matches("Friends", filter: "Family"))
    }

    @MainActor func testGroupAssignmentAndEmptyCustomGroupPersistAfterReopening() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".store")
        defer {
            for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let id = UUID()
        func open() throws -> ModelContainer {
            try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        }
        do {
            let store = try open()
            try BirthdayGroupStore.include(["Colleagues", "COLLEAGUES", "Empty Group", "Family"], context: store.mainContext)
            store.mainContext.insert(Birthday(value: .init(id: id, name: "Anna", day: 1, month: 1, groupName: "Colleagues")))
            try store.mainContext.save()
        }
        do {
            let store = try open()
            let birthday = try XCTUnwrap(store.mainContext.fetch(FetchDescriptor<Birthday>()).first)
            XCTAssertEqual(birthday.value.groupName, "Colleagues")
            XCTAssertEqual(try store.mainContext.fetchCount(FetchDescriptor<BirthdayCategory>()), 2)
            XCTAssertEqual(try BirthdayGroupStore.names(context: store.mainContext), ["Family", "Friends", "Colleagues", "Empty Group"])
            birthday.update(from: .init(id: id, name: "Anna", day: 1, month: 1, groupName: "Friends"))
            try store.mainContext.save()
        }
        do {
            let store = try open()
            let birthday = try XCTUnwrap(store.mainContext.fetch(FetchDescriptor<Birthday>()).first)
            XCTAssertEqual(birthday.value.groupName, "Friends")
            birthday.update(from: .init(id: id, name: "Anna", day: 1, month: 1))
            try store.mainContext.save()
        }
        let store = try open()
        let birthday = try XCTUnwrap(store.mainContext.fetch(FetchDescriptor<Birthday>()).first)
        XCTAssertNil(birthday.value.groupName)
        store.mainContext.delete(birthday)
        try store.mainContext.save()
        XCTAssertTrue(try BirthdayGroupStore.names(context: store.mainContext).contains("Empty Group"))
        XCTAssertTrue(try BirthdayGroupStore.names(context: store.mainContext).contains("Colleagues"))
    }

    func testNextOccurrencesAndAges() throws {
        let cases: [(Int, Int, Int, Int, Int, Int, Int, Int)] = [
            (2025, 6, 10, 8, 20, 2025, 71, 35),
            (2025, 6, 10, 5, 20, 2026, 344, 36),
            (2025, 6, 10, 6, 10, 2025, 0, 35),
            (2025, 12, 31, 1, 1, 2026, 1, 36)
        ]
        for (y, m, d, bm, bd, expectedYear, days, age) in cases {
            let value = BirthdayValue(name: "Anna", day: bd, month: bm, year: 1990)
            let result = try XCTUnwrap(calculator.nextOccurrence(for: value, from: date(y, m, d)))
            XCTAssertEqual(result.date, try date(expectedYear, bm, bd))
            XCTAssertEqual(result.daysAway, days)
            XCTAssertEqual(result.turningAge, age)
        }
    }

    func testLeapDayPolicyAndAge() throws {
        let value = BirthdayValue(name: "Leap", day: 29, month: 2, year: 2000)
        for (year, day, age) in [(2024, 29, 24), (2025, 28, 25), (2100, 28, 100), (2400, 29, 400)] {
            let result = try XCTUnwrap(calculator.nextOccurrence(for: value, from: date(year, 1, 1)))
            XCTAssertEqual(result.date, try date(year, 2, day))
            XCTAssertEqual(result.turningAge, age)
        }
        XCTAssertEqual(calculator.nextOccurrence(for: value, from: try date(2025, 3, 1))?.date, try date(2026, 2, 28))
    }

    func testUnknownYearDoesNotProduceAge() throws {
        let value = BirthdayValue(name: "Anna", day: 29, month: 2)
        XCTAssertNil(calculator.nextOccurrence(for: value, from: try date(2025, 1, 1))?.turningAge)
        XCTAssertNil(calculator.validationMessage(for: value, now: try date(2025, 1, 1)))
    }

    func testValidationRejectsNormalizedAndFutureDates() throws {
        let now = try date(2025, 6, 10)
        for value in [BirthdayValue(name: " ", day: 1, month: 1),
                      BirthdayValue(name: "A", day: 31, month: 4),
                      BirthdayValue(name: "A", day: 29, month: 2, year: 2023),
                      BirthdayValue(name: "A", day: 11, month: 6, year: 2025),
                      BirthdayValue(name: "A", day: 1, month: 13),
                      BirthdayValue(name: "A", day: 0, month: 1),
                      BirthdayValue(name: "A", day: 1, month: 1, year: 0)] {
            XCTAssertNotNil(calculator.validationMessage(for: value, now: now))
        }
    }

    func testTodayIncludesTheWholeDay() throws {
        let reference = try date(2025, 6, 10).addingTimeInterval(23 * 3600)
        let result = calculator.nextOccurrence(for: BirthdayValue(name: "A", day: 10, month: 6), from: reference)
        XCTAssertEqual(result?.daysAway, 0)
        XCTAssertEqual(result?.relativeDescription, "Today")
    }

    func testSortingUsesNextOccurrence() throws {
        let december = BirthdayValue(name: "Z", day: 31, month: 12)
        let january = BirthdayValue(name: "A", day: 1, month: 1)
        let passed = BirthdayValue(name: "B", day: 1, month: 12)
        XCTAssertEqual(calculator.sorted([passed, january, december], from: try date(2025, 12, 30)).map(\.id), [december.id, january.id, passed.id])
    }

    func testMonthGroupsStartWithNextBirthdayAndSeparatePassedDates() throws {
        let passed = BirthdayValue(name: "Passed", day: 1, month: 10)
        let today = BirthdayValue(name: "Today", day: 10, month: 10)
        let upcoming = BirthdayValue(name: "Upcoming", day: 20, month: 10)
        let november = BirthdayValue(name: "November", day: 2, month: 11)
        let january = BirthdayValue(name: "January", day: 1, month: 1)
        let groups = calculator.groupedByNextMonth([passed, november, january, upcoming, today], from: try date(2026, 10, 10))
        XCTAssertEqual(groups.map { $0.map(\.id) }, [[today.id, upcoming.id], [november.id], [january.id], [passed.id]])
    }

    func testDaysAcrossDaylightSavingAndTimeZones() throws {
        for zone in ["Europe/Zurich", "America/New_York", "Pacific/Auckland"] {
            let local = BirthdayCalculator(timeZone: try XCTUnwrap(TimeZone(identifier: zone)))
            let start = try XCTUnwrap(local.date(year: 2025, month: 3, day: 1))
            XCTAssertEqual(local.nextOccurrence(for: BirthdayValue(name: "A", day: 1, month: 4), from: start)?.daysAway, 31)
        }
    }

    @MainActor
    func testPersistenceCRUD() throws {
        let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let value = BirthdayValue(name: " Anna ", day: 29, month: 2)
        let birthday = Birthday(value: value)
        context.insert(birthday)
        try context.save()
        XCTAssertEqual(try context.fetch(FetchDescriptor<Birthday>()).first?.name, "Anna")
        birthday.update(from: BirthdayValue(id: value.id, name: "Anne", day: 10, month: 4, year: 1980))
        try context.save()
        XCTAssertEqual(try context.fetch(FetchDescriptor<Birthday>()).first?.birthYear, 1980)
        context.delete(birthday)
        try context.save()
        XCTAssertTrue(try context.fetch(FetchDescriptor<Birthday>()).isEmpty)
    }

    @MainActor
    func testPersistenceStoresBirthdayPhotoData() throws {
        let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let photo = Data([1, 2, 3, 4])
        let value = BirthdayValue(name: "Photo", day: 4, month: 7)
        let context = container.mainContext
        context.insert(Birthday(value: value, photoData: photo))
        try context.save()

        let stored = try XCTUnwrap(context.fetch(FetchDescriptor<Birthday>()).first)
        XCTAssertEqual(stored.photoData, photo)
        XCTAssertEqual(stored.value, value)
    }
    @MainActor
    func testPersistenceSurvivesReopeningStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = ModelConfiguration(url: directory.appendingPathComponent("birthdays.store"), cloudKitDatabase: .none)
        let value = BirthdayValue(name: "Persistent", day: 29, month: 2, year: 2000)
        do {
            let container = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: configuration)
            container.mainContext.insert(Birthday(value: value))
            try container.mainContext.save()
        }
        let reopened = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: configuration)
        XCTAssertEqual(try reopened.mainContext.fetch(FetchDescriptor<Birthday>()).first?.value, value)
    }

}
