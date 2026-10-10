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
    let year: Int?
    let photoData: Data?

    var value: BirthdayValue { .init(id: id, name: name, day: day, month: month, year: year) }
    init(_ birthday: Birthday) {
        id = birthday.id; name = birthday.name; day = birthday.birthDay
        month = birthday.birthMonth; year = birthday.birthYear; photoData = birthday.photoData
    }
    init(value: BirthdayValue, photoData: Data? = nil) {
        id = value.id; name = value.name; day = value.day; month = value.month
        year = value.year; self.photoData = photoData
    }
}

struct BirthdayBackup: Codable, Sendable {
    let format: String
    let version: Int
    let birthdays: [BackupEntry]
    init(birthdays: [BackupEntry]) {
        format = "HappyBirthdayTracker"; version = 1; self.birthdays = birthdays
    }

    static let maximumBytes = 100 * 1024 * 1024
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumBytes else { throw BackupError.invalid("Backup exceeds the 100 MB limit.") }
        return data
    }
    static func decode(_ data: Data, now: Date = .now) throws -> BirthdayBackup {
        guard data.count <= maximumBytes else { throw BackupError.invalid("Backup exceeds the 100 MB limit.") }
        let backup: BirthdayBackup
        do { backup = try JSONDecoder().decode(Self.self, from: data) }
        catch { throw BackupError.invalid("Choose a valid Happy Birthday Tracker JSON backup.") }
        try backup.validate(now: now)
        return backup
    }

    func validate(now: Date = .now) throws {
        guard format == "HappyBirthdayTracker", version == 1 else {
            throw BackupError.invalid("This backup format or version isn’t supported.")
        }
        for (index, entry) in birthdays.enumerated() {
            if let message = BirthdayCalculator().validationMessage(for: entry.value, now: now) {
                throw BackupError.invalid("Birthday \(index + 1): \(message)")
            }
            if let photo = entry.photoData, UIImage(data: photo) == nil {
                throw BackupError.invalid("Birthday \(index + 1) contains an unreadable photo.")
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
    init(backup: BirthdayBackup, existing: [BackupEntry]) {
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
        BirthdayBackup(birthdays: try context.fetch(FetchDescriptor<Birthday>()).map(BackupEntry.init))
    }
    static func preview(_ backup: BirthdayBackup, context: ModelContext) throws -> BackupPreview {
        BackupPreview(backup: backup, existing: try export(context: context).birthdays)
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
            for entry in preview.additions { context.insert(Birthday(value: entry.value, photoData: entry.photoData)) }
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
