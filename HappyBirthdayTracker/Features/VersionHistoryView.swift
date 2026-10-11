import SwiftUI

struct VersionHistoryEntry: Identifiable {
    let version: String
    let description: String
    var id: String { version }
}

/// Add a new entry at the top whenever the app version changes. Keep all older entries.
enum VersionHistory {
    static let entries: [VersionHistoryEntry] = [
        .init(version: "4.1.1", description: "Fixed overly dark backgrounds in dark mode. Birthday panels are now 50% transparent, with clearer text so your selected picture stays visible."),
        .init(version: "1.4", description: "Month headings now include the year, making it easier to see which birthdays fall this year or next year."),
        .init(version: "1.3.2", description: "More reliable reminder updates, smoother backup handling, and fixes for leap-day birthday entry and notification time selection."),
        .init(version: "1.3.1", description: "Removed the version badge from the app icon for a clean, timeless look."),
        .init(version: "1.3", description: "See every version’s changes from the question mark beside Settings, with the newest version first."),
        .init(version: "1.2", description: "Use your own photo as the app background. Add, replace, or remove it from Settings; your photo is saved on this device."),
        .init(version: "1.1", description: "Upcoming birthdays appear first. Clearer month headings, a softer background, compact rows, and shorter date and age labels make the list easier to scan."),
        .init(version: "1.0", description: "Keep birthdays and photos in one place, see countdowns and upcoming ages, and receive customizable reminders. Choose illustrated backgrounds and export or restore birthday backups.")
    ]
}

struct VersionHistoryView: View {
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
                            Text("Version \(entry.version)")
                                .font(.headline)
                                .accessibilityIdentifier("versionHeader-\(entry.version)")
                            if entry.id == VersionHistory.entries.first?.id {
                                Text("Latest")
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
            .navigationTitle("What’s New")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closeVersionHistory")
                }
            }
        }
    }
}
