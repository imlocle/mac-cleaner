# Architecture

MacCleaner separates the SwiftUI presentation layer from Foundation filesystem work. The `MacCleanerCore` target contains storage, cleanup catalog, application catalog, and scanning models and services so core behavior can be tested independently of the UI.

## Implemented components

- `StorageInfoService` reads total and free bytes for the system volume through `FileManager` filesystem attributes. `StorageUsage` derives used capacity and utilization.
- `HomeDirectoryScanner` returns a flat, parent-linked home-folder snapshot. It records files, directories, hidden-item flags, logical and allocated sizes, broad storage categories, and directory aggregates. Symbolic links are listed but not followed; hard links are deduplicated within each directory aggregate. The scan stops at 100,000 stored entries and marks the snapshot partial.
- `DashboardViewModel` owns the scan lifecycle, throttled progress, cancellation, capacity state, and user-facing errors. Filesystem traversal runs in a utility-priority detached task; published state is updated on the main actor. OSLog records elapsed scan time and result counts without file paths.
- `DirectoryBrowserViewModel` persists across sidebar navigation. It builds its parent index and visible rows off the main actor, sorts only when browser settings change, and caps visible results at 2,000 rows.
- `LargeFilesViewModel` persists across navigation, filters and sorts snapshots in a background task, and publishes at most 200 rows.
- `StorageCategory` classifies common home-folder roots with deterministic path rules. These broad labels describe storage; they do not imply that an item is safe to remove.
- `ContentView`, `DashboardView`, `DiskAnalyzerView`, and `LargeFilesView` provide native sidebar navigation, capacity and category summaries, the expandable analyzer, and a large-file list. The large-file view uses logical size so sparse files are visible, while rows show both logical and allocated size.
- `FinderActions` uses AppKit to reveal a selected path in Finder or copy its path to the pasteboard.
- `CleanupCandidateScanner` reads a bundled local JSON allowlist, deduplicates identical paths, and does not recursively measure protected or user-protected locations. The SwiftUI cleanup views require deliberate selection and confirmation; `CleanupService` validates and sends each item to Finder's Trash individually, then stores the result in local history.
- `CleanupPathValidator` checks exact approved paths, allowed roots, user and built-in protections, symbolic links, credentials, project markers, and source file names immediately before a Trash operation. Database files are allowed only for known regenerable cache rules; conservative locations still protect them.
- `InstalledApplicationScanner` reads bundle identifiers and sizes for application bundles directly under `/Applications` and `~/Applications`, then checks common Library data locations for exact matching identifiers.
- `OrphanedDataViewModel` compares selected bundle-like Library folder names with a lightweight installed bundle-ID lookup; it does not repeat the application size scan. It produces read-only suggestions and never offers deletion.
- `LocalSettingsStore` and `CleanupHistoryViewModel` store small preferences and the latest 500 cleanup records in UserDefaults.
- `Scripts/build-app.sh` assembles the executable, bundled cleanup catalog, metadata, and generated icon into `dist/MacCleaner.app`.

## Data flow

The dashboard reads system capacity when its view model is created. A user starts a scan explicitly. The scanner reports throttled progress and returns the snapshot or permission issues. The analyzer builds its visible hierarchy from that snapshot and never mutates scanned paths. Cleanup candidates are read separately from explicit catalog paths; protected locations are counted by rule without inspecting their contents, and selected items pass a second validation step immediately before being moved to Trash.

## Measurement limits

Directory totals use allocated blocks reported by `lstat`, rather than logical file length. This reflects sparse files better and avoids counting hard links twice within a displayed directory. APFS clone extents can still be shared between separate files, so the sum is an estimate of space associated with a folder, not a guarantee of uniquely reclaimable bytes. Category totals group immediate home-folder entries by deterministic path rules and are computed once per snapshot. System volume capacity is read separately and is the authoritative dashboard total. Directory and candidate measurement caps prevent unlimited in-memory snapshots; incomplete candidate measurements are classified as unclassified and cannot be selected. Permission reporting uses observed access errors as a best-effort signal and does not claim to know Full Disk Access state. Scan durations are available in the system log under the `MacCleaner` subsystem.
