import MacCleanerCore
import SwiftUI

struct SmartCleanupView: View {
    @ObservedObject var viewModel: CleanupViewModel
    @ObservedObject var historyViewModel: CleanupHistoryViewModel

    private var eligibleCandidates: [CleanupCandidate] {
        viewModel.candidates.filter { $0.rule.cleanupEligible }
    }

    private var categories: [CleanupCategory] {
        CleanupCategory.allCases.filter { category in
            eligibleCandidates.contains { $0.rule.category == category }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                pageHeader

                if viewModel.isScanning {
                    VStack(alignment: .leading, spacing: 7) {
                        if let progress = viewModel.progress {
                            ProgressView(value: progress)
                        } else {
                            ProgressView()
                        }
                        Text("Checking \(viewModel.progressPath ?? "known cache locations")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if eligibleCandidates.isEmpty && !viewModel.isScanning {
                    MessageCard(
                        symbol: "sparkles",
                        title: viewModel.candidates.isEmpty ? "No cleanup scan yet" : "No cleanup candidates found",
                        message: viewModel.candidates.isEmpty
                            ? "Scan known cache and log locations. MacCleaner will not select anything automatically."
                            : "The scanned rules did not find any eligible cache or log locations."
                    ) {
                        Button("Scan Cleanup Locations") { viewModel.scan() }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ForEach(categories) { category in
                        cleanupCategory(category)
                    }
                }

                if !viewModel.selectedCandidates.isEmpty {
                    selectionReview
                }

                if let message = viewModel.operationMessage {
                    Label(message, systemImage: "checkmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let scanError = viewModel.scanError {
                    Label(scanError, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if viewModel.hasScanned {
                    CleanupScanSummary(viewModel: viewModel)
                }
                ScanIssuesSummary(issues: viewModel.issues, counts: viewModel.issueCounts)

                Text("Unknown files and persistent development data are not offered for cleanup. Items are moved to Trash; MacCleaner never empties it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(maxWidth: 1_100, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .confirmationDialog(
            "Move selected items to Trash?",
            isPresented: $viewModel.isShowingConfirmation,
            titleVisibility: .visible
        ) {
            Button("Move \(viewModel.selectedCandidates.count) Items to Trash", role: .destructive) {
                Task { await viewModel.performCleanup(history: historyViewModel) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(viewModel.selectedCandidates.count) selected items · about \(formatBytes(viewModel.selectedBytes)). The items remain recoverable in Trash. Disk space is released only after you empty Trash.")
        }
        .onAppear { viewModel.scanIfNeeded() }
    }

    private var pageHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Smart Cleanup")
                    .font(.largeTitle.weight(.bold))
                Text("Review known caches and logs. Nothing is selected until you choose it.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                if viewModel.isScanning { viewModel.cancelScan() }
                else { viewModel.scan() }
            } label: {
                Label(viewModel.isScanning ? "Cancel Scan" : "Scan Cleanup Locations", systemImage: viewModel.isScanning ? "stop.fill" : "magnifyingglass")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func cleanupCategory(_ category: CleanupCategory) -> some View {
        let items = eligibleCandidates.filter { $0.rule.category == category }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(category.rawValue)
                    .font(.title2.weight(.semibold))
                Spacer()
                Toggle(
                    "Select all",
                    isOn: Binding(
                        get: { viewModel.isCategorySelected(category) },
                        set: { viewModel.selectAll(in: category, selected: $0) }
                    )
                )
                .toggleStyle(.checkbox)
                .fixedSize()
            }

            VStack(spacing: 0) {
                ForEach(items) { candidate in
                    CleanupCandidateRow(candidate: candidate, viewModel: viewModel)
                    if candidate.id != items.last?.id { Divider().padding(.leading, 38) }
                }
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
        }
    }

    private var selectionReview: some View {
        GroupBox("Review selection") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(viewModel.selectedCandidates.count) items selected")
                        .font(.headline)
                    Spacer()
                    Text("About \(formatBytes(viewModel.selectedBytes))")
                        .font(.headline.monospacedDigit())
                }

                ForEach(viewModel.selectedCandidates) { candidate in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(candidate.rule.name)
                                .font(.callout.weight(.medium))
                            Text(candidate.path)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(formatBytes(candidate.size.allocatedBytes))
                            .font(.callout.monospacedDigit())
                    }
                }

                HStack {
                    Spacer()
                    Button("Move Selected to Trash…", systemImage: "trash") {
                        viewModel.isShowingConfirmation = true
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isCleaning)
                }
            }
            .padding(.top, 6)
        }
    }
}

private struct CleanupCandidateRow: View {
    let candidate: CleanupCandidate
    @ObservedObject var viewModel: CleanupViewModel

    private var sizeLabel: String {
        guard candidate.sizeIsMeasured else { return "Not scanned" }
        return candidate.size.isPartial ? "Partial · \(formatBytes(candidate.size.allocatedBytes))" : formatBytes(candidate.size.allocatedBytes)
    }

    var body: some View {
        Toggle(
            isOn: Binding(
                get: { viewModel.selectedPaths.contains(candidate.path) },
                set: { viewModel.setSelected($0, for: candidate) }
            )
        ) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(candidate.rule.name)
                        .font(.body.weight(.medium))
                    Text(candidate.rule.risk.displayName)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(candidate.rule.risk == .low ? Color.green.opacity(0.12) : Color.orange.opacity(0.13), in: Capsule())
                    Spacer()
                    Text(sizeLabel)
                        .font(candidate.sizeIsMeasured ? .body.monospacedDigit().weight(.medium) : .caption)
                        .foregroundStyle(candidate.sizeIsMeasured ? .primary : .secondary)
                }
                Text(candidate.path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1)
                Text(candidate.rule.description)
                    .font(.callout)
                Text(candidate.rule.consequences)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if candidate.rule.requiresAppShutdown {
                    Label("Close \(candidate.rule.application) before cleanup", systemImage: "pause.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if candidate.isProtectedBySettings {
                    Label("Protected by your settings", systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if candidate.size.issueCounts.protectedContent > 0 {
                    Label("\(candidate.size.issueCounts.protectedContent.formatted()) protected contents found; this item cannot be selected", systemImage: "lock.fill")
                        .font(.caption).foregroundStyle(.secondary)
                } else if candidate.size.issueCounts.permissionRestricted > 0 {
                    Label("\(candidate.size.issueCounts.permissionRestricted.formatted()) items are permission restricted", systemImage: "lock.circle")
                        .font(.caption).foregroundStyle(.secondary)
                } else if candidate.size.issueCounts.readErrors > 0 {
                    Label("\(candidate.size.issueCounts.readErrors.formatted()) filesystem read errors; this item cannot be selected", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if candidate.size.issueCounts.unclassified > 0 {
                    Label("The full contents could not be classified; this item cannot be selected", systemImage: "questionmark.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 5)
        }
        .toggleStyle(.checkbox)
        .disabled(!candidate.canBeSelected)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
