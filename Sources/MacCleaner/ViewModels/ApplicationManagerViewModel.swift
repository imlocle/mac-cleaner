import AppKit
import Combine
import Foundation
import MacCleanerCore
import OSLog

struct ApplicationRemovalItem: Identifiable {
    let path: String
    let name: String
    let category: String
    let allocatedBytes: UInt64
    let allowedRoot: String
    let inspectContents: Bool
    let contentPolicy: CleanupContentPolicy

    var id: String { path }
}

@MainActor
final class ApplicationManagerViewModel: ObservableObject {
    @Published private(set) var applications: [InstalledApplication] = []
    @Published private(set) var issues: [ScanIssue] = []
    @Published private(set) var issueCounts = ScanIssueCounts()
    @Published private(set) var isScanning = false
    @Published private(set) var isRemoving = false
    @Published private(set) var hasScanned = false
    @Published private(set) var removalGeneration = 0
    @Published private(set) var scanError: String?
    @Published private(set) var operationMessage: String?
    @Published var selectedApplicationPath: String?
    @Published var selectedRemovalPaths: Set<String> = []
    @Published var isShowingConfirmation = false

    private let scanner = InstalledApplicationScanner()
    private let cleanupService = CleanupService()
    private let logger = Logger(subsystem: "MacCleaner", category: "ApplicationScan")
    private var history: CleanupHistoryViewModel?
    private var scanTask: Task<Void, Never>?
    private var rescanAfterCurrent = false

    var selectedApplication: InstalledApplication? {
        applications.first { $0.path == selectedApplicationPath }
    }

    var selectedRemovalItems: [ApplicationRemovalItem] {
        var items: [ApplicationRemovalItem] = []
        for application in applications {
            if selectedRemovalPaths.contains(application.path), !isRunning(application), !isPathProtected(application.path), application.size.issueCounts.total == 0 {
                let url = URL(fileURLWithPath: application.path)
                items.append(ApplicationRemovalItem(
                    path: application.path,
                    name: application.name,
                    category: "Application",
                    allocatedBytes: application.size.allocatedBytes,
                    allowedRoot: url.deletingLastPathComponent().path,
                    inspectContents: false,
                    contentPolicy: .none
                ))
            }
            for data in application.associatedData where selectedRemovalPaths.contains(data.path)
                && !data.isProtected && data.size.issueCounts.total == 0 && !isPathProtected(data.path) {
                items.append(ApplicationRemovalItem(
                    path: data.path,
                    name: "\(application.name) · \(data.location)",
                    category: "Application Data",
                    allocatedBytes: data.size.allocatedBytes,
                    allowedRoot: data.path,
                    inspectContents: true,
                    contentPolicy: data.risk == .low ? .regenerableCache : .conservative
                ))
            }
        }
        return items
    }

    var selectedBytes: UInt64 {
        selectedRemovalItems.reduce(UInt64(0)) { current, item in
            let sum = current.addingReportingOverflow(item.allocatedBytes)
            return sum.overflow ? UInt64.max : sum.partialValue
        }
    }

    func scan(history: CleanupHistoryViewModel? = nil) {
        guard !isScanning, !isRemoving else { return }
        self.history = history ?? self.history
        isScanning = true
        scanError = nil
        operationMessage = nil
        let startedAt = Date()
        scanTask = Task { [weak self] in
            guard let self else { return }
            let result = await scanner.scan()
            guard !Task.isCancelled else {
                isScanning = false
                scanTask = nil
                rescanIfInvalidated()
                return
            }
            applications = result.applications
            issues = result.issues
            issueCounts = result.issueCounts
            logger.info("Application scan finished in \(Date().timeIntervalSince(startedAt), format: .fixed(precision: 2))s; apps=\(result.applications.count), issues=\(result.issueCounts.total)")
            hasScanned = true
            if selectedApplicationPath == nil || !applications.contains(where: { $0.path == selectedApplicationPath }) {
                selectedApplicationPath = applications.first?.path
            }
            selectedRemovalPaths.formIntersection(Set(applications.flatMap { app in
                [app.path] + app.associatedData.filter { !$0.isProtected && $0.size.issueCounts.total == 0 }.map(\.path)
            }))
            isScanning = false
            scanTask = nil
            rescanIfInvalidated()
        }
    }

    func scanIfNeeded(history: CleanupHistoryViewModel? = nil) {
        guard !hasScanned, !isScanning else { return }
        scan(history: history)
    }

    func invalidateScan() {
        if isScanning {
            rescanAfterCurrent = true
            scanTask?.cancel()
            return
        }
        hasScanned = false
    }

    private func rescanIfInvalidated() {
        guard rescanAfterCurrent else { return }
        rescanAfterCurrent = false
        hasScanned = false
        scan(history: history)
    }

    func isRunning(_ application: InstalledApplication) -> Bool {
        guard let identifier = application.bundleIdentifier else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty
    }

    func isPathProtected(_ path: String) -> Bool {
        let target = URL(fileURLWithPath: path).standardizedFileURL.path
        let roots = LocalSettingsStore.load().protectedPaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        return roots.contains { root in
            target == root || target.hasPrefix(root.hasSuffix("/") ? root : "\(root)/")
                || root.hasPrefix(target.hasSuffix("/") ? target : "\(target)/")
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    func canSelect(_ data: ApplicationAssociatedData) -> Bool {
        !data.isProtected && data.size.issueCounts.total == 0
    }

    func setSelected(_ selected: Bool, path: String) {
        guard let application = applications.first(where: { $0.path == path || $0.associatedData.contains(where: { $0.path == path }) }) else { return }
        if isPathProtected(path) { return }
        if application.path == path, isRunning(application) { return }
        if application.path == path, application.size.issueCounts.total > 0 { return }
        if let data = application.associatedData.first(where: { $0.path == path }), !canSelect(data) { return }
        if selected { selectedRemovalPaths.insert(path) }
        else { selectedRemovalPaths.remove(path) }
    }

    func removeSelected() async {
        let items = selectedRemovalItems
        guard !items.isEmpty else { return }
        isShowingConfirmation = false
        isRemoving = true
        let protectedPaths = LocalSettingsStore.load().protectedPaths
        let requests = items.map { item in
            TrashRequest(
                path: item.path,
                approvedPath: item.path,
                allowedRoot: item.allowedRoot,
                name: item.name,
                category: item.category,
                allocatedBytes: item.allocatedBytes,
                protectedPaths: protectedPaths,
                inspectDirectoryContents: item.inspectContents,
                contentPolicy: item.contentPolicy
            )
        }
        let results = await cleanupService.moveToTrash(requests)
        history?.append(results.map { result in
            CleanupHistoryRecord(
                name: result.request.name,
                path: result.request.path,
                category: result.request.category,
                allocatedBytes: result.request.allocatedBytes,
                succeeded: result.succeeded,
                trashPath: result.trashPath,
                errorMessage: result.errorMessage
            )
        })
        selectedRemovalPaths.subtract(results.filter(\.succeeded).map { $0.request.path })
        let successes = results.filter(\.succeeded).count
        if successes > 0 { removalGeneration += 1 }
        let failures = results.count - successes
        operationMessage = failures == 0
            ? "Moved \(successes) items to Trash. Space is released when you empty Trash."
            : "Moved \(successes) items to Trash; \(failures) could not be moved. See History for details."
        isRemoving = false
        scan(history: history)
    }
}
