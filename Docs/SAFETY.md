# Filesystem safety

Scans are read-only. Cleanup is limited to a local allowlist and requires explicit selection plus a confirmation dialog. MacCleaner asks Finder to move each selected item to Trash and never empties Trash or silently escalates privileges.

## Safeguards

- Cleanup candidates come from exact home-relative paths in `CleanupRules.json`, plus detected Swift Package `.build` entries. Unknown locations are not offered.
- Before each Trash operation, MacCleaner revalidates the exact approved path, its approved parent, user-protected paths, built-in protected locations, and all path components with `lstat`. It refuses symbolic links, system paths, credentials, source files, and project markers. Databases remain protected in conservative locations; a database inside a specifically cataloged regenerable cache may be included after the exact path is reviewed.
- Directory measurement and safety inspection use `lstat`; recursive scans skip symbolic-link descendants. Hard links are deduplicated within directory aggregates.
- Known protected locations are not recursively measured and are never selectable. Candidate measurements and final safety inspections cap at 100,000 entries; incomplete scans or inspections are unclassified and disabled. Permission restrictions, protected content, unclassified results, and actual read errors are reported separately. Detailed diagnostics are collapsed and sample-limited.
- App bundles and associated app data are separate choices. Application Support, preferences, containers, HTTP storage, and saved state are protected by default; only reviewed data with no sensitive-content findings can be selected.
- Large files and possible orphaned files are informational. MacCleaner does not offer them for cleanup.
- Cleanup results are recorded locally, one item at a time, including failures.
- Full Disk Access is optional. Settings explains how to grant it and relaunch the app. MacCleaner infers access limitations only from observed errors; no observed error does not prove access is enabled. MacCleaner does not request administrator privileges; inaccessible files remain unscanned.

## Limits

Path checks reduce risk but cannot eliminate every filesystem race between validation and Finder's Trash operation. Some credential, database, and source formats may not be recognized by name. Cache rules are exact allowlisted paths and do not imply that arbitrary caches or unknown locations are safe. Storage size is an estimate, especially with APFS clones, shared content, sparse files, permission limits, and files that change during a scan. Review Trash contents before emptying it manually.
