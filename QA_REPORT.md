# Application testing report — October 6, 2026

## Confirmed findings

### P2 — “Next reminder” displays the latest queued reminder

`ReminderCoordinator.swift:48` assigns `plan.reminders.last?.fireDate` to `scheduledThrough`. `SettingsView.swift:74` displays this as “Next reminder.” The planner sorts dates in ascending order, so this is the final queued alert, not the next one.

Reproduction: use reference date October 6, 2026 (UTC), an October 20 birthday, and default offsets of 7 and 1 days at 09:00. Running the production planner yields October 13, 2026 as the first alert and October 19, 2028 as the value displayed by Settings.

Expected: display the first date as the next reminder; show the last date separately as queue coverage if needed. Add a test of the displayed status with multiple scheduled dates.

### P2 — Queue capacity warning is missing

The coordinator stores `isLimited`, but Settings never reads it. Users see “Reminders are on” even when later alerts have been excluded by the 60-request limit. The README explicitly promises a capacity indicator.

Reproduction: the production planner with 40 October 20 birthdays, default offsets, and reference date October 6, 2026 returns 60 reminders and `isLimited == true`. Settings renders no capacity warning. The last covered date is also mislabeled as the next reminder (above).

Expected: explain when the queue is full and show the coverage date so users know when to reopen the app.

### Test coverage defect — Several tests cannot detect application regressions

`testReminderPromptCopyIsConcise`, `testUpcomingBucketsHaveClearUrgencyLabels`, and `testReminderStatusUsesSimpleLanguage` compare literal values to identical literals. These tests never inspect application behavior or the UI and will pass if those screens or labels are removed.

Expected: replace these assertions with checks against actual rendered UI or relevant production behavior. The current UI suite disables notification operations, so it cannot catch either reminder-status finding above.

## Issue requiring further reproduction

### Photo selection can complete out of order

`BirthdayForm.swift:103–117` starts an untracked task for every photo selection. It does not cancel older loads or check that the selected item is still current before assigning `photoData`. Save also remains enabled while a load is pending.

Try selecting a slow-loading photo A, then photo B; if A completes last it can replace B. Removing an existing photo during a replacement load can also be undone by the pending task. Saving before loading completes can retain the old photo or no photo. This is supported by code inspection but has not been reproduced with Photos/iCloud in this test run.

Expected: cancel or ignore stale loads, make removal invalidate pending loads, and handle Save explicitly while loading.

## Scope

Existing simulator unit/integration and UI suites, Release simulator compilation, plus focused review of forms, photos, reminder planning, reconciliation, and Settings. No application implementation changes were made. Physical-device notification delivery and iCloud-backed photo loading were not tested.

## Verification results

- Xcode 16.2, iPhone 16 Pro simulator: 33 unit/integration tests passed; 3 UI tests passed; no failures.
- Release simulator build succeeded.
- Release compilation warns at `BirthdayForm.swift:146` that the photo Remove button references main-actor-isolated `photoData` from a Sendable closure. The compiler states this becomes an error in Swift 6 language mode; the current build still succeeds.
- Deterministic standalone execution of the production birthday calculator and reminder planner confirmed the date and capacity examples above.

## Applied fixes

- Settings now shows the earliest queued date as “Next reminder” and displays a queue-full warning with a separate coverage date.
- Photo loading cancels superseded tasks and ignores stale results, including results arriving after removal or dismissal. Save is disabled while loading, and a loading indicator is shown.
- Photo-picker labels capture a plain Boolean rather than actor-isolated state, resolving the reported compiler warning.
- Replaced the three literal-to-literal tests with coordinator and asynchronous photo regression tests. UI tests now check actual birthday sections, reminder prompt text, and the Update reminders action.

Final verification after fixes: all 33 unit/integration tests and 3 UI tests passed. Release simulator build succeeded with no compiler warnings. Physical-device Photos and notification delivery remain outside this run.

## Birthday backup and restore — October 6, 2026

Implemented Settings Export Backup / Import Backup using the system Files interface and versioned JSON with embedded photos. Import validates the whole file before preview or writing, rejects unsupported formats/versions, invalid names/dates/photos, and files above 100 MB. Preview lists additions and skipped duplicates. Confirmation rechecks duplicates against current storage, inserts additions in one save, rolls back on save failure, and reconciles reminders after success.

Duplicates match a stable UUID or name (case-insensitive, surrounding whitespace trimmed) plus month/day/optional year. Existing records and photos win; within a backup the first matching entry wins. Reminder/appearance settings are unchanged. The app makes no network requests; files are unencrypted and storage/sharing location is selected by the user.

Verification: 38 unit/integration tests passed, including five new backup tests for photo/ID/date round-trip, malformed and invalid files, duplicate handling and preservation, no-write preview and invalid import, confirmation-time rechecks, and reminder reconciliation. All four final simulator UI tests passed, including backup control visibility and file-picker cancellation. Final Release simulator build passed with no warnings. Full real-device Files-provider import/export and physical notification delivery were not exercised.
