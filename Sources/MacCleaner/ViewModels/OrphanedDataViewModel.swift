import Combine
import Foundation
import MacCleanerCore
import OSLog

struct OrphanedDataCandidate: Identifiable, Sendable {
    let path: String
    let suspectedBundleIdentifier: String
    let location: String
    let size: FileSystemSize

    var id: String { path }
}

@MainActor
final class OrphanedDataViewModel: ObservableObject {
    @Published private(set) var candidates: [OrphanedDataCandidate] = []
    @Published private(set) var issues: [ScanIssue] = []
    @Published private(set) var issueCounts = ScanIssueCounts()
    @Published private(set) var isScanning = false
    @Published private(set) var scanError: String?
    @Published private(set) var hasScanned = false
    @Published private(set) var isPartial = false

    private let logger = Logger(subsystem: "MacCleaner", category: "OrphanScan")
    private var scanTask: Task<Void, Never>?
    private var workerTask: Task<OrphanScanResult, Never>?
    private var rescanAfterCurrent = false

    func scanIfNeeded() {
        guard !hasScanned, !isScanning else { return }
        scan()
    }

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        scanError = nil
        let startedAt = Date()
        workerTask = Task.detached(priority: .utility) {
            await OrphanedDataScanner().scan()
        }
        scanTask = Task { [weak self] in
            guard let self, let workerTask else { return }
            let result = await workerTask.value
            guard !Task.isCancelled else {
                self.isScanning = false
                self.scanTask = nil
                self.workerTask = nil
                return
            }
            self.candidates = result.candidates
            self.issues = result.issues
            self.issueCounts = result.issueCounts
            self.hasScanned = true
            self.isPartial = result.isPartial
            self.isScanning = false
            self.scanTask = nil
            self.workerTask = nil
            self.logger.info("Orphan scan finished in \(Date().timeIntervalSince(startedAt), format: .fixed(precision: 2))s; candidates=\(result.candidates.count), issues=\(result.issueCounts.total)")
            if self.rescanAfterCurrent {
                self.rescanAfterCurrent = false
                self.hasScanned = false
                self.scan()
            }
        }
    }

    func invalidateScan() {
        if isScanning {
            rescanAfterCurrent = true
            workerTask?.cancel()
            return
        }
        hasScanned = false
    }

    func cancelScan() {
        workerTask?.cancel()
        scanTask?.cancel()
    }
}

private struct OrphanScanResult: Sendable {
    let candidates: [OrphanedDataCandidate]
    let issues: [ScanIssue]
    let issueCounts: ScanIssueCounts
    let isPartial: Bool
}

private struct OrphanedDataScanner: Sendable {
    private let applicationScanner = InstalledApplicationScanner()
    private let sizeReader = FileSystemSizeReader()
    private let candidateLimit = 1_000

    func scan() async -> OrphanScanResult {
        let installedScan = await applicationScanner.installedBundleIdentifiers()
        let installedIDs = installedScan.identifiers
        var allIssues = installedScan.issues
        var counts = ScanIssueCounts(issues: installedScan.issues)
        var found: [OrphanedDataCandidate] = []
        var isPartial = false
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let settings = LocalSettingsStore.load()
        let fileManager = FileManager()
        let roots: [(String, String)] = [
            ("Application Support", "Library/Application Support"),
            ("Caches", "Library/Caches"),
            ("Preferences", "Library/Preferences"),
            ("Logs", "Library/Logs"),
            ("HTTPStorages", "Library/HTTPStorages"),
            ("Saved Application State", "Library/Saved Application State"),
            ("Containers", "Library/Containers")
        ]

        for (location, relativePath) in roots {
            if Task.isCancelled { break }
            let root = home.appending(path: relativePath).standardizedFileURL
            guard !isExcluded(root.path, roots: settings.excludedDirectories),
                  fileManager.fileExists(atPath: root.path) else { continue }
            let children: [URL]
            do {
                children = try fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            } catch {
                append(ScanIssue(path: root.path, message: error.localizedDescription, kind: issueKind(for: error)), to: &allIssues, counts: &counts)
                continue
            }
            for child in children {
                if Task.isCancelled { break }
                if found.count >= candidateLimit {
                    isPartial = true
                    break
                }
                var component = child.lastPathComponent
                if component.hasSuffix(".plist") { component = String(component.dropLast(".plist".count)) }
                let identifier = component.lowercased()
                guard looksLikeBundleIdentifier(identifier),
                      !installedIDs.contains(identifier),
                      !isExcluded(child.path, roots: settings.excludedDirectories),
                      !isExcluded(child.path, roots: settings.protectedPaths),
                      !isAppleIdentifier(identifier) else { continue }
                do {
                    let size = try await sizeReader.measure(at: child)
                    counts.merge(size.issueCounts)
                    for issue in size.issues { appendSample(issue, to: &allIssues) }
                    found.append(OrphanedDataCandidate(
                        path: child.standardizedFileURL.path,
                        suspectedBundleIdentifier: component,
                        location: location,
                        size: size
                    ))
                } catch is CancellationError {
                    return OrphanScanResult(candidates: found, issues: allIssues, issueCounts: counts, isPartial: isPartial)
                } catch {
                    append(ScanIssue(path: child.path, message: error.localizedDescription, kind: issueKind(for: error)), to: &allIssues, counts: &counts)
                }
            }
        }
        found.sort { $0.size.allocatedBytes > $1.size.allocatedBytes }
        return OrphanScanResult(candidates: found, issues: allIssues, issueCounts: counts, isPartial: isPartial)
    }

    private func append(_ issue: ScanIssue, to issues: inout [ScanIssue], counts: inout ScanIssueCounts) {
        counts.record(issue.kind)
        appendSample(issue, to: &issues)
    }

    private func appendSample(_ issue: ScanIssue, to issues: inout [ScanIssue]) {
        if issues.count < 200 { issues.append(issue) }
    }

    private func issueKind(for error: Error) -> ScanIssueKind {
        let value = error as NSError
        if value.domain == NSPOSIXErrorDomain && (value.code == 1 || value.code == 13) { return .permissionRestricted }
        if value.localizedDescription.localizedCaseInsensitiveContains("permission denied")
            || value.localizedDescription.localizedCaseInsensitiveContains("operation not permitted") { return .permissionRestricted }
        return .readError
    }

    private func looksLikeBundleIdentifier(_ value: String) -> Bool {
        let parts = value.split(separator: ".")
        guard parts.count >= 2 else { return false }
        return parts.allSatisfy { part in !part.isEmpty && part.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } }
    }

    private func isAppleIdentifier(_ value: String) -> Bool {
        ["com.apple.", "com.macos."]
            .contains(where: value.hasPrefix)
    }

    private func isExcluded(_ path: String, roots: [String]) -> Bool {
        let normalizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        return roots.contains { root in
            let normalizedRoot = URL(fileURLWithPath: root).standardizedFileURL.path
            return normalizedPath == normalizedRoot || normalizedPath.hasPrefix(normalizedRoot.hasSuffix("/") ? normalizedRoot : "\(normalizedRoot)/")
        }
    }
}
