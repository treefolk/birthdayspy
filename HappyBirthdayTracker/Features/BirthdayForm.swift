import SwiftUI
import SwiftData
import PhotosUI
import UIKit

struct BirthdayForm: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var groups: [BirthdayCategory]
    let birthday: Birthday?
    let onSaved: () -> Void
    let defaultReminders: ReminderConfiguration
    @State private var customReminders: ReminderConfiguration?
    @State private var name: String
    @State private var note: String
    @State private var groupName: String?
    @State private var pendingGroups: [String] = []
    @State private var showingCreateGroup = false
    @State private var month: Int
    @State private var day: Int
    @State private var includesYear: Bool
    @State private var includesTime: Bool
    @State private var hour: Int
    @State private var minute: Int
    @State private var yearText: String
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var photo = BirthdayPhotoState()
    @State private var selectedPhoto: PhotosPickerItem?
    private let id: UUID

    init(birthday: Birthday? = nil, defaultReminders: ReminderConfiguration, initialGroupName: String? = nil, onSaved: @escaping () -> Void) {
        self.birthday = birthday
        self.onSaved = onSaved
        self.defaultReminders = defaultReminders.normalized
        _customReminders = State(initialValue: birthday?.reminderConfiguration)
        id = birthday?.id ?? UUID()
        _name = State(initialValue: birthday?.name ?? "")
        _note = State(initialValue: birthday?.note ?? "")
        _groupName = State(initialValue: birthday?.groupName ?? initialGroupName.flatMap { $0.isEmpty ? nil : $0 })
        _month = State(initialValue: birthday?.birthMonth ?? 1)
        _day = State(initialValue: birthday?.birthDay ?? 1)
        _includesYear = State(initialValue: birthday?.birthYear != nil)
        _yearText = State(initialValue: birthday?.birthYear.map(String.init) ?? "")
        _includesTime = State(initialValue: birthday?.birthHour != nil && birthday?.birthMinute != nil)
        _hour = State(initialValue: birthday?.birthHour ?? 0)
        _minute = State(initialValue: birthday?.birthMinute ?? 0)
        _photo = State(initialValue: BirthdayPhotoState(data: birthday?.photoData))
    }

    private var value: BirthdayValue {
        BirthdayValue(id: id, name: name, day: day, month: month,
                      year: includesYear ? Int(yearText) : nil,
                      hour: includesTime ? hour : nil, minute: includesTime ? minute : nil,
                      note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note,
                      reminderConfiguration: customReminders, groupName: BirthdayGroups.canonical(groupName, in: availableGroups))
    }

    private var availableGroups: [String] {
        BirthdayGroups.names(in: groups.map(\.name) + pendingGroups + [groupName].compactMap { $0 })
    }

    private var groupReminders: ReminderConfiguration? {
        guard let groupName else { return nil }
        return groups.first { $0.key == BirthdayGroups.key(groupName) }?.reminderConfiguration
    }
    private var inheritedTitle: String { groupReminders == nil ? L("Global reminders") : L("{0} reminders", groupName.map(BirthdayGroups.displayName) ?? L("Group")) }

    private var validation: String? {
        if includesYear && Int(yearText) == nil { return L("Enter a valid birth year.") }
        return BirthdayCalculator().validationMessage(for: value, now: .now)
    }

    private var daysInMonth: Int {
        let calculator = BirthdayCalculator()
        guard let date = calculator.date(year: 2000, month: month, day: 1),
              let range = calculator.calendar.range(of: .day, in: .month, for: date) else { return 31 }
        return range.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L("Person")) {
                    TextField(L("Name"), text: $name)
                        .textContentType(.name)
                        .accessibilityIdentifier("birthdayName")
                    Picker(L("Group"), selection: $groupName) {
                        Text(L("No group")).tag(String?.none)
                        ForEach(availableGroups, id: \.self) { Text(BirthdayGroups.displayName($0)).tag(Optional($0)) }
                    }
                    .accessibilityIdentifier("birthdayGroup")
                    Button(L("Create Group"), systemImage: "plus") { showingCreateGroup = true }
                        .accessibilityIdentifier("createBirthdayGroup")
                }
                photoSection
                Section {
                    Picker(L("Month"), selection: $month) {
                        ForEach(1...12, id: \.self) { number in
                            Text(BirthdayCalculator().calendar.standaloneMonthSymbols[number - 1]).tag(number)
                        }
                    }.accessibilityIdentifier("birthdayMonth")
                    Picker(L("Day"), selection: $day) {
                        ForEach(1...daysInMonth, id: \.self) { Text("\($0)").tag($0) }
                    }.accessibilityIdentifier("birthdayDay")
                    Toggle(L("Include birth year"), isOn: $includesYear)
                        .accessibilityIdentifier("includeBirthYear")
                    if includesYear {
                        TextField(L("Birth year"), text: $yearText)
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("birthYear")
                    }
                } header: {
                    Text(L("Birthday"))
                } footer: {
                    Text(L("Leave the year off if you don’t know it. February 29 is observed on February 28 in non-leap years."))
                }
                Section {
                    Toggle(L("Include birth time"), isOn: $includesTime)
                        .accessibilityIdentifier("includeBirthTime")
                    if includesTime {
                        Picker(L("Hour"), selection: $hour) {
                            ForEach(0...23, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                        }.accessibilityIdentifier("birthHour")
                        Picker(L("Minute"), selection: $minute) {
                            ForEach(0...59, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                        }.accessibilityIdentifier("birthMinute")
                    }
                } header: {
                    Text(L("Birth time (optional)"))
                } footer: {
                    Text(L("Use 24-hour time as recorded at birth. Leave it off if unknown. Reminder times are configured separately."))
                }
                Section {
                    TextEditor(text: $note)
                        .frame(minHeight: 100)
                        .accessibilityLabel(L("Note"))
                        .accessibilityIdentifier("birthdayNote")
                } header: {
                    Text(L("Note (optional)"))
                } footer: {
                    Text(L("Keep gift ideas, favorite things, or anything you’d like to remember."))
                }
                Section {
                    NavigationLink {
                        ReminderOverrideEditor(configuration: $customReminders, defaultConfiguration: groupReminders ?? defaultReminders, inheritedTitle: inheritedTitle)
                    } label: {
                        LabeledContent(L("Reminders"), value: customReminders.map {
                            $0.offsets.isEmpty ? L("Off") : L("Custom")
                        } ?? inheritedTitle)
                    }
                    .accessibilityIdentifier("birthdayReminders")
                }
                if let validation, !name.isEmpty {
                    Section { Text(validation).foregroundStyle(.secondary) }
                }
                if birthday != nil {
                    Section {
                        Button(L("Delete Birthday"), role: .destructive) { confirmDelete = true }
                            .accessibilityIdentifier("deleteBirthday")
                    }
                }
            }
            .softBirthdayBackground()
            .navigationTitle(birthday == nil ? L("Add Birthday") : L("Edit Birthday"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save"), action: save)
                        .disabled(validation != nil || photo.isLoading)
                        .accessibilityIdentifier("saveBirthday")
                }
            }
            .sheet(isPresented: $showingCreateGroup) {
                BirthdayGroupNameSheet(existingNames: availableGroups) { name in
                    pendingGroups.append(name)
                    groupName = name
                }
            }
            .onChange(of: daysInMonth) { _, maximum in day = min(day, maximum) }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                photo.load {
                    guard let data = try await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
                    let resized = image.preparingThumbnail(of: CGSize(width: 1024, height: 1024)) ?? image
                    return resized.jpegData(compressionQuality: 0.82) ?? data
                }
            }
            .onChange(of: photo.errorMessage) { _, message in error = message }
            .onDisappear { photo.cancel() }
            .confirmationDialog(L("Delete this birthday?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("Delete Birthday"), role: .destructive, action: delete)
                Button(L("Cancel"), role: .cancel) { }
            } message: { Text(L("This birthday and its reminders will be removed.")) }
            .alert(L("Couldn’t save changes"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(L("OK")) { error = nil }
            } message: { Text(error ?? L("Please try again.")) }
        }
    }

    private var photoSection: some View {
        let hasPhoto = photo.data != nil
        return Section(L("Photo")) {
            if let data = photo.data, let image = UIImage(data: data) {
                HStack(spacing: 12) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 64, height: 64)
                        .clipShape(.rect(cornerRadius: 12))
                    Text(L("Birthday photo"))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Remove"), role: .destructive, action: removePhoto)
                        .buttonStyle(.borderless)
                }
            }
            if photo.isLoading { ProgressView(L("Loading photo…")) }
            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                Label(hasPhoto ? L("Change Photo") : L("Choose Photo"), systemImage: "photo")
            }
            .accessibilityIdentifier("chooseBirthdayPhoto")
        }
    }

    private func removePhoto() {
        photo.remove()
        selectedPhoto = nil
    }

    private func save() {
        guard validation == nil, !photo.isLoading else { return }
        do {
            try BirthdayGroupStore.include(pendingGroups + [groupName].compactMap { $0 }, context: context)
        } catch {
            context.rollback()
            self.error = error.localizedDescription
            return
        }
        if let birthday {
            birthday.update(from: value)
            birthday.photoData = photo.data
        } else {
            context.insert(Birthday(value: value, photoData: photo.data))
        }
        persist()
    }

    private func delete() {
        guard let birthday else { return }
        context.delete(birthday)
        persist()
    }

    private func persist() {
        do {
            try context.save()
            onSaved()
            dismiss()
        } catch {
            context.rollback()
            self.error = L("Your changes weren’t saved. Please try again. {0}", String(describing: error.localizedDescription))
        }
    }
}

