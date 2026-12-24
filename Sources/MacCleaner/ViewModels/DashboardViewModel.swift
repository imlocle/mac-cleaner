import Combine
import Foundation
import MacCleanerCore
import OSLog

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published private(set) var storageUsage: StorageUsage?
    @Published private(set) var storageError: String?
    @Published private(set) var scanResult: DirectoryScanResult?
    @Published private(set) var scanProgress: DirectoryScanProgress?
    @Published private(set) var isScanning = false
    @Published private(set) var scanError: String?
    @Published private(set) var lastScanDate: Date?

    private let storageInfoService = StorageInfoService()
    private let scanner = HomeDirectoryScanner()
    private let logger = Logger(subsystem: "MacCleaner", category: "HomeScan")
    private var scanTask: Task<Void, Never>?
    private var rescanAfterCancellation = false

    init() {
        refreshStorage()
    }

    func refreshStorage() {
        do {
            storageUsage = try storageInfoService.readSystemVolume()
            storageError = nil
        } catch {
            storageUsage = nil
            storageError = error.localizedDescription
        }
    }

    func startScan() {
        guard scanTask == nil else { return }

        scanError = nil
        scanProgress = nil
        isScanning = true
        let startedAt = Date()
        let progressThrottle = ScanProgressThrottle()

        scanTask = Task { [weak self] in
            guard let self else { return }

            do {
                let settings = LocalSettingsStore.load()
                let result = try await scanner.scanHomeDirectory(
                    excludedPaths: settings.excludedDirectories,
                    includeHiddenItems: settings.includeHiddenItems
                ) { [weak self] progress in
                    guard progressThrottle.shouldPublish() else { return }
                    Task { @MainActor [weak self] in
                        self?.scanProgress = progress
                    }
                }
                scanResult = result
                lastScanDate = Date()
                logger.info("Home scan finished in \(Date().timeIntervalSince(startedAt), format: .fixed(precision: 2))s; entries=\(result.entries.count), issues=\(result.issueCounts.total), partial=\(result.isPartial, privacy: .public)")
            } catch is CancellationError {
                scanError = "Scan cancelled. No files were changed."
            } catch {
                scanError = error.localizedDescription
            }

            isScanning = false
            scanTask = nil
            if rescanAfterCancellation {
                rescanAfterCancellation = false
                startScan()
            }
        }
    }

    func rescan() {
        guard isScanning else {
            startScan()
            return
        }
        rescanAfterCancellation = true
        scanTask?.cancel()
    }

    func cancelScan() {
        scanTask?.cancel()
    }
}

private final class ScanProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private let interval: TimeInterval
    private var lastPublish = Date.distantPast

    init(interval: TimeInterval = 0.2) {
        self.interval = interval
    }

    func shouldPublish() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = Date()
        guard now.timeIntervalSince(lastPublish) >= interval else { return false }
        lastPublish = now
        return true
    }
}
