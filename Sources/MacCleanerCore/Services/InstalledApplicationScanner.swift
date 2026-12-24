import Darwin
import Foundation

public struct InstalledApplicationScanner: Sendable {
    private let sizeReader = FileSystemSizeReader()

    public init() {}

    public func scan(
        roots: [URL]? = nil,
        homeDirectory: URL? = nil,
        progress: @escaping @Sendable (Int, Int, String) -> Void = { _, _, _ in }
    ) async -> ApplicationCatalogResult {
        let fileManager = FileManager()
        let home = (homeDirectory ?? fileManager.homeDirectoryForCurrentUser).standardizedFileURL
        let searchRoots = roots ?? [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true)
        ]
        var appURLs: [URL] = []
        var issues: [ScanIssue] = []
        var issueCounts = ScanIssueCounts()

        for root in searchRoots {
            var rootMetadata = stat()
            guard readMetadata(at: root, into: &rootMetadata) else {
                let code = errno
                if code != ENOENT && code != ENOTDIR { append(issue(for: root, errorCode: code), to: &issues, counts: &issueCounts) }
                continue
            }
            guard rootMetadata.st_mode & S_IFMT == S_IFDIR else { continue }
            let children: [URL]
            do {
                children = try fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            } catch {
                append(issue(for: root, error: error), to: &issues, counts: &issueCounts)
                continue
            }
            for child in children where child.pathExtension == "app" {
                var metadata = stat()
                guard readMetadata(at: child, into: &metadata) else {
                    let code = errno
                    if code == EACCES || code == EPERM { append(issue(for: child, errorCode: code), to: &issues, counts: &issueCounts) }
                    continue
                }
                guard metadata.st_mode & S_IFMT == S_IFDIR else {
                    continue
                }
                appURLs.append(child.standardizedFileURL)
            }
        }

        appURLs.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var applications: [InstalledApplication] = []

        for (index, appURL) in appURLs.enumerated() {
            if Task.isCancelled { break }
            progress(index, appURLs.count, appURL.path)
            let metadata = readBundleMetadata(at: appURL)
            let appSize: FileSystemSize
            do {
                appSize = try await sizeReader.measure(at: appURL)
                issueCounts.merge(appSize.issueCounts)
                for issue in appSize.issues { appendSample(issue, to: &issues) }
            } catch {
                append(issue(for: appURL, error: error), to: &issues, counts: &issueCounts)
                appSize = FileSystemSize(allocatedBytes: 0, logicalBytes: 0, fileCount: 0)
            }

            let associationResult = await associatedData(
                for: metadata.bundleIdentifier,
                home: home,
                fileManager: fileManager
            )
            if Task.isCancelled { break }
            issueCounts.merge(associationResult.issueCounts)
            for issue in associationResult.issues { appendSample(issue, to: &issues) }
            applications.append(InstalledApplication(
                path: appURL.path,
                name: metadata.displayName,
                bundleIdentifier: metadata.bundleIdentifier,
                size: appSize,
                associatedData: associationResult.items
            ))
        }

