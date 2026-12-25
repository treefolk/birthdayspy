import Foundation
import SwiftData
import UserNotifications
import Observation

@MainActor @Observable
final class ReminderCoordinator {
    let settings: ReminderSettings
    private let context: ModelContext
    private let client: any NotificationClient
    private let disabled: Bool
    private var running = false
    private var needsReconciliation = false
    private(set) var status: UNAuthorizationStatus = .notDetermined
    private(set) var scheduledCount = 0
    private(set) var nextReminder: Date?
    private(set) var scheduledThrough: Date?
    private(set) var isLimited = false
    private(set) var errorMessage: String?
    private(set) var isRequestingPermission = false
    #if DEBUG
    private(set) var previewMessage: String?
    #endif

    init(context: ModelContext, settings: ReminderSettings, client: any NotificationClient = SystemNotificationClient(), disabled: Bool = false) {
        self.context = context
        self.settings = settings
        self.client = client
        self.disabled = disabled
    }

    var canDeliver: Bool { [.authorized, .provisional, .ephemeral].contains(status) }

    /// Serializes replacement of pending requests. Changes during an await trigger a fresh pass.
    func reconcile() async {
        guard !disabled else { return }
        needsReconciliation = true
        guard !running else { return }
        running = true
        defer { running = false }
        while needsReconciliation {
            needsReconciliation = false
            do {
                status = await client.authorizationStatus()
                let birthdays = try context.fetch(FetchDescriptor<Birthday>()).map(\.value)
                let groupConfigurations = try BirthdayGroupStore.reminderConfigurations(context: context)
                let plan = try await NotificationService(client: client).reconcile(
                    birthdays: birthdays, configuration: settings.configuration, now: .now, groupConfigurations: groupConfigurations)
                scheduledCount = plan.reminders.count
                nextReminder = plan.reminders.first?.fireDate
                scheduledThrough = plan.reminders.last?.fireDate
                isLimited = plan.isLimited
                errorMessage = nil
            } catch {
                let pending = await client.pendingReminders().sorted { $0.fireDate < $1.fireDate }
                scheduledCount = pending.count
                nextReminder = pending.first?.fireDate
                isLimited = false
                scheduledThrough = pending.last?.fireDate
                errorMessage = L("Couldn’t update reminders. Your birthdays are saved. Please retry. {0}", String(describing: error.localizedDescription))
            }
        }
    }

    func updateSettings(_ configuration: ReminderConfiguration) {
        settings.update(configuration)
        Task { await reconcile() }
    }

    func enableReminders() async {
        guard !disabled, !isRequestingPermission else { return }
        isRequestingPermission = true
        defer { isRequestingPermission = false }
        do {
            status = await client.authorizationStatus()
            if status == .notDetermined { _ = try await client.requestPermission() }
            await reconcile()
        } catch { errorMessage = L("Couldn’t request notification access. {0}", String(describing: error.localizedDescription)) }
    }

    #if DEBUG
    func sendPreview() async {
        guard !disabled, let system = client as? SystemNotificationClient else { return }
        do {
            status = await client.authorizationStatus()
            guard canDeliver else { previewMessage = L("Enable reminders first."); return }
            try await system.sendPreview()
            previewMessage = L("Scheduled for 10 seconds from now. Put the app in the background to see the notification.")
        } catch { previewMessage = L("Preview failed: {0}", String(describing: error.localizedDescription)) }
    }
    #endif
}
