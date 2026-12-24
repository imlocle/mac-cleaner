import Combine
import Foundation
import MacCleanerCore
import OSLog

@MainActor
final class CleanupViewModel: ObservableObject {
    @Published private(set) var candidates: [CleanupCandidate] = []
    @Published private(set) var issues: [ScanIssue] = []
    @Published private(set) var issueCounts = ScanIssueCounts()
    @Published private(set) var isScanning = false
    @Published private(set) var isCleaning = false
    @Published private(set) var progress: Double?
    @Published private(set) var progressPath: String?
    @Published private(set) var scanError: String?
    @Published private(set) var scanGeneration = 0
    @Published private(set) var cleanupGeneration = 0
    @Published private(set) var hasScanned = false
    @Published var selectedPaths: Set<String> = []
    @Published var isShowingConfirmation = false
    @Published private(set) var operationMessage: String?

    private let scanner = CleanupCandidateScanner()
    private let cleanupService = CleanupService()
    private let logger = Logger(subsystem: "MacCleaner", category: "CleanupScan")
    private var scanTask: Task<Void, Never>?
    private var invalidateAfterScan = false
    private var cachedSnapshot: DirectoryScanResult?

    var selectableCandidates: [CleanupCandidate] {
        candidates.filter(\.canBeSelected)
    }

    var selectedCandidates: [CleanupCandidate] {
        candidates.filter { selectedPaths.contains($0.path) && $0.canBeSelected }
    }

    var estimatedReclaimableBytes: UInt64 {
        totalBytes(selectableCandidates)
    }

    var selectedBytes: UInt64 {
        totalBytes(selectedCandidates)
    }

