import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct BackupEntry: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let day: Int
    let month: Int
    let hour: Int?
    let minute: Int?
    let year: Int?
    let photoData: Data?
    let note: String?
    let groupName: String?
    let reminderConfiguration: ReminderConfiguration?

    var value: BirthdayValue { .init(id: id, name: name, day: day, month: month, year: year, hour: hour, minute: minute, note: note, reminderConfiguration: reminderConfiguration, groupName: groupName) }
    init(_ birthday: Birthday) {
        id = birthday.id; name = birthday.name; day = birthday.birthDay
        hour = birthday.birthHour; minute = birthday.birthMinute
        month = birthday.birthMonth; year = birthday.birthYear; photoData = birthday.photoData
        note = birthday.note
        groupName = birthday.groupName
        reminderConfiguration = birthday.reminderConfiguration
    }
    init(value: BirthdayValue, photoData: Data? = nil) {
        id = value.id; name = value.name; day = value.day; month = value.month
        hour = value.hour; minute = value.minute
        year = value.year; self.photoData = photoData
        note = value.note
        groupName = value.groupName
        reminderConfiguration = value.reminderConfiguration
    }
}

struct GroupReminderBackup: Codable, Equatable, Sendable {
    let name: String
    let configuration: ReminderConfiguration
}

struct BirthdayBackup: Codable, Sendable {
    let format: String
    let version: Int
    let birthdays: [BackupEntry]
    let groups: [String]?
    let groupReminders: [GroupReminderBackup]?
    init(birthdays: [BackupEntry], groups: [String] = [], groupReminders: [GroupReminderBackup] = []) {
        format = "HappyBirthdayTracker"; version = 6; self.birthdays = birthdays
        self.groups = groups
        self.groupReminders = groupReminders
    }

    static let maximumBytes = 100 * 1024 * 1024
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumBytes else { throw BackupError.invalid(L("Backup exceeds the 100 MB limit.")) }
        return data
    }
    static func decode(_ data: Data, now: Date = .now) throws -> BirthdayBackup {
        guard data.count <= maximumBytes else { throw BackupError.invalid(L("Backup exceeds the 100 MB limit.")) }
        let backup: BirthdayBackup
        do { backup = try JSONDecoder().decode(Self.self, from: data) }
        catch { throw BackupError.invalid(L("Choose a valid BirthdaySpy JSON backup.")) }
        try backup.validate(now: now)
        return backup
    }

    func validate(now: Date = .now) throws {
        guard format == "HappyBirthdayTracker", (1...6).contains(version) else {
            throw BackupError.invalid(L("This backup format or version isn’t supported."))
        }
        guard (groups ?? []).allSatisfy(BirthdayGroups.isValid) else {
            throw BackupError.invalid(L("This backup contains an invalid group name."))
        }
        var reminderGroups = Set<String>()
        for entry in groupReminders ?? [] {
            guard BirthdayGroups.isValid(entry.name), entry.configuration.isValid,
                  reminderGroups.insert(BirthdayGroups.key(entry.name)).inserted else {
                throw BackupError.invalid(L("This backup contains invalid or duplicate group reminders."))
            }
        }
        for (index, entry) in birthdays.enumerated() {
            if let group = entry.groupName, !BirthdayGroups.isValid(group) {
                throw BackupError.invalid(L("Birthday {0} contains an invalid group name.", String(describing: index + 1)))
            }
            if let message = BirthdayCalculator().validationMessage(for: entry.value, now: now) {
                throw BackupError.invalid(L("Birthday {0}: {1}", String(describing: index + 1), String(describing: message)))
            }
            if let reminders = entry.reminderConfiguration,
               !reminders.isValid {
                throw BackupError.invalid(L("Birthday {0} contains invalid custom reminders.", String(describing: index + 1)))
            }
            if let photo = entry.photoData, UIImage(data: photo) == nil {
                throw BackupError.invalid(L("Birthday {0} contains an unreadable photo.", String(describing: index + 1)))
            }
        }
    }
}

enum BackupError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { switch self { case .invalid(let message): message } }
}