        return ApplicationCatalogResult(applications: applications, issues: issues, issueCounts: issueCounts)
    }

    public func installedBundleIdentifiers(
        roots: [URL]? = nil,
        homeDirectory: URL? = nil
    ) async -> (identifiers: Set<String>, issues: [ScanIssue]) {
        let fileManager = FileManager()
        let home = (homeDirectory ?? fileManager.homeDirectoryForCurrentUser).standardizedFileURL
        let searchRoots = roots ?? [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true)
        ]
        var identifiers = Set<String>()
        var issues: [ScanIssue] = []
        for root in searchRoots {
            var rootMetadata = stat()
            guard readMetadata(at: root, into: &rootMetadata) else {
                let code = errno
                if code != ENOENT && code != ENOTDIR && issues.count < 100 {
                    issues.append(issue(for: root, errorCode: code))
                }
                continue
            }
            guard rootMetadata.st_mode & S_IFMT == S_IFDIR else { continue }
            let children: [URL]
            do {
                children = try fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            } catch {
                let value = error as NSError
                if value.domain == NSPOSIXErrorDomain && (value.code == ENOENT || value.code == ENOTDIR) { continue }
                if issues.count < 100 { issues.append(issue(for: root, error: error)) }
                continue
            }
            for appURL in children where appURL.pathExtension == "app" {
                var metadata = stat()
                guard readMetadata(at: appURL, into: &metadata), metadata.st_mode & S_IFMT == S_IFDIR else { continue }
                if let identifier = readBundleMetadata(at: appURL).bundleIdentifier,
                   isValidBundleIdentifier(identifier) {
                    identifiers.insert(identifier.lowercased())
                }
            }
        }
        return (identifiers, issues)
    }

    private func associatedData(
        for bundleIdentifier: String?,
        home: URL,
        fileManager: FileManager
    ) async -> (items: [ApplicationAssociatedData], issues: [ScanIssue], issueCounts: ScanIssueCounts) {
        guard let bundleIdentifier, isValidBundleIdentifier(bundleIdentifier) else { return ([], [], ScanIssueCounts()) }
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let specs: [(String, String, CleanupRisk, Bool, String?)] = [
            ("Application Support/\(bundleIdentifier)", "Application Support", .protected, true, "May contain persistent app data and user-created files."),
            ("Caches/\(bundleIdentifier)", "Caches", .low, false, nil),
            ("Preferences/\(bundleIdentifier).plist", "Preferences", .protected, true, "Contains application settings."),
            ("Logs/\(bundleIdentifier)", "Logs", .conditional, false, "Logs may help diagnose recent problems."),
            ("Containers/\(bundleIdentifier)", "Container", .protected, true, "May contain databases, credentials, and user data."),
            ("HTTPStorages/\(bundleIdentifier)", "HTTP Storage", .protected, true, "May contain cookies or persistent session data."),
            ("Saved Application State/\(bundleIdentifier).savedState", "Saved State", .protected, true, "Contains persistent application state.")
        ]

        var items: [ApplicationAssociatedData] = []
        var issues: [ScanIssue] = []
        var issueCounts = ScanIssueCounts()
        for (relative, location, risk, isProtected, reason) in specs {
            if Task.isCancelled { break }
            let url = library.appending(path: relative).standardizedFileURL
            var metadata = stat()
            guard readMetadata(at: url, into: &metadata) else {
                let code = errno
                if code != ENOENT && code != ENOTDIR { append(issue(for: url, errorCode: code), to: &issues, counts: &issueCounts) }
                continue
            }
            if isProtected {
                items.append(ApplicationAssociatedData(
                    path: url.path,
                    name: url.lastPathComponent,
                    location: location,
                    size: FileSystemSize(allocatedBytes: 0, logicalBytes: 0, fileCount: 0),
                    risk: risk,
                    isProtected: true,
                    protectionReason: reason,
                    sizeIsMeasured: false
                ))
                continue
            }
            do {
                let size = try await sizeReader.measure(
                    at: url,
                    contentPolicy: risk == .low ? .regenerableCache : .conservative
                )
                issueCounts.merge(size.issueCounts)
                for issue in size.issues { appendSample(issue, to: &issues) }
                items.append(ApplicationAssociatedData(
                    path: url.path,
                    name: url.lastPathComponent,
                    location: location,
                    size: size,
                    risk: risk,
                    isProtected: isProtected,
                    protectionReason: reason,
                    sizeIsMeasured: true
                ))
            } catch {
                append(issue(for: url, error: error), to: &issues, counts: &issueCounts)
            }
        }
        return (items.sorted { $0.size.allocatedBytes > $1.size.allocatedBytes }, issues, issueCounts)
    }

    private func readBundleMetadata(at appURL: URL) -> (displayName: String, bundleIdentifier: String?) {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let propertyList = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let info = propertyList as? [String: Any] else {
            return (appURL.deletingPathExtension().lastPathComponent, nil)
        }
        let displayName = info["CFBundleDisplayName"] as? String
            ?? info["CFBundleName"] as? String
            ?? appURL.deletingPathExtension().lastPathComponent
        return (displayName, info["CFBundleIdentifier"] as? String)
    }

    private func isValidBundleIdentifier(_ identifier: String) -> Bool {
        let components = identifier.split(separator: ".")
        guard components.count >= 2 else { return false }
        return components.allSatisfy { component in
            !component.isEmpty && component.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }
    }

    private func readMetadata(at url: URL, into metadata: inout stat) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return Darwin.lstat(path, &metadata) == 0
        }
    }

    private func append(_ issue: ScanIssue, to issues: inout [ScanIssue], counts: inout ScanIssueCounts) {
        counts.record(issue.kind)
        appendSample(issue, to: &issues)
    }

    private func appendSample(_ issue: ScanIssue, to issues: inout [ScanIssue]) {
        if issues.count < 200 { issues.append(issue) }
    }

    private func issue(for url: URL, error: Error) -> ScanIssue {
        let value = error as NSError
        let permissionDenied = (value.domain == NSPOSIXErrorDomain && (value.code == 1 || value.code == 13))
            || value.code == NSFileReadNoPermissionError
            || value.localizedDescription.localizedCaseInsensitiveContains("operation not permitted")
        return ScanIssue(path: url.path, message: error.localizedDescription, kind: permissionDenied ? .permissionRestricted : .readError)
    }

    private func issue(for url: URL, errorCode: Int32) -> ScanIssue {
        ScanIssue(
            path: url.path,
            message: String(cString: strerror(errorCode)),
            kind: errorCode == EACCES || errorCode == EPERM ? .permissionRestricted : .readError
        )
    }
}
