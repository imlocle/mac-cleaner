import Darwin
import Foundation

public struct HomeDirectoryScanner: Sendable {
    public init() {}

    public func scanHomeDirectory(
        at homeDirectory: URL? = nil,
        excludedPaths: [String] = [],
        includeHiddenItems: Bool = true,
        maximumEntries: Int = 100_000,
        progress: @escaping @Sendable (DirectoryScanProgress) -> Void = { _ in }
    ) async throws -> DirectoryScanResult {
        let homeURL = homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        let normalizedExclusions = excludedPaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        let worker = Task.detached(priority: .utility) {
            try Self.scanSynchronously(
                at: homeURL,
                excludedPaths: normalizedExclusions,
                includeHiddenItems: includeHiddenItems,
                maximumEntries: max(1, maximumEntries),
                progress: progress
            )
        }

        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func scanSynchronously(
        at homeDirectory: URL,
        excludedPaths: [String],
        includeHiddenItems: Bool,
        maximumEntries: Int,
        progress: @Sendable (DirectoryScanProgress) -> Void
    ) throws -> DirectoryScanResult {
        try Task.checkCancellation()

        let fileManager = FileManager()
        let issueCollector = ScanIssueCollector()
        let homeURL = homeDirectory.standardizedFileURL
        let homePath = homeURL.path
        guard let homeEnumerator = fileManager.enumerator(
            at: homeURL,
            includingPropertiesForKeys: nil,
            options: [],
            errorHandler: { failedURL, error in
                issueCollector.append(Self.issue(for: failedURL, error: error))
                return true
            }
        ) else {
            throw CocoaError(.fileReadUnknown)
        }

        var homeDirectories: [URL] = []
        var entries: [FileSystemEntry] = []
        var directoryEntryIndices: [String: Int] = [:]
        var directoryAggregates: [String: DirectoryAggregate] = [:]
        var scannedItems: UInt64 = 0
        var isPartial = false

        while let child = homeEnumerator.nextObject() as? URL {
            try Task.checkCancellation()
            if entries.count >= maximumEntries {
                isPartial = true
                break
            }
            let childPath = child.standardizedFileURL.path
            scannedItems += 1
            let excluded = isExcluded(childPath, by: excludedPaths)
            var metadata = stat()
            guard readMetadata(at: child, into: &metadata) else {
                if !excluded { issueCollector.append(issue(for: child, errorCode: errno)) }
                homeEnumerator.skipDescendants()
                continue
            }

            let fileType = metadata.st_mode & S_IFMT
            if excluded {
                if fileType == S_IFDIR || fileType == S_IFLNK { homeEnumerator.skipDescendants() }
                continue
            }
            let isHidden = metadata.st_flags & UInt32(bitPattern: UF_HIDDEN) != 0
                || child.lastPathComponent.hasPrefix(".")
            if isHidden && !includeHiddenItems {
                if fileType == S_IFDIR || fileType == S_IFLNK { homeEnumerator.skipDescendants() }
                continue
            }
            let kind: FileSystemEntryKind
            let allocatedBytes: UInt64
            let logicalBytes: UInt64
            let fileCount: UInt64

            if fileType == S_IFDIR {
                homeDirectories.append(child)
                homeEnumerator.skipDescendants()
                kind = .directory
                allocatedBytes = 0
                logicalBytes = 0
                fileCount = 0
            } else if fileType == S_IFREG {
                kind = .file
                allocatedBytes = measureAllocatedBytes(metadata)
                logicalBytes = measureLogicalBytes(metadata)
                fileCount = 1
            } else if fileType == S_IFLNK {
                homeEnumerator.skipDescendants()
                kind = .symbolicLink
                allocatedBytes = 0
                logicalBytes = 0
                fileCount = 0
            } else {
                kind = .other
                allocatedBytes = 0
                logicalBytes = 0
                fileCount = 0
            }

            let entry = makeEntry(
                at: child,
                homePath: homePath,
                kind: kind,
                isHidden: isHidden,
                allocatedBytes: allocatedBytes,
                logicalBytes: logicalBytes,
                fileCount: fileCount
            )
            if kind == .directory {
                directoryAggregates[entry.path] = DirectoryAggregate()
                directoryEntryIndices[entry.path] = entries.count
            }
            entries.append(entry)
        }

        var directorySizes: [DirectorySize] = []
        let totalDirectories = UInt64(homeDirectories.count)
        var hardLinkCredits: [String: Set<FileIdentity>] = [:]

        progress(DirectoryScanProgress(
            completedDirectories: 0,
            totalDirectories: totalDirectories,
            scannedItems: scannedItems,
            currentDirectoryName: homeDirectories.first?.lastPathComponent
        ))
        try Task.checkCancellation()

        scanLoop: for (index, directory) in homeDirectories.enumerated() {
            try Task.checkCancellation()

            let enumerator = fileManager.enumerator(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [],
                errorHandler: { failedURL, error in
                    issueCollector.append(Self.issue(for: failedURL, error: error))
                    return true
                }
            )

            if let enumerator {
                while let item = enumerator.nextObject() as? URL {
                    try Task.checkCancellation()
                    if entries.count >= maximumEntries {
                        isPartial = true
                        break scanLoop
                    }
                    scannedItems += 1

                    var metadata = stat()
                    guard readMetadata(at: item, into: &metadata) else {
                        let errorCode = errno
                        issueCollector.append(issue(for: item, errorCode: errorCode))
                        enumerator.skipDescendants()
                        reportProgress(
                            completed: UInt64(index),
                            total: totalDirectories,
                            scannedItems: scannedItems,
                            directory: directory,
                            progress: progress
                        )
                        continue
                    }

                    let fileType = metadata.st_mode & S_IFMT
                    let itemPath = item.standardizedFileURL.path
                    if isExcluded(itemPath, by: excludedPaths) {
                        enumerator.skipDescendants()
                        continue
                    }
                    let isHidden = metadata.st_flags & UInt32(bitPattern: UF_HIDDEN) != 0
                        || item.lastPathComponent.hasPrefix(".")
                    if isHidden && !includeHiddenItems {
                        if fileType == S_IFDIR { enumerator.skipDescendants() }
                        continue
                    }
                    let kind: FileSystemEntryKind
                    let itemAllocatedBytes: UInt64
                    let itemLogicalBytes: UInt64
                    let itemFileCount: UInt64

                    if fileType == S_IFLNK {
                        enumerator.skipDescendants()
                        kind = .symbolicLink
                        itemAllocatedBytes = 0
                        itemLogicalBytes = 0
                        itemFileCount = 0
                    } else if fileType == S_IFDIR {
                        kind = .directory
                        itemAllocatedBytes = 0
                        itemLogicalBytes = 0
                        itemFileCount = 0
                    } else if fileType == S_IFREG {
                        kind = .file
                        itemAllocatedBytes = measureAllocatedBytes(metadata)
                        itemLogicalBytes = measureLogicalBytes(metadata)
                        itemFileCount = 1

                        let identity = FileIdentity(device: UInt64(metadata.st_dev), inode: UInt64(metadata.st_ino))
                        addFileToAncestorSizes(
                            identity: identity,
                            linkCount: UInt64(metadata.st_nlink),
                            bytes: itemAllocatedBytes,
                            logicalBytes: itemLogicalBytes,
                            parentPath: item.deletingLastPathComponent().standardizedFileURL.path,
                            homePath: homePath,
                            aggregates: &directoryAggregates,
                            hardLinkCredits: &hardLinkCredits
                        )
                    } else {
                        kind = .other
                        itemAllocatedBytes = 0
                        itemLogicalBytes = 0
                        itemFileCount = 0
                    }

                    let entry = makeEntry(
                        at: item,
                        homePath: homePath,
                        kind: kind,
                        isHidden: isHidden,
                        allocatedBytes: itemAllocatedBytes,
                        logicalBytes: itemLogicalBytes,
                        fileCount: itemFileCount
                    )
                    if kind == .directory {
                        directoryAggregates[entry.path] = DirectoryAggregate()
                        directoryEntryIndices[entry.path] = entries.count
                    }
                    entries.append(entry)

                    if scannedItems.isMultiple(of: 128) {
                        reportProgress(
                            completed: UInt64(index),
                            total: totalDirectories,
                            scannedItems: scannedItems,
                            directory: directory,
                            progress: progress
                        )
                    }
                }
            } else {
                issueCollector.append(ScanIssue(
                    path: directory.path,
                    message: "The directory could not be enumerated."
                ))
            }

            progress(DirectoryScanProgress(
                completedDirectories: UInt64(index + 1),
                totalDirectories: totalDirectories,
                scannedItems: scannedItems,
                currentDirectoryName: homeDirectories.dropFirst(index + 1).first?.lastPathComponent
            ))
        }

        try Task.checkCancellation()
        for directory in homeDirectories {
            let normalizedPath = directory.standardizedFileURL.path
            let aggregate = directoryAggregates[normalizedPath] ?? DirectoryAggregate()
            directorySizes.append(DirectorySize(
                path: normalizedPath,
                allocatedBytes: aggregate.allocatedBytes,
                fileCount: aggregate.fileCount
            ))
        }

        directorySizes.sort {
            if $0.allocatedBytes == $1.allocatedBytes {
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return $0.allocatedBytes > $1.allocatedBytes
        }

        for (path, index) in directoryEntryIndices {
            let aggregate = directoryAggregates[path] ?? DirectoryAggregate()
            let previous = entries[index]
            entries[index] = FileSystemEntry(
                path: previous.path,
                parentPath: previous.parentPath,
                name: previous.name,
                kind: previous.kind,
                isHidden: previous.isHidden,
                category: previous.category,
                allocatedBytes: aggregate.allocatedBytes,
                logicalBytes: aggregate.logicalBytes,
                fileCount: aggregate.fileCount
            )
        }

        return DirectoryScanResult(
            homeDirectoryPath: homePath,
            directories: directorySizes,
            entries: entries,
            issues: issueCollector.issues,
            scannedItems: scannedItems,
            issueCounts: issueCollector.counts,
            isPartial: isPartial,
            entryLimit: isPartial ? maximumEntries : nil
        )
    }

    private static func measureAllocatedBytes(_ metadata: stat) -> UInt64 {
        let blocks = metadata.st_blocks > 0 ? UInt64(metadata.st_blocks) : 0
        let result = blocks.multipliedReportingOverflow(by: 512)
        return result.overflow ? UInt64.max : result.partialValue
    }

    private static func measureLogicalBytes(_ metadata: stat) -> UInt64 {
        metadata.st_size > 0 ? UInt64(metadata.st_size) : 0
    }

    private static func isExcluded(_ path: String, by roots: [String]) -> Bool {
        roots.contains { root in
            path == root || path.hasPrefix(root.hasSuffix("/") ? root : "\(root)/")
        }
    }

    private static func makeEntry(
        at url: URL,
        homePath: String,
        kind: FileSystemEntryKind,
        isHidden hiddenFlag: Bool,
        allocatedBytes: UInt64,
        logicalBytes: UInt64,
        fileCount: UInt64
    ) -> FileSystemEntry {
        let normalizedURL = url.standardizedFileURL
        let path = normalizedURL.path
        let name = normalizedURL.lastPathComponent
        let relativePath: String
        let homePrefix = homePath.hasSuffix("/") ? homePath : "\(homePath)/"
        if path.hasPrefix(homePrefix) {
            relativePath = String(path.dropFirst(homePrefix.count))
        } else {
            relativePath = name
        }

        return FileSystemEntry(
            path: path,
            parentPath: normalizedURL.deletingLastPathComponent().path,
            name: name,
            kind: kind,
            isHidden: hiddenFlag || name.hasPrefix("."),
            category: StorageCategory.classify(
                relativePath: relativePath,
                isHidden: hiddenFlag || name.hasPrefix(".")
            ),
            allocatedBytes: allocatedBytes,
            logicalBytes: logicalBytes,
            fileCount: fileCount
        )
    }

    private static func addFileToAncestorSizes(
        identity: FileIdentity,
        linkCount: UInt64,
        bytes: UInt64,
        logicalBytes: UInt64,
        parentPath: String,
        homePath: String,
        aggregates: inout [String: DirectoryAggregate],
        hardLinkCredits: inout [String: Set<FileIdentity>]
    ) {
        let homePrefix = homePath.hasSuffix("/") ? homePath : "\(homePath)/"
        var currentPath = parentPath

        while currentPath != homePath && currentPath.hasPrefix(homePrefix) {
            var shouldCount = true
            if linkCount > 1 {
                var credited = hardLinkCredits[currentPath, default: []]
                shouldCount = credited.insert(identity).inserted
                hardLinkCredits[currentPath] = credited
            }

            if shouldCount {
                var aggregate = aggregates[currentPath, default: DirectoryAggregate()]
                aggregate.add(bytes: bytes, logicalBytes: logicalBytes)
                aggregates[currentPath] = aggregate
            }

            currentPath = URL(fileURLWithPath: currentPath).deletingLastPathComponent().path
        }
    }

    private static func reportProgress(
        completed: UInt64,
        total: UInt64,
        scannedItems: UInt64,
        directory: URL,
        progress: @Sendable (DirectoryScanProgress) -> Void
    ) {
        progress(DirectoryScanProgress(
            completedDirectories: completed,
            totalDirectories: total,
            scannedItems: scannedItems,
            currentDirectoryName: directory.lastPathComponent
        ))
    }

    private static func readMetadata(at url: URL, into metadata: inout stat) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return Darwin.lstat(path, &metadata) == 0
        }
    }