    func scan(using snapshot: DirectoryScanResult? = nil) {
        guard !isScanning else { return }
        let settings = LocalSettingsStore.load()
        let snapshotToUse = snapshot ?? cachedSnapshot
        isScanning = true
        scanError = nil
        progress = nil
        progressPath = nil
        scanGeneration += 1
        let startedAt = Date()

        scanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await scanner.scan(
                    excludedPaths: settings.excludedDirectories,
                    protectedPaths: settings.protectedPaths,
                    includeHiddenItems: settings.includeHiddenItems
                ) { [weak self] completed, total, path in
                    Task { @MainActor [weak self] in
                        self?.progress = total > 0 ? Double(completed + 1) / Double(total) : nil
                        self?.progressPath = path
                    }
                }

                var mergedCandidates = result.candidates
                if let snapshotToUse {
                    let snapshotCandidates = await Task.detached(priority: .utility) {
                        Self.dynamicSnapshotCandidates(in: snapshotToUse, settings: settings)
                    }.value
                    mergedCandidates.append(contentsOf: snapshotCandidates)
                }
                candidates = Dictionary(grouping: mergedCandidates, by: \.path).compactMap { $0.value.first }
                    .sorted { $0.size.allocatedBytes > $1.size.allocatedBytes }
                issues = result.issues
                issueCounts = result.issueCounts
                selectedPaths = selectedPaths.intersection(Set(candidates.filter(\.canBeSelected).map(\.path)))
                hasScanned = true
                logger.info("Cleanup scan finished in \(Date().timeIntervalSince(startedAt), format: .fixed(precision: 2))s; candidates=\(self.candidates.count), eligible=\(self.selectableCandidates.count), issues=\(result.issueCounts.total)")
            } catch is CancellationError {
                scanError = "Cleanup scan cancelled. No files were changed."
            } catch {
                scanError = error.localizedDescription
            }
            isScanning = false
            scanTask = nil
            if invalidateAfterScan {
                invalidateAfterScan = false
                hasScanned = false
                candidates = []
                issues = []
                issueCounts = ScanIssueCounts()
                selectedPaths = []
                cachedSnapshot = nil
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    func scanIfNeeded(using snapshot: DirectoryScanResult? = nil) {
        guard !hasScanned, !isScanning else { return }
        scan(using: snapshot)
    }

    func invalidateScan() {
        if isScanning {
            invalidateAfterScan = true
            scanTask?.cancel()
            return
        }
        cachedSnapshot = nil
        hasScanned = false
        candidates = []
        issues = []
        issueCounts = ScanIssueCounts()
        selectedPaths = []
    }

    func addSnapshotCandidates(_ snapshot: DirectoryScanResult) {
        cachedSnapshot = snapshot
        let settings = LocalSettingsStore.load()
        Task { [weak self] in
            let newCandidates = await Task.detached(priority: .utility) {
                Self.dynamicSnapshotCandidates(in: snapshot, settings: settings)
            }.value
            guard let self, !newCandidates.isEmpty else { return }
            self.candidates = Dictionary(grouping: self.candidates + newCandidates, by: \.path).compactMap { $0.value.first }
                .sorted { $0.size.allocatedBytes > $1.size.allocatedBytes }
        }
    }

    func setSelected(_ selected: Bool, for candidate: CleanupCandidate) {
        guard candidate.canBeSelected else { return }
        if selected {
            selectedPaths.insert(candidate.path)
        } else {
            selectedPaths.remove(candidate.path)
        }
    }

    func selectAll(in category: CleanupCategory, selected: Bool) {
        let paths = candidates.filter { $0.rule.category == category && $0.canBeSelected }.map(\.path)
        if selected {
            selectedPaths.formUnion(paths)
        } else {
            selectedPaths.subtract(paths)
        }
    }

    func isCategorySelected(_ category: CleanupCategory) -> Bool {
        let paths = Set(candidates.filter { $0.rule.category == category && $0.canBeSelected }.map(\.path))
        return !paths.isEmpty && paths.isSubset(of: selectedPaths)
    }

    func performCleanup(history: CleanupHistoryViewModel, onlyPaths: Set<String>? = nil) async {
        let selected = selectedCandidates.filter { onlyPaths?.contains($0.path) ?? true }
        guard !selected.isEmpty else { return }
        isShowingConfirmation = false
        isCleaning = true
        operationMessage = nil
        let protectedPaths = LocalSettingsStore.load().protectedPaths
        let requests = selected.map { candidate in
            TrashRequest(
                path: candidate.path,
                approvedPath: candidate.path,
                allowedRoot: candidate.path,
                name: candidate.name,
                category: candidate.rule.category.rawValue,
                allocatedBytes: candidate.size.allocatedBytes,
                protectedPaths: protectedPaths,
                inspectDirectoryContents: true,
                contentPolicy: candidate.rule.contentPolicy
            )
        }

        let results = await cleanupService.moveToTrash(requests)
        let records = results.map { result in
            CleanupHistoryRecord(
                name: result.request.name,
                path: result.request.path,
                category: result.request.category,
                allocatedBytes: result.request.allocatedBytes,
                succeeded: result.succeeded,
                trashPath: result.trashPath,
                errorMessage: result.errorMessage
            )
        }
        history.append(records)

        let successes = results.filter(\.succeeded)
        if !successes.isEmpty {
            cleanupGeneration += 1
            cachedSnapshot = nil
        }
        selectedPaths.subtract(successes.map(\.request.path))
        let recoveredEstimate = totalBytes(selected.filter { path in
            successes.contains(where: { $0.request.path == path.path })
        })
        let failures = results.count - successes.count
        operationMessage = failures == 0
            ? "Moved \(successes.count) items to Trash (about \(formatBytes(recoveredEstimate))). Space is released when you empty Trash."
            : "Moved \(successes.count) items to Trash; \(failures) could not be moved. See History for details."

        isCleaning = false
        scan(using: nil)
    }

    private func totalBytes(_ candidates: [CleanupCandidate]) -> UInt64 {
        candidates.reduce(UInt64(0)) { current, candidate in
            let sum = current.addingReportingOverflow(candidate.size.allocatedBytes)
            return sum.overflow ? UInt64.max : sum.partialValue
        }
    }

    private nonisolated static func dynamicSnapshotCandidates(
        in snapshot: DirectoryScanResult,
        settings: LocalSettings
    ) -> [CleanupCandidate] {
        let manifestParents = Set(snapshot.entries
            .filter { $0.kind == .file && $0.name == "Package.swift" }
            .map(\.parentPath))
        let pythonEnvironmentParents = Set(snapshot.entries
            .filter { $0.kind == .file && $0.name == "pyvenv.cfg" }
            .map(\.parentPath))
        var results: [CleanupCandidate] = []

        for entry in snapshot.entries where entry.kind == .directory
            && entry.name == ".build" && manifestParents.contains(entry.parentPath) {
            let excluded = settings.excludedDirectories.contains { root in
                entry.path == root || entry.path.hasPrefix(root.hasSuffix("/") ? root : "\(root)/")
            }
            let protected = settings.protectedPaths.contains { root in
                entry.path == root || entry.path.hasPrefix(root.hasSuffix("/") ? root : "\(root)/")
            }
            let prefix = entry.path.hasSuffix("/") ? entry.path : "\(entry.path)/"
            let containsSourceOrProjectFiles = snapshot.entries.contains { child in
                child.path.hasPrefix(prefix) && isSensitiveDevelopmentEntry(child.name)
            }
            let rule = CleanupRule(
                id: "swift.package-build",
                name: containsSourceOrProjectFiles ? "Swift Package build and dependency data" : "Swift Package build artifacts",
                application: "Swift Package Manager",
                category: containsSourceOrProjectFiles ? .persistentDeveloperData : .developerCaches,
                paths: [entry.path],
                description: containsSourceOrProjectFiles
                    ? "This build folder contains source, dependency, database, or project files and is protected."
                    : "Generated build products for a folder containing Package.swift.",
                risk: containsSourceOrProjectFiles ? .protected : .conditional,
                regenerable: !containsSourceOrProjectFiles,
                consequences: containsSourceOrProjectFiles
                    ? "MacCleaner leaves this folder in place to protect dependencies and project content."
                    : "SwiftPM will rebuild targets and may need to resolve dependencies again.",
                requiresAppShutdown: false,
                requiresConfirmation: true,
                cleanupEligible: !containsSourceOrProjectFiles,
                protected: containsSourceOrProjectFiles,
                developerTool: true
            )
            let size = FileSystemSize(
                allocatedBytes: entry.allocatedBytes,
                logicalBytes: entry.logicalBytes,
                fileCount: entry.fileCount,
                issues: snapshot.isPartial ? [ScanIssue(path: entry.path, message: "Home-folder scan was incomplete, so this candidate cannot be fully classified.", kind: .unclassified)] : [],
                isPartial: snapshot.isPartial,
                entryLimit: snapshot.isPartial ? snapshot.entryLimit : nil
            )
            results.append(CleanupCandidate(rule: rule, path: entry.path, size: size, isProtectedBySettings: excluded || protected || isOverlapping(entry.path, roots: settings.protectedPaths)))
        }

        for entry in snapshot.entries where entry.kind == .directory
            && [".venv", "venv", "env"].contains(entry.name)
            && pythonEnvironmentParents.contains(entry.path) {
            let protected = isOverlapping(entry.path, roots: settings.protectedPaths)
            let rule = CleanupRule(
                id: "python.project-virtual-environment",
                name: "Python virtual environment",
                application: "Python",
                category: .persistentDeveloperData,
                paths: [entry.path],
                description: "A project-local environment with a pyvenv.cfg marker was detected.",
                risk: .protected,
                regenerable: false,
                consequences: "Some package sets or local-only dependencies may not be reproducible. MacCleaner leaves this environment in place.",
                requiresAppShutdown: false,
                requiresConfirmation: true,
                cleanupEligible: false,
                protected: true,
                developerTool: true
            )
            let size = FileSystemSize(
                allocatedBytes: entry.allocatedBytes,
                logicalBytes: entry.logicalBytes,
                fileCount: entry.fileCount
            )
            results.append(CleanupCandidate(rule: rule, path: entry.path, size: size, isProtectedBySettings: protected))
        }

        return results
    }

    private nonisolated static func isSensitiveDevelopmentEntry(_ name: String) -> Bool {
        let lower = name.lowercased()
        let protectedNames: Set<String> = [
            ".git", ".aws", ".ssh", ".gnupg", ".env", "package.swift", "cargo.toml",
            "pyproject.toml", "go.mod", "dockerfile", "credentials", "secrets.json"
        ]
        if protectedNames.contains(lower) { return true }
        let protectedExtensions: Set<String> = [
            "pem", "p12", "pfx", "key", "sqlite", "sqlite3", "db", "realm", "swift", "m", "mm",
            "h", "c", "cc", "cpp", "rs", "go", "py", "js", "jsx", "ts", "tsx", "java", "kt",
            "kts", "rb", "php", "sh", "bash", "zsh", "cs", "fs"
        ]
        return protectedExtensions.contains(URL(fileURLWithPath: lower).pathExtension)
    }

    private nonisolated static func isOverlapping(_ path: String, roots: [String]) -> Bool {
        let normalizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        return roots.contains { root in
            let normalizedRoot = URL(fileURLWithPath: root).standardizedFileURL.path
            return normalizedPath == normalizedRoot
                || normalizedPath.hasPrefix(normalizedRoot.hasSuffix("/") ? normalizedRoot : "\(normalizedRoot)/")
                || normalizedRoot.hasPrefix(normalizedPath.hasSuffix("/") ? normalizedPath : "\(normalizedPath)/")
        }
    }
}