struct BackupPreview: Sendable {
    let additions: [BackupEntry]
    let duplicates: [BackupEntry]
    let groupAdditions: [String]
    let groupReminderAdditions: [GroupReminderBackup]
    var hasChanges: Bool { !additions.isEmpty || !groupAdditions.isEmpty || !groupReminderAdditions.isEmpty }
    init(backup: BirthdayBackup, existing: [BackupEntry], existingGroups: [String] = BirthdayGroups.defaults, existingGroupPreferences: [String] = []) {
        var ids = Set(existing.map(\.id))
        var keys = Set(existing.map(Self.key))
        var additions: [BackupEntry] = [], duplicates: [BackupEntry] = []
        for entry in backup.birthdays {
            let key = Self.key(entry)
            if ids.contains(entry.id) || keys.contains(key) { duplicates.append(entry) }
            else {
                additions.append(entry); ids.insert(entry.id); keys.insert(key)
            }
        }
        self.additions = additions; self.duplicates = duplicates
        let existingKeys = Set((BirthdayGroups.defaults + existingGroups + existing.compactMap(\.groupName)).map(BirthdayGroups.key))
        groupAdditions = BirthdayGroups.names(in: (backup.groups ?? []) + additions.compactMap(\.groupName) + (backup.groupReminders ?? []).map(\.name))
            .filter { !existingKeys.contains(BirthdayGroups.key($0)) }
        // Preserve preferences for stored groups and groups already assigned to local birthdays.
        let protectedGroups = Set((existingGroupPreferences + existing.compactMap(\.groupName)).map(BirthdayGroups.key))
        groupReminderAdditions = (backup.groupReminders ?? []).filter { !protectedGroups.contains(BirthdayGroups.key($0.name)) }
    }
    private static func key(_ entry: BackupEntry) -> String {
        let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return "\(name)|\(entry.month)|\(entry.day)|\(entry.year.map(String.init) ?? "unknown")"
    }
}

@MainActor
enum BackupStore {
    static func export(context: ModelContext) throws -> BirthdayBackup {
        let reminders = try context.fetch(FetchDescriptor<BirthdayCategory>()).compactMap { group in
            group.reminderConfiguration.map { GroupReminderBackup(name: group.name, configuration: $0) }
        }.sorted { BirthdayGroups.key($0.name) < BirthdayGroups.key($1.name) }
        return BirthdayBackup(birthdays: try context.fetch(FetchDescriptor<Birthday>()).map(BackupEntry.init),
                              groups: try BirthdayGroupStore.names(context: context), groupReminders: reminders)
    }
    static func preview(_ backup: BirthdayBackup, context: ModelContext) throws -> BackupPreview {
        let existing = try export(context: context)
        return BackupPreview(backup: backup, existing: existing.birthdays, existingGroups: existing.groups ?? [],
                             existingGroupPreferences: try context.fetch(FetchDescriptor<BirthdayCategory>()).map(\.name))
    }
    /// Rechecks duplicates at confirmation time and saves all additions together.
    static func restore(_ backup: BirthdayBackup, context: ModelContext) throws -> BackupPreview {
        try backup.validate()
        return try save(backup, context: context)
    }
    static func restoreAsync(_ backup: BirthdayBackup, context: ModelContext) async throws -> BackupPreview {
        try await Task.detached { try backup.validate() }.value
        return try save(backup, context: context)
    }
    private static func save(_ backup: BirthdayBackup, context: ModelContext) throws -> BackupPreview {
        let preview = try preview(backup, context: context)
        do {
            try BirthdayGroupStore.include(preview.groupAdditions, context: context)
            for entry in preview.groupReminderAdditions {
                try BirthdayGroupStore.setReminders(entry.configuration, for: entry.name, context: context)
            }
            let groups = try BirthdayGroupStore.names(context: context)
            for entry in preview.additions {
                let birthday = Birthday(value: entry.value, photoData: entry.photoData)
                birthday.groupName = BirthdayGroups.canonical(entry.groupName, in: groups)
                context.insert(birthday)
            }
            try context.save()
        } catch { context.rollback(); throw error }
        return preview
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
