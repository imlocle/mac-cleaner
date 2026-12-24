import Darwin
import Foundation

public struct CleanupPathValidator: Sendable {
    public enum ValidationError: LocalizedError, Equatable {
        case invalidPath(String)
        case notApproved(String)
        case outsideAllowedRoot(String)
        case protectedPath(String)
        case systemPath(String)
        case missingPath(String)
        case symbolicLink(String)
        case ancestorNotDirectory(String)
        case sensitiveContent(String)
        case inspectionLimit(String)
        case inspectionFailed(String)

        public var errorDescription: String? {
            switch self {
            case let .invalidPath(path): "Invalid cleanup path: \(path)"
            case let .notApproved(path): "This path was not in the reviewed cleanup selection: \(path)"
            case let .outsideAllowedRoot(path): "Cleanup is not allowed outside the approved location: \(path)"
            case let .protectedPath(path): "This path is protected: \(path)"
            case let .systemPath(path): "System paths cannot be selected for cleanup: \(path)"
            case let .missingPath(path): "This path no longer exists: \(path)"
            case let .symbolicLink(path): "Cleanup will not follow a symbolic link: \(path)"
            case let .ancestorNotDirectory(path): "A parent path is not a directory: \(path)"
            case let .sensitiveContent(path): "This item contains protected files or project data: \(path)"
            case let .inspectionLimit(path): "The safety inspection reached its entry limit and cannot verify this item: \(path)"
            case let .inspectionFailed(path): "MacCleaner could not inspect this item safely: \(path)"
            }
        }
    }

    public init() {}

    public func validate(
        path: String,
        approvedPath: String,
        allowedRoot: String,
        protectedPaths: [String] = [],
        inspectDirectoryContents: Bool = true,
        contentPolicy: CleanupContentPolicy = .conservative,
        maximumInspectedEntries: Int = 100_000
    ) throws -> URL {
        guard isAbsoluteWithoutTraversal(path),
              isAbsoluteWithoutTraversal(approvedPath),
              isAbsoluteWithoutTraversal(allowedRoot) else {
            throw ValidationError.invalidPath(path)
        }

        let normalizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        let normalizedApproved = URL(fileURLWithPath: approvedPath).standardizedFileURL.path
        let normalizedAllowedRoot = URL(fileURLWithPath: allowedRoot).standardizedFileURL.path

        guard normalizedPath != "/" else { throw ValidationError.systemPath(normalizedPath) }
        guard normalizedPath == normalizedApproved else {
            throw ValidationError.notApproved(normalizedPath)
        }
        guard isWithin(normalizedPath, root: normalizedAllowedRoot) else {
            throw ValidationError.outsideAllowedRoot(normalizedPath)
        }

        let protectedRoots = Self.systemProtectedRoots + Self.defaultUserProtectedRoots + protectedPaths.map {
            URL(fileURLWithPath: $0).standardizedFileURL.path
        }
        guard !protectedRoots.contains(where: { isWithin(normalizedPath, root: $0) || isWithin($0, root: normalizedPath) }) else {
            throw ValidationError.protectedPath(normalizedPath)
        }
        guard !Self.systemProtectedRoots.contains(where: { isWithin(normalizedPath, root: $0) }) else {
            throw ValidationError.systemPath(normalizedPath)
        }

        try validatePathComponents(normalizedPath)
        if inspectDirectoryContents {
            try validateContentsIfDirectory(
                at: URL(fileURLWithPath: normalizedPath),
                contentPolicy: contentPolicy,
                maximumEntries: max(1, maximumInspectedEntries)
            )
        }
        return URL(fileURLWithPath: normalizedPath)
    }

    private func validatePathComponents(_ path: String) throws {
        let components = URL(fileURLWithPath: path).pathComponents
        var current = "/"

        for (index, component) in components.dropFirst().enumerated() {
            current = URL(fileURLWithPath: current).appendingPathComponent(component).path
            var metadata = stat()
            guard readMetadata(at: URL(fileURLWithPath: current), into: &metadata) else {
                throw ValidationError.missingPath(current)
            }
            let kind = metadata.st_mode & S_IFMT
            if kind == S_IFLNK {
                throw ValidationError.symbolicLink(current)
            }
            if index < components.count - 2 && kind != S_IFDIR {
                throw ValidationError.ancestorNotDirectory(current)
            }
        }
    }

