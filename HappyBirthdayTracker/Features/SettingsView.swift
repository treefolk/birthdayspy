import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(BackgroundSettings.self) private var backgroundSettings
    let coordinator: ReminderCoordinator
    @State private var showingAdd = false
    @State private var offsetText = ""

    private var configuration: ReminderConfiguration { coordinator.settings.configuration }
    private var newOffset: Int? {
        guard let value = Int(offsetText), (0...365).contains(value), !configuration.offsets.contains(value) else { return nil }
        return value
    }

    private var notificationTime: Binding<Date> {
        Binding {
            let calendar = BirthdayCalculator().calendar
            return calendar.date(bySettingHour: configuration.hour, minute: configuration.minute, second: 0, of: .now) ?? .now
        } set: { date in
            let calendar = BirthdayCalculator().calendar
            var updated = configuration
            updated.hour = calendar.component(.hour, from: date)
            updated.minute = calendar.component(.minute, from: date)
            coordinator.updateSettings(updated)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                backgroundSection
                permissionSection
                Section {
                    ForEach(ReminderConfiguration.presets, id: \.1) { preset in
                        Button(preset.0) {
                            var updated = configuration
                            if !updated.offsets.contains(preset.1) { updated.offsets.append(preset.1) }
                            coordinator.updateSettings(updated)
                        }
                    }
                    ForEach(configuration.offsets, id: \.self) { offset in
                        HStack {
                            Text(ReminderConfiguration.label(for: offset))
                            Spacer()
                            Button(role: .destructive) {
                                var updated = configuration
                                updated.offsets.removeAll { $0 == offset }
                                coordinator.updateSettings(updated)
                            } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(ReminderConfiguration.label(for: offset))")
                            .accessibilityIdentifier("removeOffset-\(offset)")
                        }
                    }
                    if configuration.offsets.isEmpty { Text("No reminders configured").foregroundStyle(.secondary) }
                    Button("Add Reminder", systemImage: "plus") { showingAdd = true }
                        .accessibilityIdentifier("addReminder")
                } header: { Text("Reminders") } footer: {
                    Text("These reminders apply to everyone. Use 0 days for a reminder on the birthday. Removing all reminders turns scheduling off.")
                }
                Section {
                    DatePicker("Notification time", selection: notificationTime, displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("notificationTime")
                } footer: {
                    Text("Uses your device’s time zone. Reopen the app after traveling to update reminders. If a time doesn’t exist during a daylight-saving change, the next valid time is used.")
                }
                Section("Reminder status") {
                    if coordinator.canDeliver {
                        Text(coordinator.scheduledCount == 0 ? "No upcoming reminders" : "Reminders are on")
                        if let next = coordinator.nextReminder {
                            Text("Next reminder: \(next.formatted(date: .abbreviated, time: .shortened))")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if coordinator.isLimited {
                        Text("Reminder queue is full. Later reminders will be added when you reopen the app.")
                            .accessibilityIdentifier("reminderCapacityWarning")
                        if let last = coordinator.scheduledThrough {
                            Text("Scheduled through: \(last.formatted(date: .abbreviated, time: .shortened))")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text("Open the app occasionally to keep reminders up to date.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let error = coordinator.errorMessage { Text(error).foregroundStyle(.red) }
                    Button("Update reminders") { Task { await coordinator.reconcile() } }
                }
                Section("Privacy") {
                    Text("Your birthdays stay on this device. No account, Contacts access, or internet connection is needed.")
                }
                #if DEBUG
                Section("Developer testing") {
                    Button("Send Test Notification in 10 Seconds") { Task { await coordinator.sendPreview() } }
                        .disabled(!coordinator.canDeliver)
                    if let message = coordinator.previewMessage { Text(message).font(.footnote) }
                }
                #endif
            }
            .scrollIndicators(.visible)
            .softBirthdayBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $showingAdd) { addReminderSheet }
        }
    }

    private var backgroundSection: some View {
        Section {
            NavigationLink {
                BackgroundPickerView()
            } label: {
                HStack(spacing: 12) {
                    BackgroundArtwork(choice: backgroundSettings.selection)
                        .frame(width: 58, height: 42)
                        .clipShape(.rect(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(.secondary.opacity(0.2), lineWidth: 1)
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Background")
                        Text(backgroundSettings.selection.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityIdentifier("chooseBackground")
        } header: {
            Text("Appearance")
        } footer: {
            Text("Your choice is saved on this device and applied throughout the app.")
        }
    }

    private var permissionSection: some View {
        Section("Notifications") {
            switch coordinator.status {
            case .notDetermined:
                Text("Enable reminders to get a little notice before a birthday.")
                Button("Enable Reminders") { Task { await coordinator.enableReminders() } }
                    .disabled(coordinator.isRequestingPermission)
            case .denied:
                Label("Notifications are off", systemImage: "bell.slash")
                Text("Birthday tracking still works. To receive reminders, allow notifications in Settings.")
                Button("Open iOS Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .authorized:
                Label("Notifications allowed", systemImage: "bell.badge")
                Text("Delivery can be affected by Focus, notification settings, or Scheduled Summary.").font(.footnote)
            case .provisional, .ephemeral:
                Label("Quiet or temporary access", systemImage: "bell")
            @unknown default:
                Text("Check notification access in iOS Settings.")
            }
        }
    }

    private var addReminderSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Days before birthday", text: $offsetText)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("reminderDays")
                } footer: { Text("Enter a unique number from 0 to 365. Use 0 for the birthday itself.") }
            }
            .softBirthdayBackground()
            .navigationTitle("Add Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showingAdd = false; offsetText = "" } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let newOffset else { return }
                        var updated = configuration
                        updated.offsets.append(newOffset)
                        coordinator.updateSettings(updated)
                        offsetText = ""
                        showingAdd = false
                    }.disabled(newOffset == nil).accessibilityIdentifier("saveReminder")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct BackgroundPickerView: View {
    @Environment(BackgroundSettings.self) private var settings

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16)], spacing: 18) {
                ForEach(BackgroundChoice.allCases) { choice in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            settings.select(choice)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            BackgroundArtwork(choice: choice)
                                .frame(height: 190)
                                .clipShape(.rect(cornerRadius: 18))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 18)
                                        .stroke(
                                            settings.selection == choice ? Color.accentColor : .secondary.opacity(0.25),
                                            lineWidth: settings.selection == choice ? 4 : 1
                                        )
                                }
                                .overlay(alignment: .topTrailing) {
                                    if settings.selection == choice {
                                        Image(systemName: "checkmark.circle.fill")
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, Color.accentColor)
                                            .font(.title2)
                                            .padding(10)
                                            .accessibilityHidden(true)
                                    }
                                }
                            Text(choice.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.title)
                    .accessibilityValue(settings.selection == choice ? "Selected" : "")
                    .accessibilityIdentifier("background-\(choice.rawValue)")
                }
            }
            .padding()
        }
        .scrollDisabled(false)
        .scrollBounceBehavior(.always)
        .contentMargins(.bottom, 24, for: .scrollContent)
        .accessibilityIdentifier("backgroundGallery")
        .softBirthdayBackground()
        .navigationTitle("Background")
        .navigationBarTitleDisplayMode(.inline)
    }
}
