import Foundation

struct BirthdayValue: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let day: Int
    let month: Int
    let year: Int?

    init(id: UUID = UUID(), name: String, day: Int, month: Int, year: Int? = nil) {
        self.id = id
        self.name = name
        self.day = day
        self.month = month
        self.year = year
    }
}

struct BirthdayOccurrence: Equatable {
    let date: Date
    let daysAway: Int
    let turningAge: Int?

    var relativeDescription: String {
        switch daysAway {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        case ..<0: "\(-daysAway) days ago"
        default: "In \(daysAway) days"
        }
    }
}

/// Birthdays are Gregorian month/day values, independent of the user's display calendar.
struct BirthdayCalculator {
    let calendar: Calendar

    init(timeZone: TimeZone = .current, locale: Locale = .current) {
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
            return "Enter a name."
        }
        // 2000 permits February 29 when no birth year is known.
        guard let birthDate = date(year: value.year ?? 2000, month: value.month, day: value.day) else {
            return "Choose a valid birthday."
        }
        if value.year != nil && birthDate > calendar.startOfDay(for: now) {
            return "A birth date cannot be in the future."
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

    /// Most recent celebration strictly before today, using the same leap-day policy.
    func previousOccurrence(for value: BirthdayValue, from reference: Date) -> BirthdayOccurrence? {
        let today = calendar.startOfDay(for: reference)
        let thisYear = calendar.component(.year, from: today)
        guard var previous = observedDate(for: value, in: thisYear) else { return nil }
        if previous >= today {
            guard let earlier = observedDate(for: value, in: thisYear - 1) else { return nil }
            previous = earlier
        }
        let age = value.year.map { calendar.component(.year, from: previous) - $0 }
        guard age.map({ $0 >= 0 }) ?? true else { return nil }
        return BirthdayOccurrence(
            date: previous,
            daysAway: calendar.dateComponents([.day], from: today, to: previous).day ?? 0,
            turningAge: age
        )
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
