import Foundation

public struct FileSystemSize: Equatable, Sendable {
    public let allocatedBytes: UInt64
    public let logicalBytes: UInt64
    public let fileCount: UInt64
    public let issues: [ScanIssue]
    public let issueCounts: ScanIssueCounts
    public let isPartial: Bool
    public let entryLimit: Int?

    public init(
        allocatedBytes: UInt64,
        logicalBytes: UInt64,
        fileCount: UInt64,
        issues: [ScanIssue] = [],
        issueCounts: ScanIssueCounts? = nil,
        isPartial: Bool = false,
        entryLimit: Int? = nil
    ) {
        self.allocatedBytes = allocatedBytes
        self.logicalBytes = logicalBytes
        self.fileCount = fileCount
        self.issues = issues
        self.issueCounts = issueCounts ?? ScanIssueCounts(issues: issues)
        self.isPartial = isPartial
        self.entryLimit = entryLimit
    }
}