    private static func issue(for url: URL, errorCode: Int32) -> ScanIssue {
        ScanIssue(
            path: url.path,
            message: String(cString: strerror(errorCode)),
            kind: errorCode == EACCES || errorCode == EPERM ? .permissionRestricted : .readError
        )
    }

    private static func issue(for url: URL, error: Error) -> ScanIssue {
        let nsError = error as NSError
        let code = nsError.domain == NSPOSIXErrorDomain ? Int32(nsError.code) : 0
        let permissionDenied = code == EACCES || code == EPERM
            || nsError.code == NSFileReadNoPermissionError
            || nsError.localizedDescription.localizedCaseInsensitiveContains("operation not permitted")
        return ScanIssue(
            path: url.path,
            message: error.localizedDescription,
            kind: permissionDenied ? .permissionRestricted : .readError
        )
    }
}

private struct FileIdentity: Hashable {
    let device: UInt64
    let inode: UInt64
}

private struct DirectoryAggregate {
    var allocatedBytes: UInt64 = 0
    var logicalBytes: UInt64 = 0
    var fileCount: UInt64 = 0

    mutating func add(bytes: UInt64, logicalBytes: UInt64) {
        let allocatedSum = allocatedBytes.addingReportingOverflow(bytes)
        allocatedBytes = allocatedSum.overflow ? UInt64.max : allocatedSum.partialValue
        let logicalSum = self.logicalBytes.addingReportingOverflow(logicalBytes)
        self.logicalBytes = logicalSum.overflow ? UInt64.max : logicalSum.partialValue
        fileCount += 1
    }
}

private final class ScanIssueCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [ScanIssue] = []
    private var issueCounts = ScanIssueCounts()

    func append(_ issue: ScanIssue) {
        lock.lock()
        issueCounts.record(issue.kind)
        if storage.count < 200 { storage.append(issue) }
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
        return issueCounts
    }
}
