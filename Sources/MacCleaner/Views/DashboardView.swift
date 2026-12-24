import MacCleanerCore
import SwiftUI

struct DashboardView: View {
    @ObservedObject var viewModel: DashboardViewModel
    @ObservedObject var cleanupViewModel: CleanupViewModel
    let onOpenCleanup: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                pageHeader

                if let storageUsage = viewModel.storageUsage {
                    StorageUsageCard(usage: storageUsage)
                } else {
                    MessageCard(
                        symbol: "externaldrive",
                        title: "Storage information unavailable",
                        message: viewModel.storageError ?? "macOS did not return volume capacity."
                    ) {
                        Button("Retry") { viewModel.refreshStorage() }
                    }
                }

                CleanupEstimateCard(viewModel: cleanupViewModel, onOpenCleanup: onOpenCleanup)

                if let result = viewModel.scanResult {
                    StorageCategoryBreakdown(
                        totals: result.categoryTotals
                    )
                }

                ScanStatusView(viewModel: viewModel)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Largest home folders")
                            .font(.title2.weight(.semibold))
                        Spacer()
                        if let lastScanDate = viewModel.lastScanDate {
                            Text("Scanned \(lastScanDate.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let result = viewModel.scanResult {
                        DirectoryTable(directories: Array(result.directories.prefix(6)))
                        if result.isPartial {
                            Label("This scan reached the \(result.entryLimit?.formatted() ?? "configured") entry limit. Folder totals are partial; add exclusions in Settings to keep the scan smaller.", systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ScanIssuesSummary(issues: result.issues, counts: result.issueCounts)
                    } else if !viewModel.isScanning {
                        MessageCard(
                            symbol: "folder.badge.questionmark",
                            title: "See where your space is going",
                            message: "Scan your home folder to compare its largest directories. The scan is read-only."
                        )
                    }
                }

                if let scanError = viewModel.scanError {
                    Label(scanError, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(28)
            .frame(maxWidth: 1_050, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onChange(of: viewModel.lastScanDate) { _, _ in
            if let result = viewModel.scanResult { cleanupViewModel.addSnapshotCandidates(result) }
        }
    }

    private var pageHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Overview")
                    .font(.largeTitle.weight(.bold))
                Text("Understand your Mac’s storage at a glance.")
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Refresh Storage", systemImage: "arrow.clockwise") {
                viewModel.refreshStorage()
            }
            .buttonStyle(.bordered)

            Button {
                if viewModel.isScanning {
                    viewModel.cancelScan()
                } else {
                    viewModel.startScan()
                }
            } label: {
                Label(
                    viewModel.isScanning ? "Cancel Scan" : "Scan Storage",
                    systemImage: viewModel.isScanning ? "stop.fill" : "magnifyingglass"
                )
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

private struct CleanupEstimateCard: View {
    @ObservedObject var viewModel: CleanupViewModel
    let onOpenCleanup: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 34)

            VStack(alignment: .leading, spacing: 4) {
                Text("Estimated cleanup opportunities")
                    .font(.headline)
                if viewModel.isScanning {
                    Text("Checking known cache locations…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Text(viewModel.hasScanned
                         ? "\(formatBytes(viewModel.estimatedReclaimableBytes)) in reviewed cache and log locations"
                         : "Review known cache and log locations when you’re ready.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Button("Review Cleanup") { onOpenCleanup() }
                    .buttonStyle(.bordered)
                if !viewModel.hasScanned && !viewModel.isScanning {
                    Button("Scan Cleanup Locations") { viewModel.scanIfNeeded() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
    }
}

private struct StorageUsageCard: View {
    let usage: StorageUsage

    var body: some View {
        HStack(spacing: 28) {
            ZStack {
                Circle()
                    .stroke(.quaternary, lineWidth: 13)
                Circle()
                    .trim(from: 0, to: usage.utilization)
                    .stroke(
                        Color.accentColor,
                        style: StrokeStyle(lineWidth: 13, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Text("\(Int(usage.utilization * 100))%")
                        .font(.title2.weight(.bold))
                    Text("used")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 112, height: 112)
            .accessibilityLabel("\(Int(usage.utilization * 100)) percent of disk capacity used")

            VStack(alignment: .leading, spacing: 8) {
                Text("Macintosh HD")
                    .font(.title2.weight(.semibold))
                Text("System volume capacity")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack(spacing: 30) {
                    StorageMetric(title: "Used", bytes: usage.usedBytes)
                    StorageMetric(title: "Available", bytes: usage.availableBytes)
                    StorageMetric(title: "Total", bytes: usage.totalBytes)
                }
                .padding(.top, 4)
            }

            Spacer(minLength: 0)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.quaternary))
    }
}

private struct StorageMetric: View {
    let title: String
    let bytes: UInt64

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(formatBytes(bytes))
                .font(.headline.monospacedDigit())
        }
    }
}

struct DirectoryTable: View {
    let directories: [DirectorySize]

    var body: some View {
        VStack(spacing: 0) {
            if directories.isEmpty {
                Text("No directories were found in your home folder.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
            } else {
                ForEach(Array(directories.enumerated()), id: \.element.id) { index, directory in
                    DirectoryRow(directory: directory)
                    if index < directories.count - 1 {
                        Divider().padding(.leading, 48)
                    }
                }
            }
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
    }
}

private struct DirectoryRow: View {
    let directory: DirectorySize

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 3) {
                Text(directory.name)
                    .font(.body.weight(.medium))
                Text(directory.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 16)

            VStack(alignment: .trailing, spacing: 3) {
                Text(formatBytes(directory.allocatedBytes))
                    .font(.body.monospacedDigit().weight(.medium))
                Text("\(directory.fileCount.formatted()) files")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct ScanStatusView: View {
    @ObservedObject var viewModel: DashboardViewModel

    var body: some View {
        if viewModel.isScanning {
            VStack(alignment: .leading, spacing: 8) {
                if let fraction = viewModel.scanProgress?.fractionCompleted {
                    ProgressView(value: fraction)
                } else {
                    ProgressView()
                }

                if let progress = viewModel.scanProgress {
                    Text(
                        "Scanning \(progress.currentDirectoryName ?? "home folder") · " +
                        "\(progress.scannedItems.formatted()) items checked"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                } else {
                    Text("Preparing to scan your home folder…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct ScanIssuesSummary: View {
    let issues: [ScanIssue]
    var counts: ScanIssueCounts? = nil

    private var summaryCounts: ScanIssueCounts { counts ?? ScanIssueCounts(issues: issues) }
    private var visibleSampleCount: Int { min(issues.count, 100) }

    var body: some View {
        if summaryCounts.total > 0 {
            DisclosureGroup {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(issues.prefix(100)) { issue in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.path)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                            Text("\(issue.kind.label) · \(issue.message)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if summaryCounts.total > visibleSampleCount {
                        Text("Showing \(visibleSampleCount.formatted()) diagnostic samples for \(summaryCounts.total.formatted()) total findings.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 8)
            } label: {
                Text("\(summaryCounts.permissionRestricted.formatted()) permission restricted · \(summaryCounts.protectedContent.formatted()) intentionally protected · \(summaryCounts.readErrors.formatted()) read errors · \(summaryCounts.unclassified.formatted()) unclassified")
            }
            .font(.callout)
            .padding(.horizontal, 4)
            .padding(.top, 8)
        }
    }
}

struct CleanupScanSummary: View {
    @ObservedObject var viewModel: CleanupViewModel
    var developerOnly = false

    private var candidates: [CleanupCandidate] {
        developerOnly ? viewModel.candidates.filter(\.rule.developerTool) : viewModel.candidates
    }

    private var eligibleCount: Int { candidates.filter(\.canBeSelected).count }
    private var protectedCount: Int {
        candidates.filter { $0.rule.protected || $0.isProtectedBySettings }.count
            + viewModel.issueCounts.protectedContent
    }

    var body: some View {
        GroupBox("Scan results") {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(eligibleCount.formatted()) eligible candidates · \(protectedCount.formatted()) protected candidates · \(viewModel.issueCounts.protectedContent.formatted()) protected contents · \(viewModel.issueCounts.permissionRestricted.formatted()) permission restricted · \(viewModel.issueCounts.unclassified.formatted()) unclassified · \(viewModel.issueCounts.readErrors.formatted()) filesystem read errors")
                    .font(.callout)
                Text("Unknown locations are not guessed or offered for cleanup. Protected candidate counts are known paths counted without traversing their contents; protected-content counts are files found inside eligible locations. Permission-restricted items may become visible after macOS access changes and a new scan.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)
        }
    }
}

struct MessageCard<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    init(
        symbol: String,
        title: String,
        message: String,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 34)

            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                actions
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
    }
}

func formatBytes(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
}
