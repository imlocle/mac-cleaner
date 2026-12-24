import Darwin
import Foundation

public struct FileSystemSizeReader: Sendable {
    public enum SizeReaderError: LocalizedError {
        case cannotRead(String, String)
        case symbolicLink(String)
        case unsupportedItem(String)

        public var errorDescription: String? {
            switch self {
            case let .cannotRead(path, reason): "Cannot read \(path): \(reason)"
            case let .symbolicLink(path): "Refusing to follow symbolic link at \(path)."
            case let .unsupportedItem(path): "Unsupported filesystem item at \(path)."
            }
        }
    }

    public init() {}

    public func measure(
        at url: URL,
        contentPolicy: CleanupContentPolicy = .none,
        maximumEntries: Int = 100_000
    ) async throws -> FileSystemSize {
        let target = url.standardizedFileURL
        let worker = Task.detached(priority: .utility) {
            try Self.measureSynchronously(at: target, contentPolicy: contentPolicy, maximumEntries: max(1, maximumEntries))
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func measureSynchronously(at url: URL, contentPolicy: CleanupContentPolicy, maximumEntries: Int) throws -> FileSystemSize {
        try Task.checkCancellation()
        var rootMetadata = stat()
        guard readMetadata(at: url, into: &rootMetadata) else {
            let code = errno
            throw SizeReaderError.cannotRead(url.path, String(cString: strerror(code)))
        }

        let rootType = rootMetadata.st_mode & S_IFMT
        if rootType == S_IFLNK {
            throw SizeReaderError.symbolicLink(url.path)
        }
        if rootType == S_IFREG {
            let issues: [ScanIssue]
            if let message = protectionReason(for: url.lastPathComponent, policy: contentPolicy) {
                issues = [ScanIssue(path: url.path, message: message, kind: .protectedContent)]
            } else {
                issues = []
            }
            var counts = ScanIssueCounts()
            if !issues.isEmpty { counts.record(.protectedContent) }
            return FileSystemSize(
                allocatedBytes: allocatedBytes(rootMetadata),
                logicalBytes: logicalBytes(rootMetadata),
                fileCount: 1,
                issues: issues,
                issueCounts: counts
            )
        }
        guard rootType == S_IFDIR else { throw SizeReaderError.unsupportedItem(url.path) }

        let fileManager = FileManager()
        let issueCollector = SizeIssueCollector()
        let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: nil,
            options: [],
            errorHandler: { failedURL, error in
                issueCollector.append(ScanIssue(
                    path: failedURL.path,
                    message: error.localizedDescription,
                    kind: issueKind(for: error)
                ))
                return true
            }
        )

        var allocatedTotal: UInt64 = 0
        var logicalTotal: UInt64 = 0
        var fileCount: UInt64 = 0
        var seenFiles = Set<FileIdentity>()

        var measuredEntries = 0
        var isPartial = false
        while let item = enumerator?.nextObject() as? URL {
            try Task.checkCancellation()
            if measuredEntries >= maximumEntries {
                isPartial = true
                enumerator?.skipDescendants()
                break
            }
            measuredEntries += 1
            var metadata = stat()
            guard readMetadata(at: item, into: &metadata) else {
                let code = errno
                issueCollector.append(ScanIssue(
                    path: item.path,
                    message: String(cString: strerror(code)),
                    kind: issueKind(for: code)
                ))
                enumerator?.skipDescendants()
                continue
            }

            let fileType = metadata.st_mode & S_IFMT
            let protectedReason = protectionReason(for: item.lastPathComponent, policy: contentPolicy)
            if let protectedReason {
                issueCollector.append(ScanIssue(
                    path: item.path,
                    message: protectedReason,
                    kind: .protectedContent
                ))
            }
            if fileType == S_IFLNK {
                enumerator?.skipDescendants()
            } else if fileType == S_IFDIR {
                if protectedReason != nil { enumerator?.skipDescendants() }
            } else if fileType == S_IFREG {
                if metadata.st_nlink > 1 {
                    let identity = FileIdentity(device: UInt64(metadata.st_dev), inode: UInt64(metadata.st_ino))
                    guard seenFiles.insert(identity).inserted else { continue }
                }
                allocatedTotal = add(allocatedTotal, allocatedBytes(metadata))
                logicalTotal = add(logicalTotal, logicalBytes(metadata))
                fileCount += 1
            }
        }

        try Task.checkCancellation()
        if isPartial {
            issueCollector.append(ScanIssue(
                path: url.path,
                message: "Measurement stopped at the configured entry limit; the incomplete result is not eligible for cleanup.",
                kind: .unclassified
            ))
        }
        return FileSystemSize(
            allocatedBytes: allocatedTotal,
            logicalBytes: logicalTotal,
            fileCount: fileCount,
            issues: issueCollector.issues,
            issueCounts: issueCollector.counts,
            isPartial: isPartial,
            entryLimit: isPartial ? maximumEntries : nil
        )
    }

    private static func readMetadata(at url: URL, into metadata: inout stat) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return Darwin.lstat(path, &metadata) == 0
        }
    }

    private static func allocatedBytes(_ metadata: stat) -> UInt64 {
        let blocks = metadata.st_blocks > 0 ? UInt64(metadata.st_blocks) : 0
        let result = blocks.multipliedReportingOverflow(by: 512)
        return result.overflow ? UInt64.max : result.partialValue
    }

    private static func logicalBytes(_ metadata: stat) -> UInt64 {
        metadata.st_size > 0 ? UInt64(metadata.st_size) : 0
    }

    private static func protectionReason(for name: String, policy: CleanupContentPolicy) -> String? {
        guard policy != .none else { return nil }
        let lowerName = name.lowercased()
        let credentialNames: Set<String> = [
            ".ssh", ".gnupg", ".aws", ".git", ".env", "id_rsa", "id_ed25519", "id_ecdsa",
            "authorized_keys", "credentials", "credentials.json", "secrets", "secrets.json",
            "keychain", "keychains", ".npmrc", ".pypirc", ".netrc", "netrc"
        ]
        let signingExtensions: Set<String> = ["pem", "p12", "pfx", "key", "mobileprovision"]
        if credentialNames.contains(lowerName)
            || lowerName.hasPrefix(".env.")
            || signingExtensions.contains(URL(fileURLWithPath: lowerName).pathExtension) {
            return "Credential or signing-key pattern; kept protected even inside a cache."
        }

        let projectNames: Set<String> = ["package.swift", "cargo.toml", "pyproject.toml", "go.mod", "dockerfile"]
        if projectNames.contains(lowerName) { return "Project metadata or source code; kept protected." }

        if policy == .conservative {
            let databaseExtensions: Set<String> = ["sqlite", "sqlite3", "db", "realm"]
            if databaseExtensions.contains(URL(fileURLWithPath: lowerName).pathExtension) {
                return "Database in a conservative cleanup location; kept protected."
            }
        }

        let sourceExtensions: Set<String> = [
            "swift", "m", "mm", "h", "c", "cc", "cpp", "rs", "go", "py", "js", "jsx",
            "ts", "tsx", "java", "kt", "kts", "rb", "php", "sh", "bash", "zsh", "cs", "fs"
        ]
        if sourceExtensions.contains(URL(fileURLWithPath: lowerName).pathExtension) {
            return "Source code in a cleanup location; kept protected."
        }
        return nil
    }

    private static func issueKind(for code: Int32) -> ScanIssueKind {
        code == 1 || code == 13 ? .permissionRestricted : .readError
    }

    private static func issueKind(for error: Error) -> ScanIssueKind {
        let nsError = error as NSError
        if (nsError.domain == NSPOSIXErrorDomain && (nsError.code == 1 || nsError.code == 13))
            || nsError.code == NSFileReadNoPermissionError
            || nsError.localizedDescription.localizedCaseInsensitiveContains("permission denied")
            || nsError.localizedDescription.localizedCaseInsensitiveContains("operation not permitted") {
            return .permissionRestricted
        }
        return .readError
    }

    private static func add(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        let result = lhs.addingReportingOverflow(rhs)
        return result.overflow ? UInt64.max : result.partialValue
    }
}

private struct FileIdentity: Hashable {
    let device: UInt64
    let inode: UInt64
}

private final class SizeIssueCollector: @unchecked Sendable {
    private static let sampleLimit = 25
    private let lock = NSLock()
    private var storage: [ScanIssue] = []
    private var totals = ScanIssueCounts()

    func append(_ issue: ScanIssue) {
        lock.lock()
        totals.record(issue.kind)
        if storage.count < Self.sampleLimit { storage.append(issue) }
        lock.unlock()
    }

    var issues: [ScanIssue] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var counts: ScanIssueCounts {
        lock.lock()
        defer { lock.unlock() }
        return totals
    }
}
