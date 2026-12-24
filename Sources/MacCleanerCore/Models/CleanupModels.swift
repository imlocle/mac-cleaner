import Foundation

public enum CleanupCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case browserCaches = "Browser Caches"
    case applicationCaches = "Application Caches"
    case applicationLogs = "Application Logs"
    case packageCaches = "Package Caches"
    case developerCaches = "Developer Caches"
    case persistentDeveloperData = "Persistent Development Data"

    public var id: Self { self }
}

public enum CleanupRisk: String, CaseIterable, Codable, Sendable {
    case low
    case conditional
    case high
    case protected
    case unknown

    public var displayName: String {
        switch self {
        case .low: "Low Risk"
        case .conditional: "Review First"
        case .high: "High Risk"
        case .protected: "Protected"
        case .unknown: "Unknown"
        }
    }
}

public enum CleanupContentPolicy: Sendable {
    case none
    case regenerableCache
    case conservative
}

public struct CleanupRule: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let application: String
    public let category: CleanupCategory
    public let paths: [String]
    public let description: String
    public let risk: CleanupRisk
    public let regenerable: Bool
    public let consequences: String
    public let requiresAppShutdown: Bool
    public let requiresConfirmation: Bool
    public let cleanupEligible: Bool
    public let protected: Bool
    public let developerTool: Bool

    public var contentPolicy: CleanupContentPolicy {
        guard cleanupEligible, !protected else { return .none }
        switch category {
        case .browserCaches, .applicationCaches, .packageCaches:
            return regenerable ? .regenerableCache : .conservative
        case .applicationLogs, .developerCaches, .persistentDeveloperData:
            return .conservative
        }
    }

    public init(
        id: String,
        name: String,
        application: String,
        category: CleanupCategory,
        paths: [String],
        description: String,
        risk: CleanupRisk,
        regenerable: Bool,
        consequences: String,
        requiresAppShutdown: Bool,
        requiresConfirmation: Bool,
        cleanupEligible: Bool,
        protected: Bool,
        developerTool: Bool
    ) {
        self.id = id
        self.name = name
        self.application = application
        self.category = category
        self.paths = paths
        self.description = description
        self.risk = risk
        self.regenerable = regenerable
        self.consequences = consequences
        self.requiresAppShutdown = requiresAppShutdown
        self.requiresConfirmation = requiresConfirmation
        self.cleanupEligible = cleanupEligible
        self.protected = protected
        self.developerTool = developerTool
    }
}

public struct CleanupCandidate: Equatable, Identifiable, Sendable {
    public let rule: CleanupRule
    public let path: String
    public let size: FileSystemSize
    public let isProtectedBySettings: Bool
    public let sizeIsMeasured: Bool

    public init(rule: CleanupRule, path: String, size: FileSystemSize, isProtectedBySettings: Bool, sizeIsMeasured: Bool = true) {
        self.rule = rule
        self.path = path
        self.size = size
        self.isProtectedBySettings = isProtectedBySettings
        self.sizeIsMeasured = sizeIsMeasured
    }

    public var id: String { path }
    public var name: String { URL(fileURLWithPath: path).lastPathComponent }
    public var canBeSelected: Bool {
        rule.cleanupEligible && !rule.protected && !isProtectedBySettings && size.issueCounts.total == 0
    }
}

public struct CleanupCandidateScanResult: Equatable, Sendable {
    public let candidates: [CleanupCandidate]
    public let issues: [ScanIssue]
    public let issueCounts: ScanIssueCounts

    public init(candidates: [CleanupCandidate], issues: [ScanIssue], issueCounts: ScanIssueCounts? = nil) {
        self.candidates = candidates
        self.issues = issues
        self.issueCounts = issueCounts ?? ScanIssueCounts(issues: issues)
    }
}

public enum CleanupRuleCatalog {
    private struct Catalog: Decodable {
        let rules: [CleanupRule]
    }

    public static func load() throws -> [CleanupRule] {
        guard let url = Bundle.module.url(forResource: "CleanupRules", withExtension: "json") else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(Catalog.self, from: data).rules
    }
}
