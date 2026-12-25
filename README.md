# BirthdaySpy

A small native iPhone and iPad app for keeping birthdays and receiving local reminders. All app data is stored on the device. No accounts, network APIs, analytics, advertising, or third-party dependencies.

## Requirements

- Xcode 16.2 or later with an iOS simulator runtime.
- A macOS version supported by your Xcode installation (Xcode 16.2 supports Sonoma 14.5 and later).
- iOS 18 or later on devices.
- A newer toolchain meeting Apple's current submission requirements is needed for App Store distribution; Xcode 16.2 is suitable for local development.

## Architecture and date policy

- `HappyBirthdayTracker/App`: app entry point and app lifecycle.
- `Domain`: Foundation-only birthday validation, next occurrence, upcoming age, ordering, and reminder planning.
- `Persistence`: SwiftData `Birthday` with UUID, name, day, month, and optional year and optional birth hour/minute. Calculated ages are never stored.
- `Features`: native SwiftUI birthday list, form, and settings.
- `Notifications`: local settings and notification reconciliation.
- `HappyBirthdayTrackerTests`: deterministic business and persistence tests.
- `HappyBirthdayTrackerUITests`: focused user journeys using isolated test storage.

The Settings screen includes a background gallery with the plain background option, the Psytrance artwork (the default), and the option to add your own photo. Custom photos can be replaced or removed and are saved locally. The selection is stored locally and applied to the list, forms, and settings. Text is light on dark artwork and dark on light artwork; custom photos are classified by average brightness. Bundled copies are JPEG-optimized while the original generated PNG files remain in `Backgrounds/` for future design work.

Open **Settings → Language** to switch between English (the default, regardless of device language) and Ukrainian. The choice is saved on the device and applies immediately to app menus, dates, validation, accessibility labels, version history, and reminder notifications. Changing language refreshes pending reminders without changing their schedule. Names, notes, custom group names, and backup payloads remain unchanged; built-in Family/Friends labels are translated only for display. System-owned permission prompts and pickers follow iOS language settings.

Tap the question mark beside Settings to open **What’s New**, which lists every app version with the latest first. Whenever `MARKETING_VERSION` is bumped, add a short entry at the top of `VersionHistory.entries` in `HappyBirthdayTracker/Features/VersionHistoryView.swift`. A unit test checks that the latest entry matches the app version, versions are unique and ordered, and descriptions are present.

Birthdays use the Gregorian calendar and current device time zone, even if the device uses another display calendar. February 29 is observed on February 28 in non-leap years. The original month/day remains stored and displayed. “Turns N” refers to the next birthday, including today. Unknown birth years produce no age label. Future birth dates are rejected. Birth time is optional, uses 24-hour hour/minute fields, and is stored as recorded without time-zone conversion. It does not change birthday ordering, age calculation, or reminder schedules. Turn off Include birth time to remove a saved time. Each birthday can also have an optional multiline note. Tap a birthday to add, edit, or clear its note; the list shows a two-line preview. Each birthday can belong to one group: Family, Friends, a custom group, or No group. Create groups from the birthday form; Save commits the group and assignment, while Cancel discards drafts. Use the group filter above the list to show one group or everyone. New birthdays inherit the currently selected group filter. Custom groups remain available when empty.

## Running locally

1. Clone your repository (`git clone <your-repository-url>`) and enter its directory.
2. Open `HappyBirthdayTracker.xcodeproj` in Xcode.
3. Choose the **HappyBirthdayTracker** scheme and an available iPhone simulator.
4. Choose **Product → Build** (⌘B).
5. Choose **Product → Run** (⌘R).

If command-line tools point to an older installation, run:

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -runFirstLaunch
xcodebuild -version
xcrun simctl list devices available
```

Install an iOS runtime in Xcode Settings → Components if no iPhone simulator is available.

## Running on an iPhone

1. Connect and trust your iPhone. Enable Developer Mode on the phone if Xcode requests it.
2. Add your Apple Account in Xcode Settings → Accounts.
3. Select the app target → Signing & Capabilities, keep automatic signing enabled, and select your development team.
4. Replace `com.example.HappyBirthdayTracker` with a unique reverse-DNS bundle identifier you control.
5. Select the connected iPhone as the run destination and press ⌘R.

No signing credentials or team identifiers are committed. A personal team can be used for local testing, subject to Apple's provisioning restrictions. Device debugging support depends on the Xcode and iOS versions; update your toolchain if necessary.

## Running tests

In Xcode, choose the HappyBirthdayTracker scheme and an iPhone simulator. **Product → Test** (⌘U) runs all tests. In the Test navigator (⌘6), use the play button beside `HappyBirthdayTrackerTests` or `HappyBirthdayTrackerUITests` to run only that suite.

From the repository directory:

```sh
# Replace the destination name if needed; list choices with xcrun simctl list devices available.
xcodebuild test -project HappyBirthdayTracker.xcodeproj \
  -scheme HappyBirthdayTracker \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -parallel-testing-enabled NO

