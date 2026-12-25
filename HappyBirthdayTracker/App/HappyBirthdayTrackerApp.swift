import SwiftUI
import SwiftData

@main
struct HappyBirthdayTrackerApp: App {
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.english.rawValue

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") && !ProcessInfo.processInfo.arguments.contains("--preserve-language") {
            UserDefaults.standard.removeObject(forKey: AppLanguage.storageKey)
        }
        #endif
    }
    @State private var container: ModelContainer?
    @State private var coordinator: ReminderCoordinator?
    @State private var backgroundSettings: BackgroundSettings?
    @State private var startupError: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let container, let coordinator, let backgroundSettings {
                    BirthdayListView(coordinator: coordinator)
                        .modelContainer(container)
                        .environment(backgroundSettings)
                } else if let startupError {
                    ContentUnavailableView {
                        Label(L("Couldn’t open birthdays"), systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(L("Your stored data has not been erased. {0}", String(describing: startupError)))
                    } actions: { Button(L("Try Again"), action: openStore) }
                } else {
                    ProgressView(L("Opening birthdays…")).task { openStore() }
                }
            }
            .tint(.indigo)
            .environment(\.locale, (AppLanguage(rawValue: appLanguage) ?? .english).locale)
        }
    }

    private func openStore() {
        do {
            var inMemory = false
            #if DEBUG
            inMemory = ProcessInfo.processInfo.arguments.contains("--ui-testing")
            #endif
            let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
            let store = try ModelContainer(for: Birthday.self, BirthdayCategory.self, configurations: configuration)
            store.mainContext.autosaveEnabled = false
            #if DEBUG
            if inMemory && ProcessInfo.processInfo.arguments.contains("--ui-testing-leap-day") {
                store.mainContext.insert(Birthday(value: .init(name: "Leap", day: 29, month: 2)))
                try store.mainContext.save()
            }
            #endif
            var defaults = UserDefaults.standard
            #if DEBUG
            if inMemory, let isolated = UserDefaults(suiteName: "HappyBirthdayTracker.UITests") {
                isolated.removePersistentDomain(forName: "HappyBirthdayTracker.UITests")
                defaults = isolated
            }
            #endif
            coordinator = ReminderCoordinator(context: store.mainContext, settings: ReminderSettings(defaults: defaults), disabled: inMemory)
            backgroundSettings = BackgroundSettings(
                defaults: defaults,
                customImageURL: inMemory ? FileManager.default.temporaryDirectory.appendingPathComponent("UITestBackground-\(UUID().uuidString).jpg") : nil
            )
            container = store
            startupError = nil
        } catch { startupError = error.localizedDescription }
    }
}
