import SwiftUI
import SwiftData
import UIKit

private struct BirthdayMonthGroup: Identifiable {
    let id: Date
    let title: String
    let monthNumber: Int
    let birthdays: [Birthday]
}

struct BirthdayListView: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
    static var addBirthdayTitle: String { L("+ Add birthday") }
    static var editBirthdayTitle: String { L("Edit birthday") }
    @Query private var birthdays: [Birthday]
    @Query private var groups: [BirthdayCategory]
    @State private var selectedGroup: String?
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingAdd = false
    @State private var editing: Birthday?
    @State private var referenceDate = Date.now
    let coordinator: ReminderCoordinator
    @State private var showingSettings = false
    @State private var showingVersionHistory = false
    @AppStorage("reminderPromptDismissed.v1") private var reminderPromptDismissed = false

    private func onChanged() { Task { await coordinator.reconcile() } }

    private var availableGroups: [String] {
        BirthdayGroups.names(in: groups.map(\.name) + birthdays.compactMap(\.groupName))
    }
    private var filteredBirthdays: [Birthday] {
        birthdays.filter { BirthdayGroups.matches($0.groupName, filter: selectedGroup) }
    }

    private var groupedBirthdays: [BirthdayMonthGroup] {
        let calculator = BirthdayCalculator()
        let byID = Dictionary(uniqueKeysWithValues: birthdays.map { ($0.id, $0) })
        return calculator.groupedByNextMonth(filteredBirthdays.map(\.value), from: referenceDate).compactMap { values in
            guard let first = values.first,
                  let occurrence = calculator.nextOccurrence(for: first, from: referenceDate),
                  let month = calculator.calendar.dateInterval(of: .month, for: occurrence.date)?.start else { return nil }
            let monthNumber = calculator.calendar.component(.month, from: month)
            let year = calculator.calendar.component(.year, from: month)
            return BirthdayMonthGroup(
                id: month,
                title: "\(calculator.calendar.standaloneMonthSymbols[monthNumber - 1]) \(year)",
                monthNumber: monthNumber,
                birthdays: values.compactMap { byID[$0.id] }
            )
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
                                Text(L("Get birthday reminders")).font(.subheadline.weight(.semibold))
                                Text(coordinator.status == .denied ? L("Allow them in iOS Settings.") : L("Never miss a celebration."))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(coordinator.status == .denied ? L("Settings") : L("Enable")) {
                                if coordinator.status == .denied { showingSettings = true }
                                else { Task { await coordinator.enableReminders() } }
                            }.buttonStyle(.borderedProminent)
                            Button { withAnimation { reminderPromptDismissed = true } } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }.buttonStyle(.plain).accessibilityLabel(L("Dismiss reminder prompt"))
                        }
                    }
                }
                if filteredBirthdays.isEmpty {
                    Text(L("No birthdays in this group")).foregroundStyle(.secondary)
                        .accessibilityIdentifier("emptyBirthdayGroup")
                }
                ForEach(groupedBirthdays) { group in
                    Section {
                        ForEach(group.birthdays) { birthday in
                            Button { editing = birthday } label: {
                                BirthdayRow(value: birthday.value, photoData: birthday.photoData, referenceDate: referenceDate,
                                            groupReminders: groups.first { $0.key == birthday.groupName.map(BirthdayGroups.key) }?.reminderConfiguration)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Rectangle().fill(.regularMaterial).opacity(0.5))
                            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                            .contextMenu {
                                Button(Self.editBirthdayTitle, systemImage: "pencil") { editing = birthday }
                            }
                            .accessibilityIdentifier("birthdayRow-\(birthday.name)")
                        }
                    } header: {
                        Text(group.title)
                            .font(.headline)
                            .foregroundStyle(Color(uiColor: .label))
                            .textCase(nil)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 2)
                            .background(.regularMaterial, in: Capsule())
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("birthdayMonth-\(group.monthNumber)")
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            mainContent
            .softBirthdayBackground(subdued: true)
            .navigationTitle(L("Birthdays"))
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button(L("Settings"), systemImage: "gearshape") { showingSettings = true }
                        .accessibilityIdentifier("openSettings")
                    Button(L("Version history"), systemImage: "questionmark.circle") { showingVersionHistory = true }
                        .accessibilityIdentifier("openVersionHistory")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker(L("Group"), selection: $selectedGroup) {
                            Text(L("All groups")).tag(String?.none)
                            Text(L("No group")).tag(Optional(""))
                            ForEach(availableGroups, id: \.self) { Text(BirthdayGroups.displayName($0)).tag(Optional($0)) }
                        }
                    } label: {
                        Label(selectedGroup.map { $0.isEmpty ? L("No group") : BirthdayGroups.displayName($0) } ?? L("All groups"),
                              systemImage: selectedGroup == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel(L("Filter groups"))
                    .accessibilityValue(selectedGroup.map { $0.isEmpty ? L("No group") : BirthdayGroups.displayName($0) } ?? L("All groups"))
                    .accessibilityIdentifier("filterBirthdayGroups")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(Self.addBirthdayTitle, systemImage: "plus") { showingAdd = true }
                        .accessibilityIdentifier("addBirthday")
                }
            }
            .sheet(isPresented: Binding(
                get: { showingSettings && !SettingsPresentation.usesFullScreen(for: UIDevice.current.userInterfaceIdiom) },
                set: { showingSettings = $0 }
            )) { SettingsView(coordinator: coordinator) }
            .fullScreenCover(isPresented: Binding(
                get: { showingSettings && SettingsPresentation.usesFullScreen(for: UIDevice.current.userInterfaceIdiom) },
                set: { showingSettings = $0 }
            )) { SettingsView(coordinator: coordinator) }
            .sheet(isPresented: $showingVersionHistory) { VersionHistoryView() }
            .safeAreaInset(edge: .bottom) {
                if coordinator.errorMessage != nil {
                    Button(L("Reminders need attention"), systemImage: "exclamationmark.triangle") { showingSettings = true }
                        .font(.footnote).padding().frame(maxWidth: .infinity).background(.regularMaterial)
                }
            }
            .sheet(isPresented: $showingAdd) { BirthdayForm(defaultReminders: coordinator.settings.configuration, initialGroupName: selectedGroup, onSaved: onChanged) }
            .sheet(item: $editing) { BirthdayForm(birthday: $0, defaultReminders: coordinator.settings.configuration, onSaved: onChanged) }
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
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
    let value: BirthdayValue
    let photoData: Data?
    let referenceDate: Date
    let groupReminders: ReminderConfiguration?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let calculator = BirthdayCalculator()
        let occurrence = calculator.nextOccurrence(for: value, from: referenceDate)
        HStack(alignment: .center, spacing: 12) {
            BirthdayPhotoThumbnail(data: photoData, name: value.name)
            VStack(alignment: .leading, spacing: 3) {
                Text(value.name).font(.headline).foregroundStyle(.primary)
                if let group = value.groupName {
                    Text(BirthdayGroups.displayName(group)).font(.caption).foregroundStyle(.secondary)
                }
                Text(calculator.birthdayDescription(for: value, abbreviated: true)).font(.subheadline).foregroundStyle(.primary)
                if let time = calculator.birthTimeDescription(for: value) {
                    Text(L("Born at {0}", String(describing: time))).font(.caption).foregroundStyle(.secondary)
                }
                if let reminders = value.reminderConfiguration {
                    Label(reminders.offsets.isEmpty ? L("Reminders off") : L("Custom reminders"),
                          systemImage: reminders.offsets.isEmpty ? "bell.slash" : "bell")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if value.reminderConfiguration == nil, let groupReminders {
                    Label(groupReminders.offsets.isEmpty ? L("Group reminders off") : L("Group reminders"),
                          systemImage: groupReminders.offsets.isEmpty ? "bell.slash" : "bell")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let note = value.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                timing(occurrence)
                age(occurrence)
            }.font(.subheadline)
        }
        .shadow(color: colorScheme == .dark ? .black.opacity(0.6) : .white.opacity(0.6), radius: 1)
        .padding(.vertical, 2)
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
        if let age = occurrence?.turningAge { Text(L("Turning {0}", String(describing: age))).foregroundStyle(.primary) }
    }
}

private struct BirthdayPhotoThumbnail: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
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
        .accessibilityLabel(L("Photo of {0}", String(describing: name)))
    }
}

private struct BirthdayEmptyState: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
    let addBirthday: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "birthday.cake")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L("A little reminder, a lot of joy"))
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(L("Keep birthdays in one place and make time to celebrate your favorite people."))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(L("Add Birthday"), action: addBirthday)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("emptyAddBirthday")
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
