import Foundation

struct ReminderConfiguration: Codable, Equatable, Sendable {
    var offsets: [Int]
    var hour: Int
    var minute: Int

    static let `default` = ReminderConfiguration(offsets: [1, 0], hour: 9, minute: 0)

    var isValid: Bool {
        (0...23).contains(hour) && (0...59).contains(minute)
            && offsets.allSatisfy { (0...365).contains($0) } && Set(offsets).count == offsets.count
    }

    /// An empty custom schedule is explicitly off, so only nil falls back.
    static func resolved(person: ReminderConfiguration?, group: ReminderConfiguration?, global: ReminderConfiguration) -> ReminderConfiguration {
        (person ?? group ?? global).normalized
    }

    var normalized: ReminderConfiguration {
        ReminderConfiguration(offsets: Array(Set(offsets.filter { (0...365).contains($0) })).sorted(by: >),
                              hour: min(23, max(0, hour)), minute: min(59, max(0, minute)))
    }

    static func label(for offset: Int) -> String {
        switch offset {
        case 0: L("On the birthday")
        case 1: L("1 day before")
        default: L("{0} days before", String(describing: offset))
        }
    }

    static var presets: [(String, Int)] { [(L("On the day"), 0), (L("1 day before"), 1)] }
}

struct PlannedReminder: Equatable, Identifiable, Sendable {
    let id: String
    let birthdayID: UUID
    let fireDate: Date
    let title: String
    let body: String
}

struct ReminderPlan {
    let reminders: [PlannedReminder]
    let isLimited: Bool
}

struct ReminderPlanner {
    static let identifierPrefix = "birthday."
    static let pendingLimit = 60 // Leave space below the system limit, including a DEBUG preview.
    let calculator: BirthdayCalculator

    init(timeZone: TimeZone = .current) { calculator = BirthdayCalculator(timeZone: timeZone) }

    func fireDate(birthday: Date, offset: Int, configuration: ReminderConfiguration) -> Date? {
        let calendar = calculator.calendar
        guard let day = calendar.date(byAdding: .day, value: -offset, to: birthday) else { return nil }
        // Missing spring-forward times use the next valid time; fall-back uses the first occurrence.
        return calendar.date(bySettingHour: configuration.hour, minute: configuration.minute, second: 0,
                             of: day, matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
    }

    func plan(birthdays: [BirthdayValue], configuration: ReminderConfiguration, now: Date, groupConfigurations: [String: ReminderConfiguration] = [:]) -> ReminderPlan {
        let year = calculator.calendar.component(.year, from: now)
        var nearest: [PlannedReminder] = []
        var candidateCount = 0
        // Three upcoming birthday years cover a year-boundary offset and replenish annual reminders.
        // Keep memory bounded while considering every person and offset fairly.
        for birthday in birthdays {
            let group = birthday.groupName.flatMap { groupConfigurations[BirthdayGroups.key($0)] }
            let settings = ReminderConfiguration.resolved(person: birthday.reminderConfiguration, group: group, global: configuration)
            guard calculator.validationMessage(for: birthday, now: now) == nil else { continue }
            for occurrenceYear in year...(year + 2) {
                guard let occurrence = calculator.observedDate(for: birthday, in: occurrenceYear) else { continue }
                for offset in settings.offsets {
                    guard let fire = fireDate(birthday: occurrence, offset: offset, configuration: settings), fire > now else { continue }
                    let when: String
                    switch offset {
                    case 0: when = L("today")
                    case 1: when = L("tomorrow")
                    default: when = L("in {0} days", String(describing: offset))
                    }
                    var body = L("{0}’s birthday is {1}.", String(describing: birthday.name), String(describing: when))
                    if let birthYear = birthday.year { body += L(" Turns {0}.", String(describing: occurrenceYear - birthYear)) }
                    let reminder = PlannedReminder(
                        id: "\(Self.identifierPrefix)\(birthday.id.uuidString).\(occurrenceYear).\(offset)",
                        birthdayID: birthday.id, fireDate: fire, title: L("Birthday reminder"), body: body)
                    candidateCount += 1
                    nearest.append(reminder)
                    nearest.sort { $0.fireDate == $1.fireDate ? $0.id < $1.id : $0.fireDate < $1.fireDate }
                    if nearest.count > Self.pendingLimit { nearest.removeLast() }
                }
            }
        }
        return ReminderPlan(reminders: nearest, isLimited: candidateCount > nearest.count)
    }
}
