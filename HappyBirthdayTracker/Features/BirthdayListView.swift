import SwiftUI
import SwiftData
import UIKit

private struct BirthdayGroup: Identifiable {
    let month: Int
    let title: String
    let birthdays: [Birthday]
    var id: Int { month }
}

struct BirthdayListView: View {
    static let addBirthdayTitle = "+ Add birthday"
    static let editBirthdayTitle = "Edit birthday"
    @Query private var birthdays: [Birthday]
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingAdd = false
    @State private var editing: Birthday?
    @State private var referenceDate = Date.now
    let coordinator: ReminderCoordinator
    @State private var showingSettings = false
    @AppStorage("reminderPromptDismissed.v1") private var reminderPromptDismissed = false

    private func onChanged() { Task { await coordinator.reconcile() } }

    private var groupedBirthdays: [BirthdayGroup] {
        let groups = Dictionary(grouping: birthdays, by: \.birthMonth)
        let calendar = BirthdayCalculator().calendar
        let monthNames = calendar.standaloneMonthSymbols
        let currentMonth = calendar.component(.month, from: referenceDate)
        let monthOrder = (0..<12).map { (currentMonth - 1 + $0) % 12 + 1 }
        return monthOrder.compactMap { month in
            guard let birthdays = groups[month] else { return nil }
            let ordered = birthdays.sorted { lhs, rhs in
                if lhs.birthDay != rhs.birthDay { return lhs.birthDay < rhs.birthDay }
                let comparison = lhs.name.localizedStandardCompare(rhs.name)
                return comparison == .orderedSame
                    ? lhs.id.uuidString < rhs.id.uuidString
                    : comparison == .orderedAscending
            }
            return BirthdayGroup(month: month, title: monthNames[month - 1], birthdays: ordered)
        }
    }

    @ViewBuilder private var mainContent: some View {
        if birthdays.isEmpty {
            BirthdayEmptyState { showingAdd = true }
        } else {
            List {
                if !reminderPromptDismissed && (coordinator.status == .notDetermined || coordinator.status == .denied) {
                    Section {
                        HStack(spacing: 12) {
                            Image(systemName: "bell.badge").foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Get birthday reminders").font(.subheadline.weight(.semibold))
                                Text(coordinator.status == .denied ? "Allow them in iOS Settings." : "Never miss a celebration.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(coordinator.status == .denied ? "Settings" : "Enable") {
                                if coordinator.status == .denied { showingSettings = true }
                                else { Task { await coordinator.enableReminders() } }
                            }.buttonStyle(.borderedProminent)
                            Button { withAnimation { reminderPromptDismissed = true } } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }.buttonStyle(.plain).accessibilityLabel("Dismiss reminder prompt")
                        }
                    }
                }
                ForEach(groupedBirthdays) { group in
                    Section {
                        ForEach(group.birthdays) { birthday in
                            Button { editing = birthday } label: {
                                BirthdayRow(value: birthday.value, photoData: birthday.photoData, referenceDate: referenceDate)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(Self.editBirthdayTitle, systemImage: "pencil") { editing = birthday }
                            }
                            .accessibilityIdentifier("birthdayRow-\(birthday.name)")
                        }
                    } header: {
                        Text(group.title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            mainContent
            .softBirthdayBackground()
            .navigationTitle("Birthdays")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                        .accessibilityIdentifier("openSettings")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(Self.addBirthdayTitle, systemImage: "plus") { showingAdd = true }
                        .accessibilityIdentifier("addBirthday")
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsView(coordinator: coordinator) }
            .safeAreaInset(edge: .bottom) {
                if coordinator.errorMessage != nil {
                    Button("Reminders need attention", systemImage: "exclamationmark.triangle") { showingSettings = true }
                        .font(.footnote).padding().frame(maxWidth: .infinity).background(.regularMaterial)
                }
            }
            .sheet(isPresented: $showingAdd) { BirthdayForm(onSaved: onChanged) }
            .sheet(item: $editing) { BirthdayForm(birthday: $0, onSaved: onChanged) }
            .onChange(of: scenePhase) { _, phase in if phase == .active { referenceDate = .now; onChanged() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                referenceDate = .now
                onChanged()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name.NSSystemTimeZoneDidChange)) { _ in
                referenceDate = .now
                onChanged()
            }
            .task { await coordinator.reconcile() }
        }
    }
}

private struct BirthdayRow: View {
    let value: BirthdayValue
    let photoData: Data?
    let referenceDate: Date

    var body: some View {
        let calculator = BirthdayCalculator()
        let occurrence = calculator.nextOccurrence(for: value, from: referenceDate)
        HStack(alignment: .center, spacing: 12) {
            BirthdayPhotoThumbnail(data: photoData, name: value.name)
            VStack(alignment: .leading, spacing: 3) {
                Text(value.name).font(.headline).foregroundStyle(.primary)
                Text(calculator.birthdayDescription(for: value)).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                timing(occurrence)
                age(occurrence)
            }.font(.subheadline)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func timing(_ occurrence: BirthdayOccurrence?) -> some View {
        if let occurrence {
            Text(occurrence.relativeDescription)
                .foregroundStyle(occurrence.daysAway == 0 ? Color.accentColor : .primary)
                .fontWeight(.medium)
        }
    }

    @ViewBuilder private func age(_ occurrence: BirthdayOccurrence?) -> some View {
        if let age = occurrence?.turningAge { Text("Turns \(age)").foregroundStyle(.secondary) }
    }
}

private struct BirthdayPhotoThumbnail: View {
    let data: Data?
    let name: String

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.crop.circle")
                    .resizable()
                    .scaledToFit()
                    .padding(10)
                    .foregroundStyle(.secondary)
                    .background(.quaternary)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(.rect(cornerRadius: 12))
        .accessibilityLabel("Photo of \(name)")
    }
}

private struct BirthdayEmptyState: View {
    let addBirthday: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "birthday.cake")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("A little reminder, a lot of joy")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("Keep birthdays in one place and make time to celebrate your favorite people.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Add Birthday", action: addBirthday)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("emptyAddBirthday")
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