/// Keeps photo transfers ordered even when a cancelled provider finishes loading.
@MainActor @Observable
final class BirthdayPhotoState {
    private(set) var data: Data?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private var generation = UUID()
    private var task: Task<Void, Never>?

    init(data: Data? = nil) { self.data = data }

    func load(_ loader: @escaping @MainActor () async throws -> Data) {
        cancel()
        let token = generation
        isLoading = true
        errorMessage = nil
        task = Task {
            do {
                let result = try await loader()
                guard generation == token, !Task.isCancelled else { return }
                data = result
            } catch {
                guard generation == token, !Task.isCancelled else { return }
                errorMessage = L("That photo couldn’t be loaded. Please choose another image.")
            }
            isLoading = false
            task = nil
        }
    }

    func cancel() {
        generation = UUID()
        task?.cancel()
        task = nil
        isLoading = false
    }

    func remove() {
        cancel()
        data = nil
        errorMessage = nil
    }
}

/// Edits a draft shared by birthday and group reminder forms.
struct ReminderOverrideEditor: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
    @Binding var configuration: ReminderConfiguration?
    let defaultConfiguration: ReminderConfiguration
    var inheritedTitle = L("Global reminders")
    var groupScope = false
    var title = L("Reminders")
    @State private var showingAdd = false

    private var effective: ReminderConfiguration { (configuration ?? defaultConfiguration).normalized }
    private var usesGlobal: Binding<Bool> {
        Binding(get: { configuration == nil }, set: { configuration = $0 ? nil : defaultConfiguration })
    }
    private var notificationTime: Binding<Date> {
        Binding(get: { ReminderTimeEditor.date(for: effective) }, set: { date in
            var updated = effective
            updated.hour = ReminderTimeEditor.calendar.component(.hour, from: date)
            updated.minute = ReminderTimeEditor.calendar.component(.minute, from: date)
            configuration = updated
        })
    }

    var body: some View {
        Form {
            Section {
                Toggle(inheritedTitle == L("Global reminders") ? L("Use global reminders") : L("Use group reminders"), isOn: usesGlobal)
                    .accessibilityIdentifier("useGlobalReminders")
            } footer: {
                Text(groupScope
                     ? L("Turn off to customize this group. Personal reminders take priority. Changes apply when you save.")
                     : L("Turn off to use personal reminders. Otherwise this birthday follows its group’s reminders, or the global defaults. Changes apply when you save the birthday."))
            }
            Section {
                ForEach(effective.offsets, id: \.self) { offset in
                    HStack {
                        Text(ReminderConfiguration.label(for: offset))
                        Spacer()
                        if configuration != nil {
                            Button(role: .destructive) {
                                var updated = effective
                                updated.offsets.removeAll { $0 == offset }
                                configuration = updated
                            } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L("Remove {0}", String(describing: ReminderConfiguration.label(for: offset))))
                            .accessibilityIdentifier("removeBirthdayOffset-\(offset)")
                        }
                    }
                }
                if effective.offsets.isEmpty {
                    Text(groupScope ? L("No reminders for this group") : L("No reminders for this birthday")).foregroundStyle(.secondary)
                        .accessibilityIdentifier("birthdayRemindersOff")
                }
                if configuration != nil {
                    Button(L("Add Reminder"), systemImage: "plus") { showingAdd = true }
                        .accessibilityIdentifier("addBirthdayReminder")
                }
            } header: {
                Text(configuration == nil ? inheritedTitle : L("Custom reminders"))
                    .accessibilityIdentifier("reminderSource")
            } footer: {
                Text(configuration == nil
                     ? L("Manage these defaults in Settings.")
                     : (groupScope ? L("Use 0 for the birthday itself. Remove all to turn off inherited reminders for this group. Personal reminders still take priority.") : L("Use 0 for the birthday itself. Remove all to turn off reminders for this person, including group and global reminders.")))
            }
            Section {
                DatePicker(L("Notification time"), selection: notificationTime, displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, .gmt)
                    .environment(\.calendar, ReminderTimeEditor.calendar)
                    .disabled(configuration == nil || effective.offsets.isEmpty)
                    .accessibilityIdentifier("birthdayNotificationTime")
            } footer: {
                Text(L("Uses your device’s time zone. Notifications must be allowed in iOS Settings."))
            }
        }
        .softBirthdayBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAdd) {
            ReminderOffsetSheet(existingOffsets: effective.offsets) { offset in
                var updated = effective
                updated.offsets.append(offset)
                configuration = updated.normalized
            }
        }
    }
}