# Unit and persistence tests only
xcodebuild test -project HappyBirthdayTracker.xcodeproj \
  -scheme HappyBirthdayTracker \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -only-testing:HappyBirthdayTrackerTests -parallel-testing-enabled NO

# UI tests only
xcodebuild test -project HappyBirthdayTracker.xcodeproj \
  -scheme HappyBirthdayTracker \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -only-testing:HappyBirthdayTrackerUITests -parallel-testing-enabled NO
```

Tests use fixed reference dates rather than the system clock for business logic. Simulator tests require access to CoreSimulator and may need to run outside a restrictive shell sandbox.

Run `python3 Scripts/check-localizations.py` to check that every app localization key has a nonempty Ukrainian translation with matching placeholders. `Scripts/verify.sh` runs this check before the test suites. Ukrainian countdown and reminder labels use the appropriate day form (for example, «21 день», «22 дні», and «25 днів»); Background is displayed as «Фон».

## Reminders and permissions

Open **Settings → Enable Reminders** to request notification access. The app asks only after this action. If access is denied, birthdays remain usable and Settings offers a link to iOS Settings. You can configure any unique whole-day offsets from 0 through 365 and a default time; defaults are on the birthday and 1 day before, at 09:00. Reminder priority is personal → group → global: only the highest-priority configured schedule applies, including its days and time. Configure groups in Settings → Group reminders. Each birthday inherits its group’s custom schedule when available, otherwise global defaults; a personal custom schedule overrides both. Removing every global offset disables global reminders; custom group and personal schedules continue. An empty custom group schedule disables inherited reminders for its members, while personal overrides still apply. Removing every custom offset disables reminders only for that birthday.

The planner considers birthdays in the current and following two calendar years, selects the nearest **60** future reminders globally, and submits one-time calendar triggers. This avoids incorrect leap-day recurrence, stale ages, and overrunning the notification budget. Request IDs contain the birthday UUID, occurrence year, and offset. Every save, delete, setting change, app activation, and significant clock/time-zone change reconciles the queue. Unchanged requests are retained; changed requests replace the same identifier, and scheduling failures report the remaining queue. Reconciliation is serialized so overlapping changes cannot leave an older queue installed last.

**Open the app regularly to replenish reminders.** iOS does not run the app automatically when a local reminder fires. With many birthdays or offsets, the queue may cover less than a year; Settings shows the last queued reminder and whether the budget was reached. An app that remains closed indefinitely cannot guarantee reminders every year. No unreliable background refresh is promised. After traveling, reopen the app to reschedule at the chosen local time; until then queued requests retain their previously calculated instants.

Scheduling uses calendar-day subtraction, never a fixed number of seconds per day. Missing times during spring-forward move to the next valid time. Repeated times during fall-back use the first occurrence. These instants are encoded in UTC to keep the selected DST behavior unambiguous.

## Testing notifications locally

Use an ordinary Debug run, not a UI test run:

1. Run the app and open Settings.
2. Tap **Enable Reminders** and allow notifications.
3. Under **Developer testing**, tap **Send Test Notification in 10 Seconds**.
4. Immediately go to the simulator/device Home screen. The preview should arrive after approximately 10 seconds. Notifications are not presented as banners while this app is in the foreground.
5. For an end-to-end birthday test, add a birthday for **today**, add a **0-day** reminder, and set notification time a few minutes ahead. Check the scheduled count, then background the app.
6. Edit/delete that birthday or remove its offset, then verify the scheduled count updates. A deleted birthday’s pending reminders are removed during reconciliation.

Focus, Scheduled Summary, and iOS notification settings can delay or suppress presentation. Verify delivery on a physical iPhone before distribution. The quick preview UI, preview scheduling method, and UI-test launch switch are all compiled only under `#if DEBUG` and are absent from Release builds. Repeated preview taps replace the same preview request instead of accumulating requests.

UI tests use an in-memory SwiftData store and a separate settings suite, and disable notification operations. They do not erase your normal app data or interact with the system permission prompt.

