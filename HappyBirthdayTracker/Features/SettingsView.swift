import SwiftUI
import UIKit
import PhotosUI
import UserNotifications
import SwiftData
import UniformTypeIdentifiers

enum BirthdaySpyLinks {
    static let email = URL(string: "mailto:birthdayspy.support@gmail.com")!
    static func privacy(_ language: AppLanguage) -> URL {
        URL(string: "https://treefolk.github.io/birthdayspy/privacy/" + (language == .ukrainian ? "uk/" : ""))!
    }
    static func support(_ language: AppLanguage) -> URL {
        URL(string: "https://treefolk.github.io/birthdayspy/support/" + (language == .ukrainian ? "uk/" : ""))!
    }
}

enum SettingsPresentation {
    static func usesFullScreen(for idiom: UIUserInterfaceIdiom) -> Bool { idiom == .pad }
}

enum BackupExportHistory {
    static let key = "lastSuccessfulBackupExport"

    static func record(_ result: Result<URL, Error>, at date: Date = .now, in defaults: UserDefaults = .standard) {
        guard case .success = result else { return }
        defaults.set(date.timeIntervalSince1970, forKey: key)
    }
}

struct SettingsView: View {
    @AppStorage(BackupExportHistory.key) private var lastExport: Double?
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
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
                Section(L("Language")) {
                    Picker(L("Language"), selection: $appLanguage) {
                        ForEach(AppLanguage.allCases, id: \.rawValue) { language in
                            Text(language.title).tag(language.rawValue)
                        }
                    }
                    .accessibilityIdentifier("appLanguagePicker")
                }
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
                            .accessibilityLabel(L("Remove {0}", String(describing: ReminderConfiguration.label(for: offset))))
                            .accessibilityIdentifier("removeOffset-\(offset)")
                        }
                    }
                    if configuration.offsets.isEmpty { Text(L("No reminders configured")).foregroundStyle(.secondary) }
                    Button(L("Add Reminder"), systemImage: "plus") { showingAdd = true }
                        .accessibilityIdentifier("addReminder")
                } header: { Text(L("Global reminders")) } footer: {
                    Text(L("These defaults apply when neither a group nor a person has custom reminders. Use 0 for the birthday itself; remove all to turn off default reminders."))
                }
                Section {
                    DatePicker(L("Notification time"), selection: notificationTime, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, .gmt)
                        .environment(\.calendar, ReminderTimeEditor.calendar)
                        .accessibilityIdentifier("notificationTime")
                } footer: {
                    Text(L("Default time for birthdays using global reminders. Uses your device’s time zone. Reopen the app after traveling to update reminders. If a time doesn’t exist during a daylight-saving change, the next valid time is used."))
                }
                Section {
                    NavigationLink(L("Group reminders")) { GroupRemindersView(coordinator: coordinator) }
                        .accessibilityIdentifier("openGroupReminders")
                } footer: {
                    Text(L("Reminder priority: personal, then group, then global. Only the highest-priority schedule is used."))
                }
                Section(L("Reminder status")) {
                    if coordinator.canDeliver {
                        Text(coordinator.scheduledCount == 0 ? L("No upcoming reminders") : L("Reminders are on"))
                        if let next = coordinator.nextReminder {
                            Text(L("Next reminder: {0}", String(describing: next.formatted(.dateTime.locale(AppLanguage.current.locale)))))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if coordinator.isLimited {
                        Text(L("Reminder queue is full. Later reminders will be added when you reopen the app."))
                            .accessibilityIdentifier("reminderCapacityWarning")
                        if let last = coordinator.scheduledThrough {
                            Text(L("Scheduled through: {0}", String(describing: last.formatted(.dateTime.locale(AppLanguage.current.locale)))))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(L("Open the app occasionally to keep reminders up to date."))
                        .font(.footnote).foregroundStyle(.secondary)
                    if let error = coordinator.errorMessage { Text(error).foregroundStyle(.red) }
                    Button(L("Update reminders")) { Task { await coordinator.reconcile() } }
                }
                backupSection
                Section {
                    let language = AppLanguage(rawValue: appLanguage) ?? .english
                    Link(destination: BirthdaySpyLinks.privacy(language)) {
                        Label(L("Privacy Policy"), systemImage: "hand.raised")
                    }
                    Link(destination: BirthdaySpyLinks.support(language)) {
                        Label(L("Help & FAQ"), systemImage: "questionmark.circle")
                    }
                    Link(destination: BirthdaySpyLinks.email) {
                        Label {
                            VStack(alignment: .leading) {
                                Text(L("Contact Support"))
                                Text(verbatim: "birthdayspy.support@gmail.com")
                                    .font(.footnote).textSelection(.enabled)
                            }
                        } icon: { Image(systemName: "envelope") }
                    }
                } header: { Text(L("Privacy & Support")) } footer: {
                    Text(L("Your birthdays stay on this device. No account, Contacts access, or internet connection is needed."))
                }
                #if DEBUG
                Section(L("Developer testing")) {
                    Button(L("Send Test Notification in 10 Seconds")) { Task { await coordinator.sendPreview() } }
                        .disabled(!coordinator.canDeliver)
                    if let message = coordinator.previewMessage { Text(message).font(.footnote) }
                }
                #endif
            }
            .accessibilityIdentifier("settingsForm")
            .scrollIndicators(.visible)
            .onChange(of: appLanguage) { _, _ in
                Task { await coordinator.reconcile() }
            }
            .softBirthdayBackground()
            .navigationTitle(L("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
            .fileExporter(isPresented: $showingExport, document: exportDocument, contentType: .json, defaultFilename: L("BirthdaySpy Backup")) { result in
                BackupExportHistory.record(result)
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
                            guard size <= BirthdayBackup.maximumBytes else { throw BackupError.invalid(L("Backup exceeds the 100 MB limit.")) }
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
            .alert(L("Backup"), isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })) {
                Button(L("OK")) { backupMessage = nil }
            } message: { Text(backupMessage ?? "") }
            .sheet(isPresented: $showingAdd) { addReminderSheet }
        }
    }

    private var backupSection: some View {
        Section {
            if backupBusy { ProgressView(L("Preparing backup…")) }
            Button {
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
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("Export Backup"))
                        if let lastExport {
                            let date = Date(timeIntervalSince1970: lastExport)
                            Text(L("Last export: {0}", date.formatted(.dateTime.day().month().year().locale(AppLanguage.current.locale))))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: "square.and.arrow.up")
                }
            }.disabled(backupBusy).accessibilityIdentifier("exportBackup")
            Button(L("Import Backup"), systemImage: "square.and.arrow.down") { showingImport = true }
                .disabled(backupBusy).accessibilityIdentifier("importBackup")
        } header: { Text(L("Backup & Restore")) } footer: {
            Text(L("Save birthdays, groups, notes, custom reminders, and photos to a JSON file in Files. Import adds new birthdays and keeps existing entries and photos. Existing group reminder preferences, global defaults, and appearance settings stay as they are. Group schedules are included for new groups. Backups contain personal information and are not encrypted; choose where you store or share them. The app does not upload your data."))
        }
    }

    private var importPreview: some View {
        NavigationStack {
            List {
                if backupBusy { ProgressView(L("Importing birthdays…")) }
                if let preview {
                    Section(L("Import summary")) {
                        Text(L("{0} birthdays to add", String(describing: preview.additions.count)))
                        Text(L("{0} duplicates to skip", String(describing: preview.duplicates.count)))
                        Text(L("{0} groups to add", String(describing: preview.groupAdditions.count)))
                        Text(L("{0} group reminder schedules to add", String(describing: preview.groupReminderAdditions.count)))
                        Text(L("Existing groups keep their reminder settings. Group reminders are restored for new groups and unused defaults.")).font(.footnote)
                        Text(L("Duplicates have the same ID, or the same name (ignoring case and surrounding spaces), day, month, and birth year. The first entry wins within the file. Existing birthdays and photos are never replaced."))
                            .font(.footnote)
                    }
                    Section(L("Add birthdays")) {
                        ForEach(Array(preview.additions.enumerated()), id: \.offset) { _, entry in
                            Text("\(entry.name) · \(BirthdayCalculator().birthdayDescription(for: entry.value))\(entry.year.map { ", \($0)" } ?? "")")
                        }
                    }
                    Section(L("Skip duplicates")) {
                        ForEach(Array(preview.duplicates.enumerated()), id: \.offset) { _, entry in Text(entry.name) }
                    }
                }
            }
            .interactiveDismissDisabled(backupBusy)
            .navigationTitle(L("Import Preview"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { pendingBackup = nil; preview = nil }.disabled(backupBusy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Import")) {
                        guard let backup = pendingBackup else { return }
                        backupBusy = true
                        Task { @MainActor in
                            defer { backupBusy = false }
                            do {
                                let result = try await BackupStore.restoreAsync(backup, context: context)
                                pendingBackup = nil; preview = nil
                                backupMessage = L("Added {0} birthdays, {1} groups, and {2} group reminder schedules. Skipped {3} duplicates.", String(describing: result.additions.count), String(describing: result.groupAdditions.count), String(describing: result.groupReminderAdditions.count), String(describing: result.duplicates.count))
                                Task { await coordinator.reconcile() }
                            } catch {
                                pendingBackup = nil; preview = nil
                                backupMessage = L("No birthdays were imported. {0}", String(describing: error.localizedDescription))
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
                        Text(L("Background"))
                        Text(backgroundSettings.selection.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityIdentifier("chooseBackground")
        } header: {
            Text(L("Appearance"))
        } footer: {
            Text(L("Your choice is saved on this device and applied throughout the app."))
        }
    }

    private var permissionSection: some View {
        Section(L("Notifications")) {
            switch coordinator.status {
            case .notDetermined:
                Text(L("Enable reminders to get a little notice before a birthday."))
                Button(L("Enable Reminders")) { Task { await coordinator.enableReminders() } }
                    .disabled(coordinator.isRequestingPermission)
            case .denied:
                Label(L("Notifications are off"), systemImage: "bell.slash")
                Text(L("Birthday tracking still works. To receive reminders, allow notifications in Settings."))
                Button(L("Open iOS Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .authorized:
                Label(L("Notifications allowed"), systemImage: "bell.badge")
                Text(L("Delivery can be affected by Focus, notification settings, or Scheduled Summary.")).font(.footnote)
            case .provisional, .ephemeral:
                Label(L("Quiet or temporary access"), systemImage: "bell")
            @unknown default:
                Text(L("Check notification access in iOS Settings."))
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
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
    @Environment(BackgroundSettings.self) private var settings
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photo = BirthdayPhotoState()
    @State private var errorMessage: String?

    private var choices: [BackgroundChoice] {
        BackgroundChoice.allCases.filter { $0 != .custom || settings.customImageData != nil }
    }

    var body: some View {
        let hasCustomPhoto = settings.customImageData != nil
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 16) {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Label(hasCustomPhoto ? L("Replace your photo") : L("Add your own photo"), systemImage: "photo.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("chooseCustomBackground")
                if photo.isLoading { ProgressView(L("Loading photo…")) }
                Text(L("Your photo is saved on this device and fills the screen. You can switch back to any background below."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if settings.customImageData != nil {
                    Button(L("Remove your photo"), role: .destructive) {
                        photo.remove()
                        selectedPhoto = nil
                        do { try settings.removeCustomBackground() }
                        catch { errorMessage = L("Your photo couldn’t be removed. Please try again.") }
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
                    .accessibilityValue(settings.selection == choice ? L("Selected") : "")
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
        .navigationTitle(L("Background"))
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
            catch { errorMessage = L("That photo couldn’t be saved. Please choose another image.") }
            selectedPhoto = nil
            photo.remove()
        }
        .onChange(of: photo.errorMessage) { _, message in
            if let message { errorMessage = message; selectedPhoto = nil }
        }
        .onDisappear { photo.cancel() }
        .alert(L("Couldn’t update background"), isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button(L("OK")) { errorMessage = nil }
        } message: { Text(errorMessage ?? L("Please try again.")) }
    }
}

private struct GroupReminderTarget: Identifiable {
    let name: String
    let configuration: ReminderConfiguration?
    var id: String { BirthdayGroups.key(name) }
}

private struct GroupRemindersView: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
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
                        LabeledContent(BirthdayGroups.displayName(name), value: configuration.map { $0.offsets.isEmpty ? L("Off") : L("Custom") } ?? L("Global defaults"))
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("groupReminders-\(name)")
                }
            } footer: {
                Text(L("Group reminders replace global defaults for members of that group. A person’s custom reminders always take priority."))
            }
        }
        .softBirthdayBackground()
        .navigationTitle(L("Group reminders"))
        .sheet(item: $editing) { target in
            GroupReminderForm(target: target, globalConfiguration: coordinator.settings.configuration) {
                Task { await coordinator.reconcile() }
            }
        }
    }
}

private struct GroupReminderForm: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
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
                                   groupScope: true, title: L("{0} reminders", BirthdayGroups.displayName(target.name)))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Save")) {
                            do {
                                try BirthdayGroupStore.setReminders(configuration, for: target.name, context: context)
                                try context.save()
                                onSaved()
                                dismiss()
                            } catch {
                                context.rollback()
                                self.error = L("Your changes weren’t saved. {0}", String(describing: error.localizedDescription))
                            }
                        }.accessibilityIdentifier("saveGroupReminders")
                    }
                }
                .alert(L("Couldn’t save group reminders"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                    Button(L("OK")) { error = nil }
                } message: { Text(error ?? L("Please try again.")) }
        }
    }
}
