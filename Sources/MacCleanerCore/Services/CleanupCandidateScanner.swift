import Darwin
import Foundation

public struct CleanupCandidateScanner: Sendable {
    private let sizeReader = FileSystemSizeReader()

    public init() {}

    public func scan(
        at homeDirectory: URL? = nil,
        excludedPaths: [String] = [],
        protectedPaths: [String] = [],
        includeHiddenItems: Bool = true,
        progress: @escaping @Sendable (Int, Int, String) -> Void = { _, _, _ in }
    ) async throws -> CleanupCandidateScanResult {
        let home = (homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser).standardizedFileURL
        let rules = try CleanupRuleCatalog.load()
        let paths = rules.flatMap { rule in rule.paths.map { (rule, $0) } }
        let normalizedExclusions = excludedPaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        let normalizedProtected = protectedPaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        var candidates: [CleanupCandidate] = []
        var issues: [ScanIssue] = []
        var issueCounts = ScanIssueCounts()
        var seenTargets = Set<String>()

        for (index, item) in paths.enumerated() {
            try Task.checkCancellation()
            let (rule, relativePath) = item
            guard isSafeRelativePath(relativePath) else {
                append(
                    ScanIssue(path: relativePath, message: "Rule path must be a relative path without parent traversal.", kind: .unclassified),
                    to: &issues,
                    counts: &issueCounts
                )
                continue
            }

            let targetURL = home.appending(path: relativePath).standardizedFileURL
            let targetPath = targetURL.path
            guard isWithin(targetPath, root: home.path) else {
                append(
                    ScanIssue(path: targetPath, message: "Rule path falls outside the home directory.", kind: .unclassified),
                    to: &issues,
                    counts: &issueCounts
                )
                continue
            }
            guard seenTargets.insert(targetPath).inserted else { continue }
            progress(index, paths.count, targetPath)

            if !includeHiddenItems && relativePath.split(separator: "/").contains(where: { $0.hasPrefix(".") }) {
                continue
            }
            guard !isExcluded(targetPath, by: normalizedExclusions) else { continue }
            var metadata = stat()
            guard readMetadata(at: targetURL, into: &metadata) else {
                let code = errno
                if code == EACCES || code == EPERM {
                    append(ScanIssue(path: targetPath, message: String(cString: strerror(code)), kind: .permissionRestricted), to: &issues, counts: &issueCounts)
                } else if code != ENOENT && code != ENOTDIR {
                    append(ScanIssue(path: targetPath, message: String(cString: strerror(code)), kind: .readError), to: &issues, counts: &issueCounts)
                }
                continue
            }
            if metadata.st_mode & S_IFMT == S_IFLNK { continue }

            let protectedBySettings = isOverlapping(targetPath, roots: normalizedProtected)
            if rule.protected || !rule.cleanupEligible || protectedBySettings {
                candidates.append(CleanupCandidate(
                    rule: rule,
                    path: targetPath,
                    size: FileSystemSize(allocatedBytes: 0, logicalBytes: 0, fileCount: 0),
                    isProtectedBySettings: protectedBySettings,
                    sizeIsMeasured: false
                ))
                continue
            }

            do {
                let size = try await sizeReader.measure(at: targetURL, contentPolicy: rule.contentPolicy)
                guard size.allocatedBytes > 0 || size.logicalBytes > 0 else { continue }
                candidates.append(CleanupCandidate(
                    rule: rule,
                    path: targetPath,
                    size: size,
                    isProtectedBySettings: false
                ))
                issueCounts.merge(size.issueCounts)
                for issue in size.issues {
                    appendSample(issue, to: &issues)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                append(
                    ScanIssue(path: targetPath, message: error.localizedDescription, kind: issueKind(for: error)),
                    to: &issues,
                    counts: &issueCounts
                )
            }
        }

        return CleanupCandidateScanResult(
            candidates: candidates.sorted {
                if $0.rule.category == $1.rule.category {
                    return $0.size.allocatedBytes > $1.size.allocatedBytes
                }
                return $0.rule.category.rawValue.localizedStandardCompare($1.rule.category.rawValue) == .orderedAscending
            },
            issues: issues,
            issueCounts: issueCounts
        )
    }

    private func append(_ issue: ScanIssue, to issues: inout [ScanIssue], counts: inout ScanIssueCounts) {
        counts.record(issue.kind)
        if issues.count < 200 { issues.append(issue) }
    }

    private func appendSample(_ issue: ScanIssue, to issues: inout [ScanIssue]) {
        if issues.count < 200 { issues.append(issue) }
    }

    private func issueKind(for error: Error) -> ScanIssueKind {
        let value = error as NSError
        if value.domain == NSPOSIXErrorDomain && (value.code == 1 || value.code == 13) {
            return .permissionRestricted
        }
        if value.localizedDescription.localizedCaseInsensitiveContains("permission denied")
            || value.localizedDescription.localizedCaseInsensitiveContains("operation not permitted") {
            return .permissionRestricted
        }
        return .readError
    }

    private func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/") else { return false }
        return !path.split(separator: "/").contains("..")
    }

    private func isWithin(_ path: String, root: String) -> Bool {
        path == root || path.hasPrefix(root.hasSuffix("/") ? root : "\(root)/")
    }

    private func isExcluded(_ path: String, by roots: [String]) -> Bool {
        roots.contains { isWithin(path, root: $0) }
    }

    private func isOverlapping(_ path: String, roots: [String]) -> Bool {
        roots.contains { isWithin(path, root: $0) || isWithin($0, root: path) }
    }

    private func readMetadata(at url: URL, into metadata: inout stat) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return Darwin.lstat(path, &metadata) == 0
        }
    }
}
