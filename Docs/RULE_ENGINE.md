# Cleanup rule engine

`Sources/MacCleanerCore/Resources/CleanupRules.json` is the offline catalog for named application and developer locations. `CleanupCandidateScanner` resolves each entry beneath the current home directory, applies excluded and protected settings, and measures eligible existing items. Rules use exact relative paths rather than globs. Duplicate exact target paths are processed once. Cataloged protected locations and locations overlapping a user-protected path are reported without recursively reading their contents.

Rules include:

- Stable ID, display name, associated application, and category.
- Exact home-relative paths.
- Description, risk, and cleanup consequences.
- Whether contents are regenerable and whether the owning app should be closed.
- Confirmation, protected status, and developer-tool classification.

Unknown and protected items are never eligible. A rule only identifies a candidate; it does not authorize cleanup. The UI shows the exact path, measured size when available, risk, and consequences. Verified regenerable browser, application, and package-cache paths may contain disposable database files; conservative developer and log locations keep databases protected. Credential and signing-key patterns and source code remain protected in content-inspected cleanup locations. Incomplete measurements are unclassified and disabled. Immediately before each Trash operation, the safety validator checks the approved path, allowed root, built-in and user protections, symbolic links, and the content policy for that exact rule.
