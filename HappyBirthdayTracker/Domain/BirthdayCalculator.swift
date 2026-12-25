import Foundation

struct BirthdayValue: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let day: Int
    let month: Int
    let year: Int?
    let hour: Int?
    let minute: Int?
    let note: String?
    let groupName: String?
    let reminderConfiguration: ReminderConfiguration?

    init(id: UUID = UUID(), name: String, day: Int, month: Int, year: Int? = nil, hour: Int? = nil, minute: Int? = nil, note: String? = nil, reminderConfiguration: ReminderConfiguration? = nil, groupName: String? = nil) {
        self.id = id
        self.name = name
        self.day = day
        self.month = month
        self.year = year
        self.hour = hour
        self.minute = minute
        self.note = note
        self.groupName = groupName
        self.reminderConfiguration = reminderConfiguration
    }
}

struct BirthdayOccurrence: Equatable {
    let date: Date
    let daysAway: Int
    let turningAge: Int?

    var relativeDescription: String {
        switch daysAway {
        case 0: L("Today")
        case 1: L("Tomorrow")
        default: L("In {0} days", String(describing: daysAway))
        }
    }
}

/// Birthdays are Gregorian month/day values, independent of the user's display calendar.
struct BirthdayCalculator {
    let calendar: Calendar

    init(timeZone: TimeZone = .current, locale: Locale = AppLanguage.current.locale) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        self.calendar = calendar
    }

    func date(year: Int, month: Int, day: Int) -> Date? {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              calendar.component(.year, from: date) == year,
              calendar.component(.month, from: date) == month,
              calendar.component(.day, from: date) == day else { return nil }
        return date
    }

    func validationMessage(for value: BirthdayValue, now: Date) -> String? {
        if value.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return L("Enter a name.")
        }
        if (value.hour == nil) != (value.minute == nil) {
            return L("Choose both a birth hour and minute, or leave birth time off.")
        }
        if let hour = value.hour, !(0...23).contains(hour) { return L("Choose a valid birth hour.") }
        if let minute = value.minute, !(0...59).contains(minute) { return L("Choose a valid birth minute.") }
        // 2000 permits February 29 when no birth year is known.
        guard let birthDate = date(year: value.year ?? 2000, month: value.month, day: value.day) else {
            return L("Choose a valid birthday.")
        }
        if value.year != nil && birthDate > calendar.startOfDay(for: now) {
            return L("A birth date cannot be in the future.")
        }
        return nil
    }

    /// The isolated leap-day policy: observe February 29 on February 28 in common years.
    func observedDate(for value: BirthdayValue, in year: Int) -> Date? {
        if value.month == 2 && value.day == 29 {
            return date(year: year, month: 2, day: 29) ?? date(year: year, month: 2, day: 28)
        }
        return date(year: year, month: value.month, day: value.day)
    }

    func nextOccurrence(for value: BirthdayValue, from reference: Date) -> BirthdayOccurrence? {
        let today = calendar.startOfDay(for: reference)
        let thisYear = calendar.component(.year, from: today)
        guard var next = observedDate(for: value, in: thisYear) else { return nil }
        if next < today {
            guard let following = observedDate(for: value, in: thisYear + 1) else { return nil }
            next = following
        }
        let days = calendar.dateComponents([.day], from: today, to: next).day ?? 0
        let age = value.year.map { calendar.component(.year, from: next) - $0 }
        return BirthdayOccurrence(date: next, daysAway: days, turningAge: age)
    }

    func sorted(_ values: [BirthdayValue], from reference: Date) -> [BirthdayValue] {
        values.sorted { lhs, rhs in
            let left = nextOccurrence(for: lhs, from: reference)?.date ?? .distantFuture
            let right = nextOccurrence(for: rhs, from: reference)?.date ?? .distantFuture
            if left != right { return left < right }
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : comparison == .orderedAscending
        }
    }

    /// Keep upcoming and already-passed birthdays in separate years of the same month.
    func groupedByNextMonth(_ values: [BirthdayValue], from reference: Date) -> [[BirthdayValue]] {
        var groups: [[BirthdayValue]] = []
        var previousMonth: Date?
        for value in sorted(values, from: reference) {
            guard let occurrence = nextOccurrence(for: value, from: reference),
                  let month = calendar.dateInterval(of: .month, for: occurrence.date)?.start else { continue }
            if month != previousMonth {
                groups.append([])
                previousMonth = month
            }
            groups[groups.count - 1].append(value)
        }
        return groups
    }

    func birthTimeDescription(for value: BirthdayValue) -> String? {
        guard let hour = value.hour, let minute = value.minute,
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return String(format: "%02d:%02d", hour, minute)
    }

    func birthdayDescription(for value: BirthdayValue, abbreviated: Bool = false) -> String {
        guard let date = date(year: 2000, month: value.month, day: value.day) else { return "" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(abbreviated ? "MMMd" : "MMMMd")
        return formatter.string(from: date)
    }
}

/// Names are portable across backups; Family and Friends are always available.
enum BirthdayGroups {
    static let defaults = ["Family", "Friends"]

    static func displayName(_ name: String) -> String {
        defaults.contains(name) ? L(name) : name
    }

    static func trimmed(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func key(_ name: String) -> String {
        trimmed(name).folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
    static func isValid(_ name: String) -> Bool {
        let value = trimmed(name)
        return !value.isEmpty && value.count <= 60 && !value.contains(where: { $0.isNewline })
    }
    static func names(in names: [String]) -> [String] {
        var result = defaults
        var keys = Set(defaults.map(key))
        for name in names where isValid(name) {
            if keys.insert(key(name)).inserted { result.append(trimmed(name)) }
        }
        return defaults + result.dropFirst(defaults.count).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    static func canonical(_ name: String?, in names: [String]) -> String? {
        guard let name, isValid(name) else { return nil }
        return Self.names(in: names).first { key($0) == key(name) } ?? trimmed(name)
    }
    /// nil shows everyone; the empty string shows birthdays without a group.
    static func matches(_ group: String?, filter: String?) -> Bool {
        guard let filter else { return true }
        if filter.isEmpty { return group == nil }
        return group.map { key($0) == key(filter) } ?? false
    }
}
