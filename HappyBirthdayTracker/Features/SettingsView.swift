import SwiftUI
import UIKit
import PhotosUI
import UserNotifications
import SwiftData
import UniformTypeIdentifiers

enum SettingsPresentation {
    static func usesFullScreen(for idiom: UIUserInterfaceIdiom) -> Bool { idiom == .pad }
}

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(BackgroundSettings.self) private var backgroundSettings
    let coordinator: ReminderCoordinator
    @State private var showingAdd = false

    @State private var exportDocument: BackupDocument?
    @State private var showingExport = false
    @State private var showingImport = false
    @State private var pendingBackup: BirthdayBackup?
    @State private var preview: BackupPreview?
    @State private var backupMessage: String?
    @State private var backupBusy = false

    private var configuration: ReminderConfiguration { coordinator.settings.configuration }
    private var notificationTime: Binding<Date> {
        Binding {
            return ReminderTimeEditor.date(for: configuration)
        } set: { date in
            let calendar = ReminderTimeEditor.calendar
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
                } header: { Text("Global reminders") } footer: {
                    Text("These defaults apply when neither a group nor a person has custom reminders. Use 0 for the birthday itself; remove all to turn off default reminders.")
                }
                Section {
                    DatePicker("Notification time", selection: notificationTime, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, .gmt)
                        .environment(\.calendar, ReminderTimeEditor.calendar)
                        .accessibilityIdentifier("notificationTime")
                } footer: {
                    Text("Default time for birthdays using global reminders. Uses your device’s time zone. Reopen the app after traveling to update reminders. If a time doesn’t exist during a daylight-saving change, the next valid time is used.")
                }
                Section {
                    NavigationLink("Group reminders") { GroupRemindersView(coordinator: coordinator) }
                        .accessibilityIdentifier("openGroupReminders")
                } footer: {
                    Text("Reminder priority: personal, then group, then global. Only the highest-priority schedule is used.")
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
                backupSection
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
            .accessibilityIdentifier("settingsForm")
            .scrollIndicators(.visible)
            .softBirthdayBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileExporter(isPresented: $showingExport, document: exportDocument, contentType: .json, defaultFilename: "BirthdaySpy Backup") { result in
                if case .failure(let error) = result { backupMessage = error.localizedDescription }
            }
            .fileImporter(isPresented: $showingImport, allowedContentTypes: [.json]) { result in
                backupBusy = true
                Task { @MainActor in
                    defer { backupBusy = false }
                    do {
                        let url = try result.get()
                        let backup = try await Task.detached {
                            let access = url.startAccessingSecurityScopedResource()
                            defer { if access { url.stopAccessingSecurityScopedResource() } }
                            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                            guard size <= BirthdayBackup.maximumBytes else { throw BackupError.invalid("Backup exceeds the 100 MB limit.") }
                            return try BirthdayBackup.decode(Data(contentsOf: url))
                        }.value
                        let existing = try BackupStore.export(context: context)
                        let preferences = try context.fetch(FetchDescriptor<BirthdayCategory>()).map(\.name)
                        preview = await Task.detached { BackupPreview(backup: backup, existing: existing.birthdays, existingGroups: existing.groups ?? [], existingGroupPreferences: preferences) }.value
                        pendingBackup = backup
                    } catch { backupMessage = error.localizedDescription }
                }
            }
            .sheet(isPresented: Binding(get: { pendingBackup != nil }, set: { if !$0 { pendingBackup = nil; preview = nil } })) { importPreview }
            .alert("Backup", isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })) {
                Button("OK") { backupMessage = nil }
            } message: { Text(backupMessage ?? "") }
            .sheet(isPresented: $showingAdd) { addReminderSheet }
        }
    }

    private var backupSection: some View {
        Section {
            if backupBusy { ProgressView("Preparing backup…") }
            Button("Export Backup", systemImage: "square.and.arrow.up") {
                backupBusy = true
                Task { @MainActor in
                    defer { backupBusy = false }
                    do {
                        let backup = try BackupStore.export(context: context)
                        let data = try await Task.detached { try backup.encoded() }.value
                        exportDocument = BackupDocument(data: data)
                        showingExport = true
                    } catch { backupMessage = error.localizedDescription }
                }
            }.disabled(backupBusy).accessibilityIdentifier("exportBackup")
            Button("Import Backup", systemImage: "square.and.arrow.down") { showingImport = true }
                .disabled(backupBusy).accessibilityIdentifier("importBackup")
        } header: { Text("Backup & Restore") } footer: {
            Text("Save birthdays, groups, notes, custom reminders, and photos to a JSON file in Files. Import adds new birthdays and keeps existing entries and photos. Existing group reminder preferences, global defaults, and appearance settings stay as they are. Group schedules are included for new groups. Backups contain personal information and are not encrypted; choose where you store or share them. The app does not upload your data.")
        }
    }

    private var importPreview: some View {
        NavigationStack {
            List {
                if backupBusy { ProgressView("Importing birthdays…") }
                if let preview {
                    Section("Import summary") {
                        Text("\(preview.additions.count) birthdays to add")
                        Text("\(preview.duplicates.count) duplicates to skip")
                        Text("\(preview.groupAdditions.count) groups to add")
                        Text("\(preview.groupReminderAdditions.count) group reminder schedules to add")
                        Text("Existing groups keep their reminder settings. Group reminders are restored for new groups and unused defaults.").font(.footnote)
                        Text("Duplicates have the same ID, or the same name (ignoring case and surrounding spaces), day, month, and birth year. The first entry wins within the file. Existing birthdays and photos are never replaced.")
                            .font(.footnote)
                    }
                    Section("Add birthdays") {
                        ForEach(Array(preview.additions.enumerated()), id: \.offset) { _, entry in
                            Text("\(entry.name) · \(BirthdayCalculator().birthdayDescription(for: entry.value))\(entry.year.map { ", \($0)" } ?? "")")
                        }
                    }
                    Section("Skip duplicates") {
                        ForEach(Array(preview.duplicates.enumerated()), id: \.offset) { _, entry in Text(entry.name) }
                    }
                }
            }
            .interactiveDismissDisabled(backupBusy)
            .navigationTitle("Import Preview")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { pendingBackup = nil; preview = nil }.disabled(backupBusy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        guard let backup = pendingBackup else { return }
                        backupBusy = true
                        Task { @MainActor in
                            defer { backupBusy = false }
                            do {
                                let result = try await BackupStore.restoreAsync(backup, context: context)
                                pendingBackup = nil; preview = nil
                                backupMessage = "Added \(result.additions.count) birthdays, \(result.groupAdditions.count) groups, and \(result.groupReminderAdditions.count) group reminder schedules. Skipped \(result.duplicates.count) duplicates."
                                Task { await coordinator.reconcile() }
                            } catch {
                                pendingBackup = nil; preview = nil
                                backupMessage = "No birthdays were imported. \(error.localizedDescription)"
                            }
                        }
                    }.disabled(backupBusy || preview?.hasChanges != true)
                    .accessibilityIdentifier("confirmImportBackup")
                }
            }
        }
    }

    private var backgroundSection: some View {
        Section {
            NavigationLink {
                BackgroundPickerView()
            } label: {
                HStack(spacing: 12) {
                    BackgroundArtwork(choice: backgroundSettings.selection, customImageData: backgroundSettings.customImageData)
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
        ReminderOffsetSheet(existingOffsets: configuration.offsets) { offset in
            var updated = configuration
            updated.offsets.append(offset)
            coordinator.updateSettings(updated)
        }
    }
}

private struct BackgroundPickerView: View {
    @Environment(BackgroundSettings.self) private var settings
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photo = BirthdayPhotoState()
    @State private var errorMessage: String?

    private var choices: [BackgroundChoice] {
        BackgroundChoice.allCases.filter { $0 != .custom || settings.customImageData != nil }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 16) {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Label(settings.customImageData == nil ? "Add your own photo" : "Replace your photo", systemImage: "photo.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("chooseCustomBackground")
                if photo.isLoading { ProgressView("Loading photo…") }
                Text("Your photo is saved on this device and fills the screen. You can switch back to any background below.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if settings.customImageData != nil {
                    Button("Remove your photo", role: .destructive) {
                        photo.remove()
                        selectedPhoto = nil
                        do { try settings.removeCustomBackground() }
                        catch { errorMessage = "Your photo couldn’t be removed. Please try again." }
                    }
                    .accessibilityIdentifier("removeCustomBackground")
                }
            }
            .padding([.horizontal, .top])
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16)], spacing: 18) {
                ForEach(choices) { choice in
                    Button {
                        photo.remove()
                        selectedPhoto = nil
                        withAnimation(.easeInOut(duration: 0.2)) {
                            settings.select(choice)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            BackgroundArtwork(choice: choice, customImageData: settings.customImageData)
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
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            photo.load {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                return data
            }
        }
        .onChange(of: photo.data) { _, data in
            guard let data else { return }
            do { try settings.saveCustomBackground(data) }
            catch { errorMessage = "That photo couldn’t be saved. Please choose another image." }
            selectedPhoto = nil
            photo.remove()
        }
        .onChange(of: photo.errorMessage) { _, message in
            if let message { errorMessage = message; selectedPhoto = nil }
        }
        .onDisappear { photo.cancel() }
        .alert("Couldn’t update background", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "Please try again.") }
    }
}

private struct GroupReminderTarget: Identifiable {
    let name: String
    let configuration: ReminderConfiguration?
    var id: String { BirthdayGroups.key(name) }
}

private struct GroupRemindersView: View {
    @Query private var groups: [BirthdayCategory]
    @Query private var birthdays: [Birthday]
    let coordinator: ReminderCoordinator
    @State private var editing: GroupReminderTarget?

    var body: some View {
        List {
            Section {
                ForEach(BirthdayGroups.names(in: groups.map(\.name) + birthdays.compactMap(\.groupName)), id: \.self) { name in
                    let configuration = groups.first { $0.key == BirthdayGroups.key(name) }?.reminderConfiguration
                    Button {
                        editing = GroupReminderTarget(name: name, configuration: configuration)
                    } label: {
                        LabeledContent(name, value: configuration.map { $0.offsets.isEmpty ? "Off" : "Custom" } ?? "Global defaults")
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("groupReminders-\(name)")
                }
            } footer: {
                Text("Group reminders replace global defaults for members of that group. A person’s custom reminders always take priority.")
            }
        }
        .softBirthdayBackground()
        .navigationTitle("Group reminders")
        .sheet(item: $editing) { target in
            GroupReminderForm(target: target, globalConfiguration: coordinator.settings.configuration) {
                Task { await coordinator.reconcile() }
            }
        }
    }
}

private struct GroupReminderForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let target: GroupReminderTarget
    let globalConfiguration: ReminderConfiguration
    let onSaved: () -> Void
    @State private var configuration: ReminderConfiguration?
    @State private var error: String?

    init(target: GroupReminderTarget, globalConfiguration: ReminderConfiguration, onSaved: @escaping () -> Void) {
        self.target = target
        self.globalConfiguration = globalConfiguration
        self.onSaved = onSaved
        _configuration = State(initialValue: target.configuration)
    }

    var body: some View {
        NavigationStack {
            ReminderOverrideEditor(configuration: $configuration, defaultConfiguration: globalConfiguration,
                                   groupScope: true, title: target.name + " Reminders")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            do {
                                try BirthdayGroupStore.setReminders(configuration, for: target.name, context: context)
                                try context.save()
                                onSaved()
                                dismiss()
                            } catch {
                                context.rollback()
                                self.error = "Your changes weren’t saved. \(error.localizedDescription)"
                            }
                        }.accessibilityIdentifier("saveGroupReminders")
                    }
                }
                .alert("Couldn’t save group reminders", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                    Button("OK") { error = nil }
                } message: { Text(error ?? "Please try again.") }
        }
    }
}
