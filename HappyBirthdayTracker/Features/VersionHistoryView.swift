import SwiftUI

struct VersionHistoryEntry: Identifiable {
    let version: String
    let description: String
    var id: String { version }
}

/// Add a new entry at the top whenever the app version changes. Keep all older entries.
enum VersionHistory {
    static var entries: [VersionHistoryEntry] { [
        .init(version: "1.11", description: L("See the date of your last successful export under Export Backup in Settings. Look for the new Birthday Spy cake icon on your Home Screen.")),
        .init(version: "1.10", description: L("Choose English or Ukrainian in Settings. English is the default. Menus, dates, and reminders use your chosen language; your names and notes stay unchanged.")),
        .init(version: "1.9", description: L("Set custom reminder days and times for any group. Personal reminders take priority over group reminders, and group reminders take priority over global defaults. Group schedules are included in backups.")),
        .init(version: "1.8", description: L("Organize birthdays with Family, Friends, or your own custom groups. Choose a group when adding or editing a birthday, filter the list by group, and preserve groups in backups.")),
        .init(version: "1.7", description: L("Customize reminders for each birthday: add or remove reminder days, choose a notification time, or turn reminders off for one person. Global defaults remain available, and custom reminders are included in backups.")),
        .init(version: "1.6.1", description: L("Cakeday is now BirthdaySpy. Your birthdays, notes, reminders, and backups carry over as before.")),
        .init(version: "1.6", description: L("Add a personal note to any birthday for gift ideas, favorite things, or other details. Notes appear in the birthday list and are saved in backups.")),
        .init(version: "1.5", description: L("Add an optional birth hour and minute when known. Birth times appear with birthdays and are included in backups. Psytrance is now the default background, with a simplified gallery. Text automatically uses a light or dark theme to suit your background. Settings now fills the iPad window in portrait and landscape. Default reminders are now on the birthday and one day before.")),
        .init(version: "1.4.2", description: L("Happy Birthday Tracker is now Cakeday. Your birthdays, reminders, and backups carry over as before.")),
        .init(version: "1.4.1", description: L("Fixed overly dark backgrounds in dark mode. Birthday panels are now 50% transparent, with clearer text so your selected picture stays visible.")),
        .init(version: "1.4", description: L("Month headings now include the year, making it easier to see which birthdays fall this year or next year.")),
        .init(version: "1.3.2", description: L("More reliable reminder updates, smoother backup handling, and fixes for leap-day birthday entry and notification time selection.")),
        .init(version: "1.3.1", description: L("Removed the version badge from the app icon for a clean, timeless look.")),
        .init(version: "1.3", description: L("See every version’s changes from the question mark beside Settings, with the newest version first.")),
        .init(version: "1.2", description: L("Use your own photo as the app background. Add, replace, or remove it from Settings; your photo is saved on this device.")),
        .init(version: "1.1", description: L("Upcoming birthdays appear first. Clearer month headings, a softer background, compact rows, and shorter date and age labels make the list easier to scan.")),
        .init(version: "1.0", description: L("Keep birthdays and photos in one place, see countdowns and upcoming ages, and receive customizable reminders. Choose illustrated backgrounds and export or restore birthday backups."))
    ] }
}

struct VersionHistoryView: View {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(VersionHistory.entries) { entry in
                    Section {
                        Text(entry.description)
                            .font(.body)
                            .padding(.vertical, 4)
                            .accessibilityIdentifier("versionDescription-\(entry.version)")
                    } header: {
                        HStack {
                            Text(L("Version {0}", String(describing: entry.version)))
                                .font(.headline)
                                .accessibilityIdentifier("versionHeader-\(entry.version)")
                            if entry.id == VersionHistory.entries.first?.id {
                                Text(L("Latest"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                            }
                        }
                        .foregroundStyle(Color(uiColor: .label))
                        .textCase(nil)
                        .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .accessibilityIdentifier("versionHistoryList")
            .softBirthdayBackground(subdued: true)
            .navigationTitle(L("What’s New"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                        .accessibilityIdentifier("closeVersionHistory")
                }
            }
        }
    }
}