    private func validateContentsIfDirectory(at url: URL, contentPolicy: CleanupContentPolicy, maximumEntries: Int) throws {
        if Self.isSensitiveName(url.lastPathComponent, contentPolicy: contentPolicy)
            || Self.isSourceCodeName(url.lastPathComponent, contentPolicy: contentPolicy)
            || Self.isProjectMetadataName(url.lastPathComponent, contentPolicy: contentPolicy) {
            throw ValidationError.sensitiveContent(url.path)
        }
        var rootMetadata = stat()
        guard readMetadata(at: url, into: &rootMetadata) else {
            throw ValidationError.missingPath(url.path)
        }
        guard rootMetadata.st_mode & S_IFMT == S_IFDIR else { return }

        let fileManager = FileManager()
        var inspectionFailure: String?
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: nil,
            options: [],
            errorHandler: { failedURL, _ in
                inspectionFailure = failedURL.path
                return false
            }
        ) else { throw ValidationError.inspectionFailed(url.path) }

        var inspectedEntries = 0
        while let item = enumerator.nextObject() as? URL {
            guard inspectedEntries < maximumEntries else {
                throw ValidationError.inspectionLimit(url.path)
            }
            inspectedEntries += 1
            var metadata = stat()
            guard readMetadata(at: item, into: &metadata) else {
                throw ValidationError.inspectionFailed(item.path)
            }
            let kind = metadata.st_mode & S_IFMT
            if kind == S_IFLNK {
                enumerator.skipDescendants()
                continue
            }
            if Self.isSensitiveName(item.lastPathComponent, contentPolicy: contentPolicy)
                || Self.isSourceCodeName(item.lastPathComponent, contentPolicy: contentPolicy)
                || Self.isProjectMetadataName(item.lastPathComponent, contentPolicy: contentPolicy) {
                throw ValidationError.sensitiveContent(item.path)
            }
        }
        if let inspectionFailure { throw ValidationError.inspectionFailed(inspectionFailure) }
    }

    private func isAbsoluteWithoutTraversal(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.split(separator: "/").contains("..")
    }

    private func isWithin(_ path: String, root: String) -> Bool {
        path == root || path.hasPrefix(root.hasSuffix("/") ? root : "\(root)/")
    }

    private func readMetadata(at url: URL, into metadata: inout stat) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return Darwin.lstat(path, &metadata) == 0
        }
    }

    private static func isSensitiveName(_ name: String, contentPolicy: CleanupContentPolicy) -> Bool {
        let lower = name.lowercased()
        let credentialNames: Set<String> = [
            ".ssh", ".gnupg", ".aws", ".git", ".env", "id_rsa", "id_ed25519", "id_ecdsa",
            "authorized_keys", "credentials", "credentials.json", "secrets", "secrets.json",
            "keychain", "keychains", ".npmrc", ".pypirc", ".netrc", "netrc"
        ]
        let credentials = ["pem", "p12", "pfx", "key", "mobileprovision"]
        if credentialNames.contains(lower)
            || lower.hasPrefix(".env.")
            || credentials.contains(URL(fileURLWithPath: lower).pathExtension) {
            return true
        }
        guard contentPolicy == .conservative else { return false }
        return ["sqlite", "sqlite3", "db", "realm"].contains(URL(fileURLWithPath: lower).pathExtension)
    }

    private static func isProjectMetadataName(_ name: String, contentPolicy: CleanupContentPolicy) -> Bool {
        guard contentPolicy != .none else { return false }
        return [".git", "Package.swift", "Cargo.toml", "pyproject.toml", "go.mod", "Dockerfile"].contains(name)
    }

    private static func isSourceCodeName(_ name: String, contentPolicy: CleanupContentPolicy) -> Bool {
        guard contentPolicy != .none else { return false }
        let sourceExtensions: Set<String> = [
            "swift", "m", "mm", "h", "c", "cc", "cpp", "rs", "go", "py", "js", "jsx",
            "ts", "tsx", "java", "kt", "kts", "rb", "php", "sh", "bash", "zsh", "cs", "fs"
        ]
        return sourceExtensions.contains(URL(fileURLWithPath: name.lowercased()).pathExtension)
    }

    private static let systemProtectedRoots = [
        "/System", "/Library", "/private", "/usr", "/bin", "/sbin", "/etc", "/var", "/Applications/Utilities"
    ]

    private static let defaultUserProtectedRoots = [
        ".ssh", ".gnupg", ".aws", ".config/gcloud", "Library/Keychains",
        "Documents", "Downloads", "Pictures", "Movies", "Music"
    ].map { NSHomeDirectory() + "/" + $0 }
}
