import Foundation

public enum FileSystemEntryKind: String, CaseIterable, Codable, Sendable {
    case directory
    case file
    case symbolicLink
    case other
}

public enum StorageCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case personalFiles = "Personal Files"
    case applicationData = "Application Data"
    case developerTools = "Developer Tools"
    case applications = "Applications"
    case hiddenItems = "Hidden Items"
    case other = "Other"

    public var id: Self { self }

    public static func classify(relativePath: String, isHidden: Bool = false) -> StorageCategory {
        let components = relativePath
            .split(separator: "/")
            .map { $0.lowercased() }
        let developerMarkers: Set<String> = [
            ".cargo", ".conda", ".docker", ".gradle", ".m2", ".npm", ".pnpm-store",
            ".rustup", ".yarn", "android", "cargo", "conda", "docker", "go", "gradle",
            "node_modules", "python", "venv", "virtualenv"
        ]

        if components.contains(where: developerMarkers.contains)
            || (components.first == "library" && components.dropFirst().first == "developer")
            || (components.first == "library" && components.dropFirst().first == "caches"
                && components.contains("homebrew")) {
            return .developerTools
        }

        guard let first = components.first else { return .other }
        if first == "applications" { return .applications }
        if first == "library" { return .applicationData }
        if ["desktop", "documents", "downloads", "movies", "music", "pictures", "public"].contains(first) {
            return .personalFiles
        }
        if isHidden || components.contains(where: { $0.hasPrefix(".") }) { return .hiddenItems }
        return .other
    }
}

public struct FileSystemEntry: Identifiable, Equatable, Sendable {
    public let path: String
    public let parentPath: String
    public let name: String
    public let kind: FileSystemEntryKind
    public let isHidden: Bool
    public let category: StorageCategory
    public let allocatedBytes: UInt64
    public let logicalBytes: UInt64
    public let fileCount: UInt64

    public var id: String { path }

    public init(
        path: String,
        parentPath: String,
        name: String,
        kind: FileSystemEntryKind,
        isHidden: Bool,
        category: StorageCategory,
        allocatedBytes: UInt64,
        logicalBytes: UInt64,
        fileCount: UInt64
    ) {
        self.path = path
        self.parentPath = parentPath
        self.name = name
        self.kind = kind
        self.isHidden = isHidden
        self.category = category
        self.allocatedBytes = allocatedBytes
        self.logicalBytes = logicalBytes
        self.fileCount = fileCount
    }
}
