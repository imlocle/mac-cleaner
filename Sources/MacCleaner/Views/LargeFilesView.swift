import Combine
import MacCleanerCore
import SwiftUI

struct LargeFilesView: View {
    @ObservedObject var viewModel: DashboardViewModel
    @ObservedObject var settingsViewModel: SettingsViewModel
    @ObservedObject var largeFilesModel: LargeFilesViewModel

    private var minimumLogicalSize: UInt64 {
        UInt64(settingsViewModel.settings.largeFileMinimumMB) * 1_024 * 1_024
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Large Files")
                        .font(.largeTitle.weight(.bold))
                    Text("Files with a logical size of at least \(settingsViewModel.settings.largeFileMinimumMB) MB, sorted by \(largeFilesModel.order.rawValue.lowercased()).")
                        .foregroundStyle(.secondary)
                }

                ScanStatusView(viewModel: viewModel)

                if viewModel.scanResult == nil {
                    MessageCard(
                        symbol: "doc.zipper",
                        title: "Find large files",
                        message: "Run a read-only home-folder scan to list large files. Sparse files may use less disk space than their logical size suggests."
                    ) {
                        Button("Scan Home Folder") { viewModel.startScan() }
                            .buttonStyle(.borderedProminent)
                    }
                } else if largeFilesModel.totalCount == 0 && !largeFilesModel.isUpdating {
                    MessageCard(
                        symbol: "checkmark.circle",
                        title: "No files over \(settingsViewModel.settings.largeFileMinimumMB) MB found",
                        message: "The completed scan did not find any regular files at or above the current threshold."
                    )
                } else {
                    if largeFilesModel.isUpdating { ProgressView("Updating large file results…") }
                    HStack {
                        Text("\(largeFilesModel.totalCount.formatted()) files found")
                            .font(.title2.weight(.semibold))
                        Spacer()
                        Picker("Sort", selection: $largeFilesModel.order) {
                            ForEach(LargeFileSortOrder.allCases) { order in
                                Text(order.rawValue).tag(order)
                            }
                        }
                        .pickerStyle(.menu)
                        Text("On disk · Logical size")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    LazyVStack(spacing: 0) {
                        ForEach(largeFilesModel.entries) { entry in
                            FileSystemEntryRow(entry: entry, showsLogicalSize: true)
                            Divider().padding(.leading, 48)
                        }
                    }
                    .background(.background, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))

                    if largeFilesModel.totalCount > 200 {
                        Text("Showing the 200 largest results.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let scanError = viewModel.scanError {
                    Label(scanError, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let result = viewModel.scanResult {
                    if result.isPartial {
                        Label("This list is based on a partial home-folder scan and may omit files.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ScanIssuesSummary(issues: result.issues, counts: result.issueCounts)
                }
            }
            .padding(28)
            .frame(maxWidth: 1_100, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear { updateResults() }
        .onChange(of: viewModel.lastScanDate) { _, _ in updateResults() }
        .onChange(of: settingsViewModel.settings.largeFileMinimumMB) { _, _ in updateResults() }
        .onChange(of: largeFilesModel.order) { _, _ in updateResults() }
    }

    private func updateResults() {
        largeFilesModel.update(
            scanResult: viewModel.scanResult,
            minimumLogicalSize: minimumLogicalSize,
            order: largeFilesModel.order
        )
    }
}
