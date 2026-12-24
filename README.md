# MacCleaner

MacCleaner is a native, offline macOS storage management app built with Swift and SwiftUI. It combines a home-folder analyzer with cautious cleanup review, an application manager, a developer-cache catalog, and local cleanup history.

## Requirements

- Apple Silicon or Intel Mac running macOS 14 or later
- Swift 6.0 or later and the matching macOS SDK from Xcode Command Line Tools

The project uses Swift Package Manager. It has no third-party packages, backend, telemetry, network dependency, simulator, or full Xcode IDE requirement.

## Build and run

```sh
swift build
swift run
swift test
```

To create a standalone application bundle:

```sh
Scripts/build-app.sh
```

The script creates `dist/MacCleaner.app`, includes its local rule catalog, adds an icon and metadata, and applies an ad-hoc signature. Install it by dragging it into `/Applications`, or use:

```sh
ditto dist/MacCleaner.app /Applications/MacCleaner.app
open /Applications/MacCleaner.app
```

The bundle is not notarized or Developer ID signed. If macOS warns on first launch, Control-click the locally built app and choose **Open**.

## Included functionality

- Real system-volume capacity and utilization, home-folder category totals, and a largest-folder summary.
- Expandable home-folder analysis with search, sorting, hidden items, progress, cancellation, file and directory sizes, Finder reveal, and path copy.
- Configurable large-file discovery. Results are informational and are not offered for automatic cleanup.
- Local exact-path rules for known browser, app, package-manager, and developer caches and logs. Candidates are never selected automatically.
- Application bundle size and bundle-identifier-associated data review. App bundles and associated data are separate choices.
- Read-only possible-orphan suggestions and locally stored cleanup history.
- User exclusions, protected paths, appearance, scan preferences, and a Permissions section with best-effort access reporting and a Privacy & Security shortcut.

## Known limits

Cleanup only offers specific cataloged paths and eligible generated caches. Broad updater-download cleanup, operating-system temporary folders, arbitrary app caches, Python virtual environments inside projects, and unknown locations are left alone. Docker data, Android SDKs and emulators, Xcode archives and simulators, editor and AI-tool state, credentials, source code, and databases are protected where cataloged or detected. Orphan detection uses exact bundle identifiers from apps directly under `/Applications` and `~/Applications`; results are suggestions and can be false positives. Full Disk Access remains optional, so protected macOS folders may be inaccessible.

Home-folder scans retain at most 100,000 entries; larger scans are marked partial. Individual directory measurements also stop at 100,000 entries and become ineligible for cleanup if incomplete. Large result lists are bounded and prepared off the main thread. Permission reporting is based on observed access errors and cannot confirm Full Disk Access state.

Storage totals are estimates: APFS clones, sparse files, permissions, and changing files can affect measured sizes. See [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md), [Docs/RULE_ENGINE.md](Docs/RULE_ENGINE.md), [Docs/SAFETY.md](Docs/SAFETY.md), and [Docs/ROADMAP.md](Docs/ROADMAP.md).
