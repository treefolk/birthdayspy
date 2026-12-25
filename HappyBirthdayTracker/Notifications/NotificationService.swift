import Foundation
import UserNotifications

/// A small boundary makes replacement/cancellation testable without prompting for permission.
@MainActor
protocol NotificationClient {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestPermission() async throws -> Bool
    func pendingReminders() async -> [PlannedReminder]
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
    func pendingReminders() async -> [PlannedReminder] {
        await withCheckedContinuation { continuation in
            center.getPendingNotificationRequests { requests in
                continuation.resume(returning: requests.compactMap { request in
                    guard request.identifier.hasPrefix(ReminderPlanner.identifierPrefix),
                          let uuid = request.identifier.split(separator: ".").dropFirst().first.flatMap({ UUID(uuidString: String($0)) }),
                          let trigger = request.trigger as? UNCalendarNotificationTrigger,
                          let fireDate = trigger.nextTriggerDate() else { return nil }
                    return PlannedReminder(id: request.identifier, birthdayID: uuid, fireDate: fireDate,
                                           title: request.content.title, body: request.content.body)
                })
            }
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
        content.title = L("Birthday reminder")
        content.body = L("Anna’s birthday is tomorrow. Turns 42.")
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
                   timeZone: TimeZone = .current, groupConfigurations: [String: ReminderConfiguration] = [:]) async throws -> ReminderPlan {
        let existing = await client.pendingReminders()
        let status = await client.authorizationStatus()
        let plan = [.authorized, .provisional, .ephemeral].contains(status)
            ? ReminderPlanner(timeZone: timeZone).plan(birthdays: birthdays, configuration: configuration, now: now, groupConfigurations: groupConfigurations)
            : ReminderPlan(reminders: [], isLimited: false)
        let desiredIDs = Set(plan.reminders.map(\.id))
        // Remove obsolete requests first to stay within the notification budget.
        // Keep unchanged requests, and replace changed requests using the same identifier.
        client.removePending(existing.filter { !desiredIDs.contains($0.id) }.map(\.id))
        let delivered = await client.deliveredIdentifiers()
        client.removeDelivered(delivered.filter { $0.hasPrefix(ReminderPlanner.identifierPrefix) })
        let byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        for reminder in plan.reminders where byID[reminder.id] != reminder {
            try await client.add(reminder)
        }
        return plan
    }
}
