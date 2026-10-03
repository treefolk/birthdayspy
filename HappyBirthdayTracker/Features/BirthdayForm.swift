import SwiftUI
import SwiftData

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
    @State private var dateSelected: Bool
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
        _dateSelected = State(initialValue: birthday != nil)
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
                        .disabled(validation != nil || (birthday == nil && !dateSelected))
                        .accessibilityIdentifier("saveBirthday")
                }
            }
            .onChange(of: daysInMonth) { _, maximum in day = min(day, maximum) }
            .onChange(of: month) { _, _ in dateSelected = true }
            .onChange(of: day) { _, _ in dateSelected = true }
            .confirmationDialog("Delete this birthday?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Birthday", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) { }
            } message: { Text("This birthday and its reminders will be removed.") }
            .alert("Couldn’t save changes", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "Please try again.") }
        }
    }

    private func save() {
        guard validation == nil else { return }
        if let birthday { birthday.update(from: value) }
        else { context.insert(Birthday(value: value)) }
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
