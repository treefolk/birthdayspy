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
    }

    func update(_ configuration: ReminderConfiguration) {
        self.configuration = configuration.normalized
        if let data = try? JSONEncoder().encode(self.configuration) { defaults.set(data, forKey: Self.key) }
    }
}
