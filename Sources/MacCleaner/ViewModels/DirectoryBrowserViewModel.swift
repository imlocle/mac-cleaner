import Combine
import Foundation
import MacCleanerCore
import OSLog

enum DirectorySortOrder: String, CaseIterable, Identifiable, Sendable {
    case largestFirst = "Largest First"
    case nameAscending = "Name A–Z"
    case nameDescending = "Name Z–A"
    case kind = "Type"

    var id: Self { self }
}

struct VisibleFileSystemEntry: Identifiable, Sendable {
    let entry: FileSystemEntry
    let depth: Int
    let hasChildren: Bool

    var id: String { entry.id }
}

@MainActor
final class DirectoryBrowserViewModel: ObservableObject {
    @Published var sortOrder: DirectorySortOrder = .largestFirst {
        didSet { if oldValue != sortOrder { scheduleVisibleRebuild() } }
    }
    @Published var showsHiddenItems = true {
        didSet { if oldValue != showsHiddenItems { scheduleVisibleRebuild() } }
    }
    @Published var searchText = "" {
        didSet { if oldValue != searchText { scheduleVisibleRebuild(debounce: true) } }
    }
    @Published private(set) var expandedPaths: Set<String> = []
    @Published private(set) var visibleRows: [VisibleFileSystemEntry] = []
    @Published private(set) var hasMoreVisibleRows = false

    private var homeDirectoryPath: String?
    private var installedSnapshotID: UUID?
    private var allEntries: [FileSystemEntry] = []
    private var entriesByParent: [String: [FileSystemEntry]] = [:]
    private var rebuildTask: Task<Void, Never>?
    private var rebuildGeneration = 0
    private let logger = Logger(subsystem: "MacCleaner", category: "DirectoryBrowser")

