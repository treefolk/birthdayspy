import SwiftUI
import SwiftData
import PhotosUI
import UIKit

struct BirthdayForm: View {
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
    private var inheritedTitle: String { groupReminders == nil ? "Global reminders" : "\(groupName ?? "Group") reminders" }

    private var validation: String? {
        if includesYear && Int(yearText) == nil { return "Enter a valid birth year." }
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
                Section("Person") {
                    TextField("Name", text: $name)
                        .textContentType(.name)
                        .accessibilityIdentifier("birthdayName")
                    Picker("Group", selection: $groupName) {
                        Text("No group").tag(String?.none)
                        ForEach(availableGroups, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                    .accessibilityIdentifier("birthdayGroup")
                    Button("Create Group", systemImage: "plus") { showingCreateGroup = true }
                        .accessibilityIdentifier("createBirthdayGroup")
                }
                photoSection
                Section {
                    Picker("Month", selection: $month) {
                        ForEach(1...12, id: \.self) { number in
                            Text(BirthdayCalculator().calendar.standaloneMonthSymbols[number - 1]).tag(number)
                        }
                    }.accessibilityIdentifier("birthdayMonth")
                    Picker("Day", selection: $day) {
                        ForEach(1...daysInMonth, id: \.self) { Text("\($0)").tag($0) }
                    }.accessibilityIdentifier("birthdayDay")
                    Toggle("Include birth year", isOn: $includesYear)
                        .accessibilityIdentifier("includeBirthYear")
                    if includesYear {
                        TextField("Birth year", text: $yearText)
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("birthYear")
                    }
                } header: {
                    Text("Birthday")
                } footer: {
                    Text("Leave the year off if you don’t know it. February 29 is observed on February 28 in non-leap years.")
                }
                Section {
                    Toggle("Include birth time", isOn: $includesTime)
                        .accessibilityIdentifier("includeBirthTime")
                    if includesTime {
                        Picker("Hour", selection: $hour) {
                            ForEach(0...23, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                        }.accessibilityIdentifier("birthHour")
                        Picker("Minute", selection: $minute) {
                            ForEach(0...59, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                        }.accessibilityIdentifier("birthMinute")
                    }
                } header: {
                    Text("Birth time (optional)")
                } footer: {
                    Text("Use 24-hour time as recorded at birth. Leave it off if unknown. Reminder times are configured separately.")
                }
                Section {
                    TextEditor(text: $note)
                        .frame(minHeight: 100)
                        .accessibilityLabel("Note")
                        .accessibilityIdentifier("birthdayNote")
                } header: {
                    Text("Note (optional)")
                } footer: {
                    Text("Keep gift ideas, favorite things, or anything you’d like to remember.")
                }
                Section {
                    NavigationLink {
                        ReminderOverrideEditor(configuration: $customReminders, defaultConfiguration: groupReminders ?? defaultReminders, inheritedTitle: inheritedTitle)
                    } label: {
                        LabeledContent("Reminders", value: customReminders.map {
                            $0.offsets.isEmpty ? "Off" : "Custom"
                        } ?? inheritedTitle)
                    }
                    .accessibilityIdentifier("birthdayReminders")
                }
                if let validation, !name.isEmpty {
                    Section { Text(validation).foregroundStyle(.secondary) }
                }
                if birthday != nil {
                    Section {
                        Button("Delete Birthday", role: .destructive) { confirmDelete = true }
                            .accessibilityIdentifier("deleteBirthday")
                    }
                }
            }
            .softBirthdayBackground()
            .navigationTitle(birthday == nil ? "Add Birthday" : "Edit Birthday")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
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
            .confirmationDialog("Delete this birthday?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Birthday", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) { }
            } message: { Text("This birthday and its reminders will be removed.") }
            .alert("Couldn’t save changes", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "Please try again.") }
        }
    }

    private var photoSection: some View {
        let hasPhoto = photo.data != nil
        return Section("Photo") {
            if let data = photo.data, let image = UIImage(data: data) {
                HStack(spacing: 12) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 64, height: 64)
                        .clipShape(.rect(cornerRadius: 12))
                    Text("Birthday photo")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Remove", role: .destructive, action: removePhoto)
                        .buttonStyle(.borderless)
                }
            }
            if photo.isLoading { ProgressView("Loading photo…") }
            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                Label(hasPhoto ? "Change Photo" : "Choose Photo", systemImage: "photo")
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
            self.error = "Your changes weren’t saved. Please try again. \(error.localizedDescription)"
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
                errorMessage = "That photo couldn’t be loaded. Please choose another image."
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
    @Binding var configuration: ReminderConfiguration?
    let defaultConfiguration: ReminderConfiguration
    var inheritedTitle = "Global reminders"
    var groupScope = false
    var title = "Reminders"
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
                Toggle(inheritedTitle == "Global reminders" ? "Use global reminders" : "Use group reminders", isOn: usesGlobal)
                    .accessibilityIdentifier("useGlobalReminders")
            } footer: {
                Text(groupScope
                     ? "Turn off to customize this group. Personal reminders take priority. Changes apply when you save."
                     : "Turn off to use personal reminders. Otherwise this birthday follows its group’s reminders, or the global defaults. Changes apply when you save the birthday.")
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
                            .accessibilityLabel("Remove \(ReminderConfiguration.label(for: offset))")
                            .accessibilityIdentifier("removeBirthdayOffset-\(offset)")
                        }
                    }
                }
                if effective.offsets.isEmpty {
                    Text(groupScope ? "No reminders for this group" : "No reminders for this birthday").foregroundStyle(.secondary)
                        .accessibilityIdentifier("birthdayRemindersOff")
                }
                if configuration != nil {
                    Button("Add Reminder", systemImage: "plus") { showingAdd = true }
                        .accessibilityIdentifier("addBirthdayReminder")
                }
            } header: {
                Text(configuration == nil ? inheritedTitle : "Custom reminders")
                    .accessibilityIdentifier("reminderSource")
            } footer: {
                Text(configuration == nil
                     ? "Manage these defaults in Settings."
                     : (groupScope ? "Use 0 for the birthday itself. Remove all to turn off inherited reminders for this group. Personal reminders still take priority." : "Use 0 for the birthday itself. Remove all to turn off reminders for this person, including group and global reminders."))
            }
            Section {
                DatePicker("Notification time", selection: notificationTime, displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, .gmt)
                    .environment(\.calendar, ReminderTimeEditor.calendar)
                    .disabled(configuration == nil || effective.offsets.isEmpty)
                    .accessibilityIdentifier("birthdayNotificationTime")
            } footer: {
                Text("Uses your device’s time zone. Notifications must be allowed in iOS Settings.")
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
                    TextField("Days before birthday", text: $offsetText)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("reminderDays")
                } footer: { Text("Enter a unique number from 0 to 365. Use 0 for the birthday itself.") }
            }
            .softBirthdayBackground()
            .navigationTitle("Add Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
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
                    TextField("Group name", text: $name)
                        .textInputAutocapitalization(.words)
                        .accessibilityIdentifier("newGroupName")
                } footer: {
                    Text(isDuplicate ? "A group with this name already exists." : "Use a unique name of 1–60 characters. The group is created when you save the birthday.")
                }
            }
            .softBirthdayBackground()
            .navigationTitle("Create Group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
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
