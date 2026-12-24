import Foundation
import MacCleanerCore
import Testing

@Test func scansHomeFoldersInDescendingSizeAndSkipsSymbolicLinks() async throws {
    let fileManager = FileManager.default
    let temporaryRoot = try makeTemporaryDirectory()
    defer { try? fileManager.removeItem(at: temporaryRoot) }

    let home = temporaryRoot.appendingPathComponent("home", isDirectory: true)
    let outside = temporaryRoot.appendingPathComponent("outside", isDirectory: true)
    let large = home.appendingPathComponent("Large", isDirectory: true)
    let small = home.appendingPathComponent("Small", isDirectory: true)
    let nested = large.appendingPathComponent("Nested", isDirectory: true)
    try fileManager.createDirectory(at: nested, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: small, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: outside, withIntermediateDirectories: true)

    let largeFile = nested.appendingPathComponent("large.bin")
    try randomData(count: 2_000_000).write(to: largeFile)
    try fileManager.linkItem(at: largeFile, to: nested.appendingPathComponent("large-hard-link.bin"))
    try randomData(count: 300_000).write(to: small.appendingPathComponent("small.bin"))
    try randomData(count: 2_000_000).write(to: outside.appendingPathComponent("external.bin"))
    try fileManager.createSymbolicLink(
        at: nested.appendingPathComponent("external-link"),
        withDestinationURL: outside
    )
    try randomData(count: 64).write(to: home.appendingPathComponent(".hidden-note"))

    let result = try await HomeDirectoryScanner().scanHomeDirectory(at: home)

    #expect(result.directories.map(\.name) == ["Large", "Small"])
    #expect(result.directories[0].allocatedBytes > result.directories[1].allocatedBytes)
    #expect(result.directories[0].fileCount == 1)
    #expect(result.directories[0].allocatedBytes < 2_000_000 + 1_000_000)
    #expect(result.entries.first(where: { $0.name == ".hidden-note" })?.isHidden == true)
    #expect(result.entries.first(where: { $0.name == ".hidden-note" })?.category == .hiddenItems)
    #expect(result.entries.first(where: { $0.name == "external-link" })?.kind == .symbolicLink)
    #expect(result.entries.first(where: { $0.name == "large.bin" })?.parentPath == nested.standardizedFileURL.path)
    #expect(result.entries.first(where: { $0.name == "large.bin" })?.logicalBytes == 2_000_000)
    #expect(!result.entries.contains(where: { $0.path == outside.appendingPathComponent("external.bin").path }))
    #expect(result.issues.isEmpty)
}

@Test func classifiesCommonHomeFolderCategories() {
    #expect(StorageCategory.classify(relativePath: "Documents/notes.txt") == .personalFiles)
    #expect(StorageCategory.classify(relativePath: "Library/Caches/App/data") == .applicationData)
    #expect(StorageCategory.classify(relativePath: ".npm/_cacache") == .developerTools)
    #expect(StorageCategory.classify(relativePath: ".ssh/id_ed25519") == .hiddenItems)
}

@Test func localCleanupRuleCatalogProtectsPersistentDeveloperData() throws {
    let rules = try CleanupRuleCatalog.load()
    #expect(rules.contains(where: { $0.id == "cache.npm" && $0.cleanupEligible }))
    #expect(rules.contains(where: { $0.id == "data.docker.vm" && !$0.cleanupEligible && $0.protected }))
    #expect(rules.contains(where: { $0.id == "data.claude.vm" && !$0.cleanupEligible && $0.protected }))
    #expect(rules.contains(where: { $0.id == "data.codex" && !$0.cleanupEligible && $0.protected }))
    #expect(rules.contains(where: { $0.id == "data.python.virtual-environments" && !$0.cleanupEligible }))
}

@Test func installedApplicationScannerFindsBundleAndAssociatedDataByIdentifier() async throws {
    let fileManager = FileManager.default
    let root = try makeTemporaryDirectory()
    defer { try? fileManager.removeItem(at: root) }
    let home = root.appendingPathComponent("home", isDirectory: true)
    let applications = root.appendingPathComponent("Applications", isDirectory: true)
    let app = applications.appendingPathComponent("Sample.app", isDirectory: true)
    let contents = app.appendingPathComponent("Contents", isDirectory: true)
    let caches = home.appendingPathComponent("Library/Caches/com.example.sample", isDirectory: true)
    try fileManager.createDirectory(at: contents, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: caches, withIntermediateDirectories: true)
    let info: [String: Any] = [
        "CFBundleIdentifier": "com.example.sample",
        "CFBundleName": "Sample App",
        "CFBundleDisplayName": "Sample App"
    ]
    let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    try plist.write(to: contents.appendingPathComponent("Info.plist"))
    try randomData(count: 32_000).write(to: app.appendingPathComponent("Contents/sample.bin"))
    try randomData(count: 256).write(to: caches.appendingPathComponent("cache.bin"))

    let result = await InstalledApplicationScanner().scan(
        roots: [applications],
        homeDirectory: home
    )

    let application = try #require(result.applications.first)
    #expect(result.applications.count == 1)
    #expect(application.name == "Sample App")
    #expect(application.bundleIdentifier == "com.example.sample")
    #expect(application.size.logicalBytes >= UInt64(32_000))
    #expect(application.associatedData.contains(where: { $0.path == caches.path }))
}

