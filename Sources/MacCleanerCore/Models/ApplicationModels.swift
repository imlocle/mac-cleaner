import Foundation

public struct ApplicationAssociatedData: Identifiable, Equatable, Sendable {
    public let path: String
    public let name: String
    public let location: String
    public let size: FileSystemSize
    public let risk: CleanupRisk
    public let isProtected: Bool
    public let protectionReason: String?
    public let sizeIsMeasured: Bool

    public var id: String { path }
}

public struct InstalledApplication: Identifiable, Equatable, Sendable {
    public let path: String
    public let name: String
    public let bundleIdentifier: String?
    public let size: FileSystemSize
    public let associatedData: [ApplicationAssociatedData]

    public var id: String { path }

    public var associatedBytes: UInt64 {
        associatedData.reduce(UInt64(0)) { current, item in
            let sum = current.addingReportingOverflow(item.size.allocatedBytes)
            return sum.overflow ? UInt64.max : sum.partialValue
        }
    }

    public var estimatedTotalBytes: UInt64 {
        let sum = size.allocatedBytes.addingReportingOverflow(associatedBytes)
        return sum.overflow ? UInt64.max : sum.partialValue
    }
}

public struct ApplicationCatalogResult: Equatable, Sendable {
    public let applications: [InstalledApplication]
    public let issues: [ScanIssue]
    public let issueCounts: ScanIssueCounts

    public init(applications: [InstalledApplication], issues: [ScanIssue], issueCounts: ScanIssueCounts? = nil) {
        self.applications = applications
        self.issues = issues
        self.issueCounts = issueCounts ?? ScanIssueCounts(issues: issues)
    }
}
