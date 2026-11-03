import Foundation
import Observation

@MainActor @Observable
final class ReminderSettings {
    private let defaults: UserDefaults
    private static let key = "reminderConfiguration.v1"
    private(set) var configuration: ReminderConfiguration

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(ReminderConfiguration.self, from: data) {
            configuration = decoded.normalized
        } else { configuration = .default }
        let migrationKey = "reminderDefaults.onDayAndDayBefore.v1"
        if !defaults.bool(forKey: migrationKey) {
            let hadTwentyDayReminder = configuration.offsets.contains(20)
            configuration.offsets.removeAll { $0 == 20 }
            if configuration.offsets == [7, 1] || (hadTwentyDayReminder && configuration.offsets.isEmpty) {
                configuration.offsets = ReminderConfiguration.default.offsets
            }
            update(configuration)
            defaults.set(true, forKey: migrationKey)
        }
    }

    func update(_ configuration: ReminderConfiguration) {
        self.configuration = configuration.normalized
        if let data = try? JSONEncoder().encode(self.configuration) { defaults.set(data, forKey: Self.key) }
    }
}

/// A UTC reference date keeps every selectable clock time available, including on DST days.
enum ReminderTimeEditor {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }
    static func date(for configuration: ReminderConfiguration) -> Date {
        calendar.date(from: DateComponents(year: 2000, month: 1, day: 1,
                                           hour: configuration.hour, minute: configuration.minute))!
    }
}
