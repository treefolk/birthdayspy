# Project workflow

- Whenever the app version is bumped, add a short user-facing description to the top of `VersionHistory.entries` in `HappyBirthdayTracker/Features/VersionHistoryView.swift`. Preserve every older version and keep the latest first.
- Keep `MARKETING_VERSION` consistent across project configurations. The latest history entry must match the app version.
- End each task response with a concise summary of changes, validation, app version, and commit/working-tree status as applicable. Include the full repository size measured with `du -sh .`, including `.git`.

- Cover each new feature with unit tests. After implementation, run the full existing unit and UI test suite to check for regressions. Report any failures or checks that could not run.
