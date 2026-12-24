# MacCleaner MVP status

## Completed

- [x] Native SwiftUI window and sidebar navigation
- [x] System volume total, used, and available capacity with utilization visualization
- [x] Home-folder scan, expandable file and directory tree, categories, search, sorting, hidden-item preferences, progress, cancellation, and Finder actions
- [x] Configurable large-file finder with size and name sorting
- [x] Local JSON cleanup catalog with known browser, app, package, and developer caches and logs
- [x] Category review, individual selection, size estimate, confirmation, path validation, and move to Trash
- [x] Protected development data catalog and local Swift Package `.build` discovery
- [x] Application bundle and associated app-data review; app and data selections remain separate
- [x] Read-only possible-orphan suggestions with reasons and Finder reveal
- [x] Local settings, exclusions, protected paths, appearance, and cleanup history
- [x] Permissions section with best-effort access reporting and Privacy & Security shortcut
- [x] Bounded scans and result lists, with long-running work moved off the UI thread
- [x] Safety regression coverage for protected paths, sensitive content, incomplete scans, and cleanup validation
- [x] macOS app bundle packaging script, icon, metadata, and install instructions

## Known follow-up work

- No broad updater-download cleanup, OS temporary-folder cleanup, or arbitrary app-cache detection; those paths are not sufficiently predictable for an exact safe allowlist.
- Python virtual environments inside projects are not automatically removed. Known global virtualenv directories are protected.
- Docker images and volumes, Android SDK/NDK/emulators, Xcode archives/simulators, editor state, AI-tool history, credentials, and toolchains are protected where cataloged.
- App discovery measures bundles directly under `/Applications` and `~/Applications`. Orphan detection uses bundle IDs from those roots and is a suggestion, not proof.
- The app bundle is ad-hoc signed for local use, not notarized or signed with a paid Developer ID certificate.
