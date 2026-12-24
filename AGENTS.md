# Development instructions

- Keep the app native to macOS with Swift, SwiftUI, and Apple frameworks. Do not add a backend, telemetry, network calls, or third-party packages without a clear reason.
- Keep filesystem access in `MacCleanerCore` services, separate from SwiftUI views.
- Treat scanning as read-only. Do not add deletion or cleanup behavior until the cleanup phase is explicitly implemented with path validation, a preview, and user confirmation.
- Do not follow symbolic links during recursive traversal. Handle inaccessible paths as reported issues rather than fatal errors.
- Keep expensive traversal off the main actor, surface progress, and support cancellation.
- Preserve tests for scanner ordering, link handling, and cancellation. Use temporary directories and never scan or mutate real user data in tests.
- For changes, run `swift build` and `swift test` when the environment permits. A matching Swift toolchain and macOS SDK are required; document toolchain limitations instead of adding dependencies.
- Keep README and `Docs/` aligned with implemented behavior. Do not describe planned sections as functional features.
