import Combine
import Foundation
import MacCleanerCore
import OSLog

enum LargeFileSortOrder: String, CaseIterable, Identifiable, Sendable {
    case largestFirst = "Largest First"
    case smallestFirst = "Smallest First"
    case name = "Name A–Z"
    var id: Self { self }
}

@MainActor
final class LargeFilesViewModel: ObservableObject {
    @Published private(set) var entries: [FileSystemEntry] = []
    @Published private(set) var totalCount = 0
    @Published private(set) var isUpdating = false
    @Published var order: LargeFileSortOrder = .largestFirst
    private let logger = Logger(subsystem: "MacCleaner", category: "LargeFiles")

    private var updateTask: Task<Void, Never>?
    private var generation = 0
    private var currentSnapshotID: UUID?
    private var currentMinimum: UInt64?
    private var currentOrder: LargeFileSortOrder?

    func update(scanResult: DirectoryScanResult?, minimumLogicalSize: UInt64, order: LargeFileSortOrder) {
        if let scanResult,
           scanResult.id == currentSnapshotID,
           minimumLogicalSize == currentMinimum,
           order == currentOrder { return }
        generation += 1
        let currentGeneration = generation
        updateTask?.cancel()
        guard let scanResult else {
            currentSnapshotID = nil
            currentMinimum = nil
            currentOrder = nil
            entries = []
            totalCount = 0
            isUpdating = false
            return
        }

        currentSnapshotID = scanResult.id
        currentMinimum = minimumLogicalSize
        currentOrder = order
        isUpdating = true
        let startedAt = Date()
        let snapshot = scanResult.entries
        updateTask = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                let matches = snapshot.filter { $0.kind == .file && $0.logicalBytes >= minimumLogicalSize }
                let sorted = matches.sorted { Self.isOrderedBefore($0, $1, order: order) }
                return (Array(sorted.prefix(200)), matches.count)
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, let self, self.generation == currentGeneration else { return }
            self.entries = result.0
            self.totalCount = result.1
            self.isUpdating = false
            let elapsed = Date().timeIntervalSince(startedAt)
            if elapsed >= 0.05 {
                self.logger.info("Large-file results prepared in \(elapsed, format: .fixed(precision: 2))s; matching=\(result.1), shown=\(result.0.count)")
            }
        }
    }

    private nonisolated static func isOrderedBefore(_ lhs: FileSystemEntry, _ rhs: FileSystemEntry, order: LargeFileSortOrder) -> Bool {
        switch order {
        case .largestFirst:
            if lhs.logicalBytes == rhs.logicalBytes {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return lhs.logicalBytes > rhs.logicalBytes
        case .smallestFirst:
            if lhs.logicalBytes == rhs.logicalBytes {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return lhs.logicalBytes < rhs.logicalBytes
        case .name:
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