    func install(_ result: DirectoryScanResult?) {
        if let result, result.id == installedSnapshotID { return }
        if result == nil, installedSnapshotID == nil { return }
        guard let result else {
            rebuildGeneration += 1
            rebuildTask?.cancel()
            installedSnapshotID = nil
            homeDirectoryPath = nil
            allEntries = []
            entriesByParent = [:]
            expandedPaths = []
            visibleRows = []
            hasMoreVisibleRows = false
            return
        }

        installedSnapshotID = result.id
        homeDirectoryPath = result.homeDirectoryPath
        allEntries = result.entries
        entriesByParent = [:]
        expandedPaths = [result.homeDirectoryPath]
        rebuildGeneration += 1
        let generation = rebuildGeneration
        let entries = result.entries
        rebuildTask?.cancel()
        rebuildTask = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                Dictionary(grouping: entries, by: \.parentPath)
            }
            let parentIndex = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, let self, self.rebuildGeneration == generation else { return }
            self.entriesByParent = parentIndex
            self.scheduleVisibleRebuild()
        }
    }

    func toggleExpansion(for entry: FileSystemEntry) {
        guard entry.kind == .directory, hasChildren(entry.path) else { return }
        if expandedPaths.contains(entry.path) {
            expandedPaths.remove(entry.path)
        } else {
            expandedPaths.insert(entry.path)
        }
        scheduleVisibleRebuild()
    }

    func isExpanded(_ entry: FileSystemEntry) -> Bool {
        expandedPaths.contains(entry.path)
    }

    func hasChildren(_ path: String) -> Bool {
        !(entriesByParent[path] ?? []).isEmpty
    }

    private func scheduleVisibleRebuild(debounce: Bool = false) {
        rebuildGeneration += 1
        let generation = rebuildGeneration
        rebuildTask?.cancel()
        let entries = allEntries
        let entriesByParent = self.entriesByParent
        let homeDirectoryPath = self.homeDirectoryPath
        let expandedPaths = self.expandedPaths
        let showsHiddenItems = self.showsHiddenItems
        let searchText = self.searchText
        let sortOrder = self.sortOrder
        let startedAt = Date()
        rebuildTask = Task { [weak self] in
            if debounce { try? await Task.sleep(for: .milliseconds(120)) }
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) {
                Self.makeVisibleRows(
                    entries: entries,
                    entriesByParent: entriesByParent,
                    homeDirectoryPath: homeDirectoryPath,
                    expandedPaths: expandedPaths,
                    showsHiddenItems: showsHiddenItems,
                    searchText: searchText,
                    sortOrder: sortOrder
                )
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, let self, self.rebuildGeneration == generation else { return }
            self.visibleRows = result.rows
            self.hasMoreVisibleRows = result.hasMore
            let elapsed = Date().timeIntervalSince(startedAt)
            if elapsed >= 0.05 {
                self.logger.info("Directory view prepared in \(elapsed, format: .fixed(precision: 2))s; rows=\(result.rows.count), more=\(result.hasMore, privacy: .public)")
            }
        }
    }

    private nonisolated static func makeVisibleRows(
        entries: [FileSystemEntry],
        entriesByParent: [String: [FileSystemEntry]],
        homeDirectoryPath: String?,
        expandedPaths: Set<String>,
        showsHiddenItems: Bool,
        searchText: String,
        sortOrder: DirectorySortOrder
    ) -> (rows: [VisibleFileSystemEntry], hasMore: Bool) {
        let limit = 2_000
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            let matches = entries
                .filter { (showsHiddenItems || !$0.isHidden) && ($0.name.localizedCaseInsensitiveContains(query) || $0.path.localizedCaseInsensitiveContains(query)) }
                .sorted { isOrderedBefore($0, $1, order: sortOrder) }
            return (matches.prefix(limit).map { VisibleFileSystemEntry(entry: $0, depth: 0, hasChildren: false) }, matches.count > limit)
        }

        guard let homeDirectoryPath else { return ([], false) }
        var rows: [VisibleFileSystemEntry] = []
        let hasMore = appendChildren(
            of: homeDirectoryPath,
            depth: 0,
            entriesByParent: entriesByParent,
            expandedPaths: expandedPaths,
            showsHiddenItems: showsHiddenItems,
            sortOrder: sortOrder,
            limit: limit,
            rows: &rows
        )
        return (rows, hasMore)
    }

    private nonisolated static func appendChildren(
        of parentPath: String,
        depth: Int,
        entriesByParent: [String: [FileSystemEntry]],
        expandedPaths: Set<String>,
        showsHiddenItems: Bool,
        sortOrder: DirectorySortOrder,
        limit: Int,
        rows: inout [VisibleFileSystemEntry]
    ) -> Bool {
        let children = (entriesByParent[parentPath] ?? [])
            .filter { showsHiddenItems || !$0.isHidden }
            .sorted { isOrderedBefore($0, $1, order: sortOrder) }

        for entry in children {
            if rows.count >= limit { return true }
            let hasNestedChildren = entry.kind == .directory && !(entriesByParent[entry.path] ?? []).isEmpty
            rows.append(VisibleFileSystemEntry(entry: entry, depth: depth, hasChildren: hasNestedChildren))
            if hasNestedChildren && expandedPaths.contains(entry.path) {
                if appendChildren(
                    of: entry.path,
                    depth: depth + 1,
                    entriesByParent: entriesByParent,
                    expandedPaths: expandedPaths,
                    showsHiddenItems: showsHiddenItems,
                    sortOrder: sortOrder,
                    limit: limit,
                    rows: &rows
                ) { return true }
            }
        }
        return false
    }

    private nonisolated static func isOrderedBefore(_ lhs: FileSystemEntry, _ rhs: FileSystemEntry, order: DirectorySortOrder) -> Bool {
        switch order {
        case .largestFirst:
            if lhs.allocatedBytes == rhs.allocatedBytes {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return lhs.allocatedBytes > rhs.allocatedBytes
        case .nameAscending:
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        case .nameDescending:
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedDescending
        case .kind:
            let rank: (FileSystemEntryKind) -> Int = { kind in
                switch kind {
                case .directory: 0
                case .file: 1
                case .symbolicLink: 2
                case .other: 3
                }
            }
            if rank(lhs.kind) == rank(rhs.kind) {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return rank(lhs.kind) < rank(rhs.kind)
        }
    }
}
