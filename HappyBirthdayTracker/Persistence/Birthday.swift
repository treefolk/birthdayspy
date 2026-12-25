import Foundation
import SwiftData

@Model
final class Birthday {
    @Attribute(.unique) var id: UUID
    var name: String
    var birthDay: Int
    var birthMonth: Int
    var birthHour: Int?
    var birthMinute: Int?
    var birthYear: Int?
    var note: String?
    var groupName: String?
    // nil inherits group/global reminders; an empty array explicitly disables this birthday's reminders.
    var reminderOffsets: [Int]?
    var reminderHour: Int?
    var reminderMinute: Int?
    @Attribute(.externalStorage) var photoData: Data?

    init(value: BirthdayValue, photoData: Data? = nil) {
        id = value.id
        name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        birthDay = value.day
        birthMonth = value.month
        birthYear = value.year
        birthHour = value.hour
        birthMinute = value.minute
        note = value.note
        groupName = BirthdayGroups.canonical(value.groupName, in: [])
        reminderOffsets = value.reminderConfiguration?.normalized.offsets
        reminderHour = value.reminderConfiguration?.normalized.hour
        reminderMinute = value.reminderConfiguration?.normalized.minute
        self.photoData = photoData
    }

    var reminderConfiguration: ReminderConfiguration? {
        guard let reminderOffsets else { return nil }
        return ReminderConfiguration(offsets: reminderOffsets,
                                     hour: reminderHour ?? ReminderConfiguration.default.hour,
                                     minute: reminderMinute ?? ReminderConfiguration.default.minute).normalized
    }

    var value: BirthdayValue {
        BirthdayValue(id: id, name: name, day: birthDay, month: birthMonth, year: birthYear, hour: birthHour, minute: birthMinute, note: note, reminderConfiguration: reminderConfiguration, groupName: groupName)
    }

    func update(from value: BirthdayValue) {
        name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        birthDay = value.day
        birthMonth = value.month
        birthYear = value.year
        birthHour = value.hour
        birthMinute = value.minute
        note = value.note
        groupName = BirthdayGroups.canonical(value.groupName, in: [])
        reminderOffsets = value.reminderConfiguration?.normalized.offsets
        reminderHour = value.reminderConfiguration?.normalized.hour
        reminderMinute = value.reminderConfiguration?.normalized.minute
    }
}

@Model
final class BirthdayCategory {
    @Attribute(.unique) var key: String
    var name: String
    var reminderOffsets: [Int]?
    var reminderHour: Int?
    var reminderMinute: Int?

    var reminderConfiguration: ReminderConfiguration? {
        get {
            guard let reminderOffsets else { return nil }
            return ReminderConfiguration(offsets: reminderOffsets,
                                         hour: reminderHour ?? ReminderConfiguration.default.hour,
                                         minute: reminderMinute ?? ReminderConfiguration.default.minute).normalized
        }
        set {
            reminderOffsets = newValue?.normalized.offsets
            reminderHour = newValue?.normalized.hour
            reminderMinute = newValue?.normalized.minute
        }
    }

    init(name: String) {
        self.name = BirthdayGroups.trimmed(name)
        key = BirthdayGroups.key(name)
    }
}

@MainActor
enum BirthdayGroupStore {
    /// Keys are normalized group names, matching BirthdayGroups.key.
    static func reminderConfigurations(context: ModelContext) throws -> [String: ReminderConfiguration] {
        let groups = try context.fetch(FetchDescriptor<BirthdayCategory>())
        return Dictionary(uniqueKeysWithValues: groups.compactMap { group in
            group.reminderConfiguration.map { (group.key, $0) }
        })
    }

    static func setReminders(_ configuration: ReminderConfiguration?, for name: String, context: ModelContext) throws {
        guard BirthdayGroups.isValid(name), configuration?.isValid != false else {
            throw BackupError.invalid(L("Choose a valid group and reminder settings."))
        }
        let groups = try context.fetch(FetchDescriptor<BirthdayCategory>())
        if let group = groups.first(where: { $0.key == BirthdayGroups.key(name) }) {
            group.reminderConfiguration = configuration
        } else if let configuration {
            let group = BirthdayCategory(name: BirthdayGroups.canonical(name, in: groups.map(\.name)) ?? name)
            group.reminderConfiguration = configuration
            context.insert(group)
        }
    }

    static func names(context: ModelContext) throws -> [String] {
        let stored = try context.fetch(FetchDescriptor<BirthdayCategory>()).map(\.name)
        let assigned = try context.fetch(FetchDescriptor<Birthday>()).compactMap(\.groupName)
        return BirthdayGroups.names(in: stored + assigned)
    }

    /// Inserts missing custom groups into the caller's transaction, including empty groups.
    static func include(_ names: [String], context: ModelContext) throws {
        let stored = try context.fetch(FetchDescriptor<BirthdayCategory>())
        var keys = Set(BirthdayGroups.defaults.map(BirthdayGroups.key) + stored.map(\.key))
        for name in names {
            guard BirthdayGroups.isValid(name) else { throw BackupError.invalid(L("Enter a group name of 1–60 characters on one line.")) }
            if keys.insert(BirthdayGroups.key(name)).inserted { context.insert(BirthdayCategory(name: name)) }
        }
    }
}
