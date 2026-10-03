import Foundation
import UserNotifications

/// A small boundary makes replacement/cancellation testable without prompting for permission.
@MainActor
protocol NotificationClient {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestPermission() async throws -> Bool
    func pendingIdentifiers() async -> [String]
    func removePending(_ identifiers: [String])
    func removeDelivered(_ identifiers: [String])
    func deliveredIdentifiers() async -> [String]
    func add(_ reminder: PlannedReminder) async throws
}

@MainActor
final class SystemNotificationClient: NotificationClient {
    private let center = UNUserNotificationCenter.current()
    func authorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            center.getNotificationSettings { continuation.resume(returning: $0.authorizationStatus) }
        }
    }
    func requestPermission() async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: granted) }
            }
        }
    }
    func pendingIdentifiers() async -> [String] {
        await withCheckedContinuation { continuation in
            center.getPendingNotificationRequests { continuation.resume(returning: $0.map(\.identifier)) }
        }
    }
    func deliveredIdentifiers() async -> [String] {
        await withCheckedContinuation { continuation in
            center.getDeliveredNotifications { continuation.resume(returning: $0.map { $0.request.identifier }) }
        }
    }
    func removePending(_ identifiers: [String]) { center.removePendingNotificationRequests(withIdentifiers: identifiers) }
    func removeDelivered(_ identifiers: [String]) { center.removeDeliveredNotifications(withIdentifiers: identifiers) }
    func add(_ reminder: PlannedReminder) async throws {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        // UTC components preserve the planner's exact DST choice. Foreground/time-zone changes rebuild the queue.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
        components.calendar = calendar
        components.timeZone = .gmt
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try await submit(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
    }

    // Map callback results to Sendable values before resuming across isolation boundaries.
    private func submit(_ request: UNNotificationRequest) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            center.add(request) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            }
        }
    }

    #if DEBUG
    func sendPreview() async throws {
        let content = UNMutableNotificationContent()
        content.title = "Birthday reminder"
        content.body = "Anna’s birthday is tomorrow. Turns 42."
        content.sound = .default
        try await submit(UNNotificationRequest(identifier: "debug.birthday-preview", content: content,
                                                   trigger: UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)))
    }
    #endif
}

@MainActor
struct NotificationService {
    let client: any NotificationClient

    func reconcile(birthdays: [BirthdayValue], configuration: ReminderConfiguration, now: Date,
                   timeZone: TimeZone = .current) async throws -> ReminderPlan {
        let existing = await client.pendingIdentifiers()
        client.removePending(existing.filter { $0.hasPrefix(ReminderPlanner.identifierPrefix) })
        let delivered = await client.deliveredIdentifiers()
        let validIDs = Set(birthdays.map { $0.id.uuidString })
        client.removeDelivered(delivered.filter { identifier in
            guard identifier.hasPrefix(ReminderPlanner.identifierPrefix) else { return false }
            return !validIDs.contains(identifier.components(separatedBy: ".").dropFirst().first ?? "")
        })
        let status = await client.authorizationStatus()
        guard [.authorized, .provisional, .ephemeral].contains(status) else {
            return ReminderPlan(reminders: [], isLimited: false)
        }
        let plan = ReminderPlanner(timeZone: timeZone).plan(birthdays: birthdays, configuration: configuration, now: now)
        for reminder in plan.reminders { try await client.add(reminder) }
        return plan
    }
}
