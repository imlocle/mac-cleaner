import Foundation

public struct DirectorySize: Identifiable, Equatable, Sendable {
    public let path: String
    public let allocatedBytes: UInt64
    public let fileCount: UInt64

    public var id: String { path }
    public var name: String { URL(fileURLWithPath: path).lastPathComponent }

    public init(path: String, allocatedBytes: UInt64, fileCount: UInt64) {
        self.path = path
        self.allocatedBytes = allocatedBytes
        self.fileCount = fileCount
    }
}

public struct StorageCategorySize: Identifiable, Equatable, Sendable {
    public let category: StorageCategory
    public let allocatedBytes: UInt64

    public var id: StorageCategory { category }

    public init(category: StorageCategory, allocatedBytes: UInt64) {
        self.category = category
        self.allocatedBytes = allocatedBytes
    }
}

public enum ScanIssueKind: String, Codable, Sendable {
    case permissionRestricted
    case readError
    case protectedContent
    case unclassified

    public var label: String {
        switch self {
        case .permissionRestricted: "Permission restricted"
        case .readError: "Read error"
        case .protectedContent: "Protected item"
        case .unclassified: "Unclassified"
        }
    }
}

public struct ScanIssueCounts: Equatable, Sendable {
    public private(set) var permissionRestricted = 0
    public private(set) var readErrors = 0
    public private(set) var protectedContent = 0
    public private(set) var unclassified = 0

    public init() {}

    public init(issues: [ScanIssue]) {
        for issue in issues { record(issue.kind) }
    }

    public var total: Int {
        permissionRestricted + readErrors + protectedContent + unclassified
    }

    public mutating func record(_ kind: ScanIssueKind, count: Int = 1) {
        switch kind {
        case .permissionRestricted: permissionRestricted += count
        case .readError: readErrors += count
        case .protectedContent: protectedContent += count
        case .unclassified: unclassified += count
        }
    }

    public mutating func merge(_ other: ScanIssueCounts) {
        permissionRestricted += other.permissionRestricted
        readErrors += other.readErrors
        protectedContent += other.protectedContent
        unclassified += other.unclassified
    }
}

public struct ScanIssue: Identifiable, Equatable, Sendable {
    public let path: String
    public let message: String
    public let kind: ScanIssueKind

    public var id: String { "\(kind.rawValue):\(path):\(message)" }

    public init(path: String, message: String, kind: ScanIssueKind = .readError) {
        self.path = path
        self.message = message
        self.kind = kind
    }
}

public struct DirectoryScanProgress: Equatable, Sendable {
    public let completedDirectories: UInt64
    public let totalDirectories: UInt64
    public let scannedItems: UInt64
    public let currentDirectoryName: String?

    public var fractionCompleted: Double? {
        guard totalDirectories > 0 else { return nil }
        return Double(completedDirectories) / Double(totalDirectories)
    }

    public init(
        completedDirectories: UInt64,
        totalDirectories: UInt64,
        scannedItems: UInt64,
        currentDirectoryName: String?
    ) {
        self.completedDirectories = completedDirectories
        self.totalDirectories = totalDirectories
        self.scannedItems = scannedItems
        self.currentDirectoryName = currentDirectoryName
    }
}

public struct DirectoryScanResult: Equatable, Sendable {
    public let id: UUID
    public let homeDirectoryPath: String
    public let directories: [DirectorySize]
    public let entries: [FileSystemEntry]
    public let issues: [ScanIssue]
    public let issueCounts: ScanIssueCounts
    public let scannedItems: UInt64
    public let isPartial: Bool
    public let entryLimit: Int?
    public let categoryTotals: [StorageCategorySize]

    public init(
        id: UUID = UUID(),
        homeDirectoryPath: String = "",
        directories: [DirectorySize],
        entries: [FileSystemEntry] = [],
        issues: [ScanIssue],
        scannedItems: UInt64,
        issueCounts: ScanIssueCounts? = nil,
        isPartial: Bool = false,
        entryLimit: Int? = nil,
        categoryTotals: [StorageCategorySize]? = nil
    ) {
        self.id = id
        self.homeDirectoryPath = homeDirectoryPath
        self.directories = directories
        self.entries = entries
        self.issues = issues
        self.issueCounts = issueCounts ?? ScanIssueCounts(issues: issues)
        self.scannedItems = scannedItems
        self.isPartial = isPartial
        self.entryLimit = entryLimit
        self.categoryTotals = categoryTotals ?? Self.makeCategoryTotals(entries: entries, homeDirectoryPath: homeDirectoryPath)
    }

    private static func makeCategoryTotals(entries: [FileSystemEntry], homeDirectoryPath: String) -> [StorageCategorySize] {
        var totals: [StorageCategory: UInt64] = [:]
        for entry in entries where entry.parentPath == homeDirectoryPath && entry.kind != .symbolicLink && entry.kind != .other {
            let sum = (totals[entry.category] ?? 0).addingReportingOverflow(entry.allocatedBytes)
            totals[entry.category] = sum.overflow ? UInt64.max : sum.partialValue
        }
        return totals
            .map { StorageCategorySize(category: $0.key, allocatedBytes: $0.value) }
            .filter { $0.allocatedBytes > 0 }
            .sorted { $0.allocatedBytes > $1.allocatedBytes }
    }
}
