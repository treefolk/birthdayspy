# Project workflow

- Use minor version increments for new features (for example, 1.4). Reserve the third version component for bug fixes (for example, 1.4.1).

- Whenever the app version is bumped, add a short user-facing description to the top of `VersionHistory.entries` in `HappyBirthdayTracker/Features/VersionHistoryView.swift`. Preserve every older version and keep the latest first.
- Keep `MARKETING_VERSION` consistent across project configurations. The latest history entry must match the app version.
- End each task response with a concise summary of changes, validation, app version, and commit/working-tree status as applicable. Include the full repository size measured with `du -sh .`, including `.git`.
