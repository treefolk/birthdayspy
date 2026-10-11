import SwiftUI
import SwiftData
import UIKit

private struct BirthdayTimelineRow: Identifiable {
    let birthday: Birthday
    let occurrence: BirthdayOccurrence
    var id: String { "\(birthday.id)-\(occurrence.date.timeIntervalSinceReferenceDate)" }
}

private struct BirthdayGroup: Identifiable {
    let id: Date
    let title: String
    let monthNumber: Int
    let birthdays: [BirthdayTimelineRow]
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
    @State private var showingVersionHistory = false
    @AppStorage("reminderPromptDismissed.v1") private var reminderPromptDismissed = false

    private func onChanged() { Task { await coordinator.reconcile() } }

    private var timeline: [BirthdayTimelineRow] {
        let calculator = BirthdayCalculator()
        return birthdays.flatMap { birthday in
            [calculator.previousOccurrence(for: birthday.value, from: referenceDate),
             calculator.nextOccurrence(for: birthday.value, from: referenceDate)]
                .compactMap { $0 }
                .map { BirthdayTimelineRow(birthday: birthday, occurrence: $0) }
        }.sorted {
            if $0.occurrence.date != $1.occurrence.date { return $0.occurrence.date < $1.occurrence.date }
            let comparison = $0.birthday.name.localizedStandardCompare($1.birthday.name)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
    }

    private var groupedBirthdays: [BirthdayGroup] {
        let calculator = BirthdayCalculator()
        let groups = Dictionary(grouping: timeline) {
            calculator.calendar.dateInterval(of: .month, for: $0.occurrence.date)!.start
        }
        return groups.keys.sorted().map { month in
            let monthNumber = calculator.calendar.component(.month, from: month)
            let year = calculator.calendar.component(.year, from: month)
            return BirthdayGroup(id: month,
                title: "\(calculator.calendar.standaloneMonthSymbols[monthNumber - 1]) \(year)",
                monthNumber: monthNumber, birthdays: groups[month] ?? [])
        }
    }

    @ViewBuilder private var mainContent: some View {
        if birthdays.isEmpty {
            BirthdayEmptyState { showingAdd = true }
        } else {
            ScrollViewReader { proxy in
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
                            ForEach(group.birthdays) { entry in
                                let birthday = entry.birthday
                                Button { editing = birthday } label: {
                                    BirthdayRow(value: birthday.value, photoData: birthday.photoData, occurrence: entry.occurrence)
                                }
                                .buttonStyle(.plain)
                                .id(entry.id)
                                .listRowBackground(Rectangle().fill(.regularMaterial))
                                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                                .contextMenu {
                                    Button(Self.editBirthdayTitle, systemImage: "pencil") { editing = birthday }
                                }
                                .accessibilityIdentifier(entry.occurrence.daysAway < 0 ? "pastBirthdayRow-\(birthday.name)" : "birthdayRow-\(birthday.name)")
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
                .task {
                    if let next = timeline.first(where: { $0.occurrence.daysAway >= 0 }) {
                        proxy.scrollTo(next.id, anchor: .top)
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            mainContent
            .softBirthdayBackground(subdued: true)
            .navigationTitle("Birthdays")
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                        .accessibilityIdentifier("openSettings")
                    Button("Version history", systemImage: "questionmark.circle") { showingVersionHistory = true }
                        .accessibilityIdentifier("openVersionHistory")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(Self.addBirthdayTitle, systemImage: "plus") { showingAdd = true }
                        .accessibilityIdentifier("addBirthday")
                }
            }
            .sheet(isPresented: $showingSettings) { SettingsView(coordinator: coordinator) }
            .sheet(isPresented: $showingVersionHistory) { VersionHistoryView() }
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
    let occurrence: BirthdayOccurrence

    var body: some View {
        let calculator = BirthdayCalculator()
        HStack(alignment: .center, spacing: 12) {
            BirthdayPhotoThumbnail(data: photoData, name: value.name)
            VStack(alignment: .leading, spacing: 3) {
                Text(value.name).font(.headline).foregroundStyle(.primary)
                Text(calculator.birthdayDescription(for: value, abbreviated: true)).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                timing(occurrence)
                age(occurrence)
            }.font(.subheadline)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func timing(_ occurrence: BirthdayOccurrence) -> some View {
        Group {
            Text(occurrence.relativeDescription)
                .foregroundStyle(occurrence.daysAway == 0 ? Color.accentColor : .primary)
                .fontWeight(.medium)
        }
    }

    @ViewBuilder private func age(_ occurrence: BirthdayOccurrence) -> some View {
        if let age = occurrence.turningAge { Text(occurrence.daysAway < 0 ? "Turned \(age)" : "Turning \(age)").foregroundStyle(.secondary) }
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