struct ReminderOffsetSheet: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
    @Environment(\.dismiss) private var dismiss
    let existingOffsets: [Int]
    let onAdd: (Int) -> Void
    @State private var offsetText = ""

    private var newOffset: Int? {
        guard let offset = Int(offsetText), (0...365).contains(offset), !existingOffsets.contains(offset) else { return nil }
        return offset
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("Days before birthday"), text: $offsetText)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("reminderDays")
                } footer: { Text(L("Enter a unique number from 0 to 365. Use 0 for the birthday itself.")) }
            }
            .softBirthdayBackground()
            .navigationTitle(L("Add Reminder"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Add")) {
                        guard let newOffset else { return }
                        onAdd(newOffset)
                        dismiss()
                    }.disabled(newOffset == nil).accessibilityIdentifier("saveReminder")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct BirthdayGroupNameSheet: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
    @Environment(\.dismiss) private var dismiss
    let existingNames: [String]
    let onCreate: (String) -> Void
    @State private var name = ""

    private var isDuplicate: Bool { existingNames.contains { BirthdayGroups.key($0) == BirthdayGroups.key(name) } }
    private var canCreate: Bool { BirthdayGroups.isValid(name) && !isDuplicate }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("Group name"), text: $name)
                        .textInputAutocapitalization(.words)
                        .accessibilityIdentifier("newGroupName")
                } footer: {
                    Text(isDuplicate ? L("A group with this name already exists.") : L("Use a unique name of 1–60 characters. The group is created when you save the birthday."))
                }
            }
            .softBirthdayBackground()
            .navigationTitle(L("Create Group"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Create")) {
                        guard canCreate else { return }
                        onCreate(BirthdayGroups.trimmed(name))
                        dismiss()
                    }.disabled(!canCreate).accessibilityIdentifier("saveBirthdayGroup")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
