import MacCleanerCore
import SwiftUI

struct DiskAnalyzerView: View {
    @ObservedObject var viewModel: DashboardViewModel
    @ObservedObject var settingsViewModel: SettingsViewModel
    @ObservedObject var browserModel: DirectoryBrowserViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                pageHeader
                ScanStatusView(viewModel: viewModel)

                if let result = viewModel.scanResult {
                    StorageCategoryBreakdown(
                        totals: result.categoryTotals
                    )

                    HStack {
                        Text("Home folder contents")
                            .font(.title2.weight(.semibold))
                        Spacer()
                        TextField("Search files and folders", text: $browserModel.searchText)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 260)
                        Toggle("Show hidden", isOn: $browserModel.showsHiddenItems)
                            .toggleStyle(.switch)
                            .disabled(!settingsViewModel.settings.includeHiddenItems)
                            .fixedSize()
                        Picker("Sort", selection: $browserModel.sortOrder) {
                            ForEach(DirectorySortOrder.allCases) { order in
                                Text(order.rawValue).tag(order)
                            }
                        }
                        .pickerStyle(.menu)
                        .fixedSize()
                    }

                    DirectoryTreeTable(viewModel: browserModel)
                    if browserModel.hasMoreVisibleRows {
                        Text("Showing the first 2,000 visible matches. Narrow the search or collapse folders to browse more quickly.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ScanIssuesSummary(issues: result.issues, counts: result.issueCounts)
                    if result.isPartial {
                        Label("Results are limited to the first \(result.entryLimit?.formatted() ?? "configured") entries.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    Text("Folder sizes are estimates based on allocated file blocks. Shared APFS clone extents may be counted more than once.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    MessageCard(
                        symbol: "folder.magnifyingglass",
                        title: "No scan results yet",
                        message: "Start a read-only scan to browse folders, find large files, and review storage categories."
                    )
                }

                if let scanError = viewModel.scanError {
                    Label(scanError, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(28)
            .frame(maxWidth: 1_100, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear {
            browserModel.install(viewModel.scanResult)
            browserModel.showsHiddenItems = settingsViewModel.settings.includeHiddenItems
        }
        .onChange(of: viewModel.lastScanDate) { _, _ in
            browserModel.install(viewModel.scanResult)
        }
        .onChange(of: settingsViewModel.settings.includeHiddenItems) { _, includeHidden in
            browserModel.showsHiddenItems = includeHidden
        }
    }

    private var pageHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Disk Analyzer")
                    .font(.largeTitle.weight(.bold))
                Text("Browse your home folder and inspect allocated file sizes.")
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                if viewModel.isScanning {
                    viewModel.cancelScan()
                } else {
                    viewModel.startScan()
                }
            } label: {
                Label(
                    viewModel.isScanning ? "Cancel Scan" : "Scan Home Folder",
                    systemImage: viewModel.isScanning ? "stop.fill" : "magnifyingglass"
                )
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

private struct DirectoryTreeTable: View {
    @ObservedObject var viewModel: DirectoryBrowserViewModel

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(viewModel.visibleRows) { visible in
                FileSystemEntryRow(
                    entry: visible.entry,
                    depth: visible.depth,
                    canExpand: visible.hasChildren,
                    isExpanded: viewModel.isExpanded(visible.entry),
                    onToggle: { viewModel.toggleExpansion(for: visible.entry) }
                )
                Divider().padding(.leading, CGFloat(visible.depth) * 20 + 48)
            }
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
    }
}

struct StorageCategoryBreakdown: View {
    let totals: [StorageCategorySize]

    private var totalBytes: UInt64 {
        totals.reduce(UInt64(0)) { current, total in
            let sum = current.addingReportingOverflow(total.allocatedBytes)
            return sum.overflow ? UInt64.max : sum.partialValue
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Home folder categories")
                .font(.title2.weight(.semibold))

            if totals.isEmpty {
                Text("No allocated storage was measured in the home folder.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .leading)], alignment: .leading, spacing: 14) {
                    ForEach(totals) { total in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(total.category.rawValue)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(formatBytes(total.allocatedBytes))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: totalBytes > 0 ? Double(total.allocatedBytes) / Double(totalBytes) : 0)
                                .tint(.accentColor)
                        }
                        .padding(12)
                        .background(.background, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
                    }
                }
            }
        }
    }
}