@Test func cleanupCandidatesWithSourceCodeContentsRemainProtected() async throws {
    let fileManager = FileManager.default
    let home = try makeTemporaryDirectory()
    defer { try? fileManager.removeItem(at: home) }
    let npmCache = home.appendingPathComponent(".npm/_cacache", isDirectory: true)
    try fileManager.createDirectory(at: npmCache, withIntermediateDirectories: true)
    try Data([1, 2, 3]).write(to: npmCache.appendingPathComponent("payload.bin"))
    try Data("let userCode = true".utf8).write(to: npmCache.appendingPathComponent("UserSource.swift"))

    let result = try await CleanupCandidateScanner().scan(at: home)
    let candidate = try #require(result.candidates.first(where: { $0.path == npmCache.path }))
    #expect(!candidate.canBeSelected)
    #expect(candidate.size.issues.contains(where: { $0.path.hasSuffix("UserSource.swift") }))

    let hiddenItemsExcluded = try await CleanupCandidateScanner().scan(at: home, includeHiddenItems: false)
    #expect(!hiddenItemsExcluded.candidates.contains(where: { $0.path == npmCache.path }))
}

@Test func protectedCleanupLocationsAreNotMeasuredAndDuplicateRulesAreDeduplicated() async throws {
    let fileManager = FileManager.default
    let home = try makeTemporaryDirectory()
    defer { try? fileManager.removeItem(at: home) }
    let protectedPath = home.appendingPathComponent("Library/Application Support/Amazon Q", isDirectory: true)
    try fileManager.createDirectory(at: protectedPath, withIntermediateDirectories: true)
    try randomData(count: 10_000).write(to: protectedPath.appendingPathComponent("session.db"))

    let result = try await CleanupCandidateScanner().scan(at: home)
    let matches = result.candidates.filter { $0.path == protectedPath.path }
    #expect(matches.count == 1)
    #expect(matches[0].rule.protected)
    #expect(!matches[0].sizeIsMeasured)
    #expect(!matches[0].canBeSelected)
}

@Test func regenerableCachePolicyAllowsCacheDatabaseButKeepsSourceAndCredentialsProtected() async throws {
    let fileManager = FileManager.default
    let home = try makeTemporaryDirectory()
    defer { try? fileManager.removeItem(at: home) }
    let npmCache = home.appendingPathComponent(".npm/_cacache", isDirectory: true)
    try fileManager.createDirectory(at: npmCache, withIntermediateDirectories: true)
    try Data([1, 2, 3]).write(to: npmCache.appendingPathComponent("cache-index.db"))

    let databaseResult = try await CleanupCandidateScanner().scan(at: home)
    let databaseCandidate = try #require(databaseResult.candidates.first(where: { $0.path == npmCache.path }))
    #expect(databaseCandidate.canBeSelected)
    #expect(databaseCandidate.size.issueCounts.protectedContent == 0)

    try Data("print('retained source')".utf8).write(to: npmCache.appendingPathComponent("helper.py"))
    let sourceResult = try await CleanupCandidateScanner().scan(at: home)
    let sourceCandidate = try #require(sourceResult.candidates.first(where: { $0.path == npmCache.path }))
    #expect(!sourceCandidate.canBeSelected)
    #expect(sourceResult.issueCounts.protectedContent > 0)
    #expect(sourceResult.issues.contains(where: { $0.path.hasSuffix("helper.py") && $0.kind == .protectedContent }))

    try fileManager.removeItem(at: npmCache.appendingPathComponent("helper.py"))
    try Data([7, 8, 9]).write(to: npmCache.appendingPathComponent("id_ed25519"))
    let credentialResult = try await CleanupCandidateScanner().scan(at: home)
    let credentialCandidate = try #require(credentialResult.candidates.first(where: { $0.path == npmCache.path }))
    #expect(!credentialCandidate.canBeSelected)
    #expect(credentialResult.issues.contains(where: { $0.path.hasSuffix("id_ed25519") && $0.kind == .protectedContent }))
}

