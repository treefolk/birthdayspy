import SwiftUI
import SwiftData
import PhotosUI
import UIKit

struct BirthdayForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let birthday: Birthday?
    let onSaved: () -> Void
    @State private var name: String
    @State private var month: Int
    @State private var day: Int
    @State private var includesYear: Bool
    @State private var yearText: String
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var photo = BirthdayPhotoState()
    @State private var selectedPhoto: PhotosPickerItem?
    private let id: UUID

    init(birthday: Birthday? = nil, onSaved: @escaping () -> Void) {
        self.birthday = birthday
        self.onSaved = onSaved
        id = birthday?.id ?? UUID()
        _name = State(initialValue: birthday?.name ?? "")
        _month = State(initialValue: birthday?.birthMonth ?? 1)
        _day = State(initialValue: birthday?.birthDay ?? 1)
        _includesYear = State(initialValue: birthday?.birthYear != nil)
        _yearText = State(initialValue: birthday?.birthYear.map(String.init) ?? "")
        _photo = State(initialValue: BirthdayPhotoState(data: birthday?.photoData))
    }

    private var value: BirthdayValue {
        BirthdayValue(id: id, name: name, day: day, month: month,
                      year: includesYear ? Int(yearText) : nil)
    }

    private var validation: String? {
        if includesYear && Int(yearText) == nil { return "Enter a valid birth year." }
        return BirthdayCalculator().validationMessage(for: value, now: .now)
    }

    private var daysInMonth: Int {
        let calculator = BirthdayCalculator()
        guard let date = calculator.date(year: includesYear ? (Int(yearText) ?? 2000) : 2000, month: month, day: 1),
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