## Privacy and App Store preparation

The app does not make network requests, enable CloudKit, read Contacts, or request tracking permission. SwiftData is explicitly configured with no CloudKit database. Reminder settings use the app’s own UserDefaults domain. `PrivacyInfo.xcprivacy` declares no tracking or collected data and includes the app-only UserDefaults API reason. Normal operating-system backups remain controlled by the device owner; the app implements no synchronization or remote storage.

Before publishing, replace the placeholder bundle ID, choose your signing team, review the icon and store listing, provide support/privacy URLs, and validate an archive using a currently accepted Xcode/SDK. No credentials are included. See [Apple’s submission requirements](https://developer.apple.com/news/upcoming-requirements/) and [required-reason API documentation](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype).

## Current MVP limitations

- No iCloud, CloudKit, Contacts import, user accounts, or cross-device synchronization.
- Global reminder days and time apply by default. Open a birthday → Reminders to turn off Use group reminders (or Use global reminders when no group schedule is configured) and add or remove days (0–365) or choose a notification time for that person. Removing every custom reminder disables reminders only for that birthday. Turn inheritance back on to follow the group schedule, or global defaults if the group has none. Save the birthday to apply changes; Cancel discards them.
- No widgets, watch app, sharing, backend, push notifications, analytics, ads, or paid features.
- Reminder replenishment requires reopening the app; delivery is ultimately controlled by iOS.
- Gregorian birthday entry with English (default) and Ukrainian app text. Switch the display language in Settings → Language; names, notes, and custom group names retain their original text.
- Settings → Export Backup saves a versioned JSON file containing birthdays, stable IDs, optional birth years and times, notes, groups, group reminder schedules, custom personal reminders, and photos. New exports use backup version 6; versions 1–5 remain importable without group reminder overrides. Versions 1–4 have ungrouped birthdays. Versions 1–3 use global reminders. Versions 1 and 2 have no note, and version 1 has unknown birth times. Older app versions cannot import version 6 backups. Group schedules restore for new groups and unused default groups; saved preferences and groups already assigned to local birthdays retain their existing settings. Custom groups, including empty groups, are restored and merged by name without case sensitivity. Import Backup validates the entire file (100 MB maximum), then previews additions and skipped duplicates before confirmation. File reading, JSON processing, and photo validation run off the UI thread with progress feedback. Matching IDs, or matching names (case-insensitive with surrounding whitespace removed) plus day/month/year, are skipped. The first matching entry in a file wins. Existing entries and photos are never overwritten. Imports save together and refresh reminders using the current reminder settings. Global reminder defaults and appearance settings are not included. Personal and group custom reminders, including explicitly disabled reminders, are preserved for newly imported entries and groups.
- Backup files are not encrypted. Choose a trusted location in Files; the app never uploads them. Uninstalling the app removes its local data, so export first if you need to restore later.

## Verification

Latest verification (December 25, 2026; version 1.10): Xcode 26.3 with iPhone 16 Pro and iPad Pro 11-inch (M4) simulators running iOS 18.3.1:

- All 217 Ukrainian translations were reviewed. The automated catalog audit covers all 214 app keys and checks nonempty translations and matching placeholders. Background is translated as «Фон» in both Settings and the picker title.
- 81 unit/integration tests passed, including eight localization tests for the English default, persisted language selection, translation placeholders, dates/validation/history, unchanged backup payloads, notification text, and Ukrainian day-count agreement (including 11–14 and 21/22/25).
- All 13 existing iPhone UI journeys passed. The new language journey passed on iPhone and iPad: switch to Ukrainian, relaunch, add a birthday with an unchanged name/note, check translated groups/history/background controls, and switch back to English without changing saved input.
- The iPad-only Settings portrait/landscape test passed on iPad (it is skipped on iPhone).
- An initial iPad language test missed Save while the sheet was moving after keyboard input. Added a stable-position wait and successfully reran the journey.
- Version 1.10 Release build succeeded for a generic iOS Simulator. Existing unreachable Debug-branch warnings remain; notification delivery on physical devices was not tested.
- Release binary excludes the Debug-only UI test launch arguments; developer notification controls remain behind `#if DEBUG`.

For local verification, run `./Scripts/verify.sh`. Override `DESTINATION` if your simulator has a different name. Physical-device signing and real notification delivery should be checked on your own iPhone before publishing.

Settings opens across the full app window on iPad, in portrait and landscape, so more controls and text fit onscreen. On iPhone it retains its native sheet presentation.