@Test func scannerHonorsExcludedPathsAndHiddenPreference() async throws {
    let fileManager = FileManager.default
    let home = try makeTemporaryDirectory()
    defer { try? fileManager.removeItem(at: home) }
    let excluded = home.appendingPathComponent("Excluded", isDirectory: true)
    let visible = home.appendingPathComponent("Visible", isDirectory: true)
    try fileManager.createDirectory(at: excluded, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: visible, withIntermediateDirectories: true)
    try randomData(count: 128).write(to: excluded.appendingPathComponent("file.dat"))
    try randomData(count: 128).write(to: visible.appendingPathComponent(".hidden-file"))

    let result = try await HomeDirectoryScanner().scanHomeDirectory(
        at: home,
        excludedPaths: [excluded.path],
        includeHiddenItems: false
    )

    #expect(!result.entries.contains(where: { $0.path.hasPrefix(excluded.path) }))
    #expect(!result.entries.contains(where: { $0.name == ".hidden-file" }))
    #expect(result.entries.contains(where: { $0.name == "Visible" }))
}

@Test func cleanupPathValidatorAllowsOnlyReviewedUnprotectedPaths() throws {
    let fileManager = FileManager.default
    let testRoot = URL(fileURLWithPath: fileManager.currentDirectoryPath)
        .appendingPathComponent(".build/MacCleanerSafetyTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? fileManager.removeItem(at: testRoot) }

    let cache = testRoot.appendingPathComponent("cache", isDirectory: true)
    let outside = testRoot.appendingPathComponent("outside", isDirectory: true)
    try fileManager.createDirectory(at: cache, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: outside, withIntermediateDirectories: true)
    try Data([1, 2, 3]).write(to: cache.appendingPathComponent("cache.data"))

    let validator = CleanupPathValidator()
    let safeURL = try validator.validate(
        path: cache.path,
        approvedPath: cache.path,
        allowedRoot: testRoot.path
    )
    #expect(safeURL.path == cache.path)

    do {
        _ = try validator.validate(
            path: outside.path,
            approvedPath: outside.path,
            allowedRoot: cache.path
        )
        Issue.record("A path outside the approved root was accepted.")
    } catch is CleanupPathValidator.ValidationError {
        // Expected: the candidate is not inside the approved root.
    }

    do {
        _ = try validator.validate(
            path: cache.path,
            approvedPath: cache.path,
            allowedRoot: testRoot.path,
            protectedPaths: [cache.path]
        )
        Issue.record("A user-protected path was accepted.")
    } catch is CleanupPathValidator.ValidationError {
        // Expected: user-protected paths cannot be moved to Trash.
    }

    try Data([4, 5, 6]).write(to: cache.appendingPathComponent("id_ed25519"))
    do {
        _ = try validator.validate(
            path: cache.path,
            approvedPath: cache.path,
            allowedRoot: testRoot.path
        )
        Issue.record("A directory containing credential-like data was accepted.")
    } catch is CleanupPathValidator.ValidationError {
        // Expected: known credential names block moving the containing folder.
    }

    let sourceFolder = testRoot.appendingPathComponent("source-cache", isDirectory: true)
    try fileManager.createDirectory(at: sourceFolder, withIntermediateDirectories: true)
    try Data("let source = true".utf8).write(to: sourceFolder.appendingPathComponent("Source.swift"))
    do {
        _ = try validator.validate(
            path: sourceFolder.path,
            approvedPath: sourceFolder.path,
            allowedRoot: testRoot.path
        )
        Issue.record("A directory containing source code was accepted.")
    } catch is CleanupPathValidator.ValidationError {
        // Expected: source code is never included in a cleanup target.
    }

    let cacheWithDatabase = testRoot.appendingPathComponent("reviewed-cache", isDirectory: true)
    try fileManager.createDirectory(at: cacheWithDatabase, withIntermediateDirectories: true)
    try Data([1, 2, 3]).write(to: cacheWithDatabase.appendingPathComponent("cache.db"))
    let reviewedCacheURL = try validator.validate(
        path: cacheWithDatabase.path,
        approvedPath: cacheWithDatabase.path,
        allowedRoot: testRoot.path,
        contentPolicy: .regenerableCache
    )
    #expect(reviewedCacheURL.path == cacheWithDatabase.path)
    try Data([7, 8, 9]).write(to: cacheWithDatabase.appendingPathComponent("cache.data"))
    do {
        _ = try validator.validate(
            path: cacheWithDatabase.path,
            approvedPath: cacheWithDatabase.path,
            allowedRoot: testRoot.path,
            contentPolicy: .regenerableCache,
            maximumInspectedEntries: 1
        )
        Issue.record("A cache was accepted after the safety inspection stopped early.")
    } catch CleanupPathValidator.ValidationError.inspectionLimit {
        // Expected: incomplete inspection fails closed.
    }

    let conservativeDatabase = testRoot.appendingPathComponent("persistent-data", isDirectory: true)
    try fileManager.createDirectory(at: conservativeDatabase, withIntermediateDirectories: true)
    try Data([4, 5, 6]).write(to: conservativeDatabase.appendingPathComponent("account.db"))
    do {
        _ = try validator.validate(
            path: conservativeDatabase.path,
            approvedPath: conservativeDatabase.path,
            allowedRoot: testRoot.path,
            contentPolicy: .conservative
        )
        Issue.record("A database in a conservative location was accepted.")
    } catch is CleanupPathValidator.ValidationError {
        // Expected: persistent database contents remain protected.
    }

    let link = testRoot.appendingPathComponent("cache-link")
    try fileManager.createSymbolicLink(at: link, withDestinationURL: outside)
    do {
        _ = try validator.validate(
            path: link.path,
            approvedPath: link.path,
            allowedRoot: testRoot.path
        )
        Issue.record("A symbolic link was accepted for cleanup.")
    } catch is CleanupPathValidator.ValidationError {
        // Expected: cleanup never follows a symbolic link.
    }
}

@Test func homeScanCapsStoredEntriesAndMarksPartialResults() async throws {
    let fileManager = FileManager.default
    let home = try makeTemporaryDirectory()
    defer { try? fileManager.removeItem(at: home) }
    let folder = home.appendingPathComponent("Folder", isDirectory: true)
    try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    for index in 0..<12 {
        try Data([UInt8(index)]).write(to: folder.appendingPathComponent("item-\(index).dat"))
    }

    let result = try await HomeDirectoryScanner().scanHomeDirectory(at: home, maximumEntries: 5)
    #expect(result.entries.count == 5)
    #expect(result.isPartial)
    #expect(result.entryLimit == 5)
}

@Test func sizeMeasurementLimitMarksTheResultUnclassified() async throws {
    let fileManager = FileManager.default
    let folder = try makeTemporaryDirectory()
    defer { try? fileManager.removeItem(at: folder) }
    for index in 0..<8 {
        try Data([UInt8(index)]).write(to: folder.appendingPathComponent("item-\(index).dat"))
    }

    let result = try await FileSystemSizeReader().measure(at: folder, maximumEntries: 3)
    #expect(result.isPartial)
    #expect(result.entryLimit == 3)
    #expect(result.issueCounts.unclassified == 1)
}

@Test func scanIssueCountsKeepPermissionAndProtectionCategoriesSeparate() {
    var counts = ScanIssueCounts()
    counts.record(.permissionRestricted, count: 3)
    counts.record(.protectedContent, count: 7)
    counts.record(.readError, count: 2)
    counts.record(.unclassified)

    #expect(counts.permissionRestricted == 3)
    #expect(counts.protectedContent == 7)
    #expect(counts.readErrors == 2)
    #expect(counts.unclassified == 1)
    #expect(counts.total == 13)
}

@Test func scanCanBeCancelled() async throws {
    let fileManager = FileManager.default
    let temporaryRoot = try makeTemporaryDirectory()
    defer { try? fileManager.removeItem(at: temporaryRoot) }

    let home = temporaryRoot.appendingPathComponent("home", isDirectory: true)
    try fileManager.createDirectory(
        at: home.appendingPathComponent("Folder", isDirectory: true),
        withIntermediateDirectories: true
    )

    let startGate = AsyncStream<Void>.makeStream()
    let cancellationBox = ScanCancellationBox()
    let scanTask = Task {
        for await _ in startGate.stream { break }
        return try await HomeDirectoryScanner().scanHomeDirectory(at: home) { _ in
            cancellationBox.cancelScan()
        }
    }
    cancellationBox.setCancellation { scanTask.cancel() }
    startGate.continuation.yield(())
    startGate.continuation.finish()

    do {
        _ = try await scanTask.value
        Issue.record("The scan completed after it was cancelled.")
    } catch is CancellationError {
        // Expected: cancellation is surfaced to the caller.
    } catch {
        Issue.record("Unexpected scan error: \(error)")
    }
}

private final class ScanCancellationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var cancellation: (@Sendable () -> Void)?

    func setCancellation(_ action: @escaping @Sendable () -> Void) {
        lock.lock()
        cancellation = action
        lock.unlock()
    }

    func cancelScan() {
        lock.lock()
        let action = cancellation
        lock.unlock()
        action?()
    }
}

private func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("MacCleanerTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func randomData(count: Int) -> Data {
    Data((0..<count).map { _ in UInt8.random(in: UInt8.min...UInt8.max) })
}
