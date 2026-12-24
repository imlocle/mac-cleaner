import MacCleanerCore
import SwiftUI

struct DeveloperToolsView: View {
    @ObservedObject var viewModel: CleanupViewModel
    @ObservedObject var historyViewModel: CleanupHistoryViewModel

    private var candidates: [CleanupCandidate] {
        viewModel.candidates.filter { $0.rule.developerTool }
    }

    private var eligibleSelected: [CleanupCandidate] {
        candidates.filter { viewModel.selectedPaths.contains($0.path) && $0.canBeSelected }
    }

    private var selectedBytes: UInt64 {
        eligibleSelected.reduce(UInt64(0)) { $0 &+ $1.size.allocatedBytes }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Developer Tools").font(.largeTitle.weight(.bold))
                        Text("Review generated caches, logs, and protected development data.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        if viewModel.isScanning { viewModel.cancelScan() }
                        else { viewModel.scan() }
                    } label: {
                        Label(viewModel.isScanning ? "Cancel Scan" : "Scan Developer Data", systemImage: viewModel.isScanning ? "stop.fill" : "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                }

                if viewModel.isScanning {
                    ProgressView(value: viewModel.progress) {
                        Text("Checking \(viewModel.progressPath ?? "known developer locations")")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }

                if candidates.isEmpty && !viewModel.isScanning {
                    MessageCard(
                        symbol: "hammer",
                        title: viewModel.hasScanned ? "No known developer data found" : "Scan developer locations",
                        message: viewModel.hasScanned
                            ? "Known cache and protected data locations were checked. Unknown folders are not offered for cleanup."
                            : "MacCleaner checks specific cache locations. Generated project builds may also appear after a home-folder scan."
                    ) {
                        Button("Scan Developer Data") { viewModel.scan() }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ForEach(CleanupCategory.allCases.filter { category in candidates.contains { $0.rule.category == category } }) { category in
                        let items = candidates.filter { $0.rule.category == category }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(category.rawValue).font(.title2.weight(.semibold))
                            VStack(spacing: 0) {
                                ForEach(items) { candidate in
                                    DeveloperCandidateRow(candidate: candidate, viewModel: viewModel)
                                    if candidate.id != items.last?.id { Divider().padding(.leading, 38) }
                                }
                            }
                            .background(.background, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
                        }
                    }
                }

                if !eligibleSelected.isEmpty {
                    GroupBox("Review selected caches") {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Text("\(eligibleSelected.count) items selected")
                                Spacer()
                                Text("About \(formatBytes(selectedBytes))").font(.callout.monospacedDigit().weight(.semibold))
                            }
                            ForEach(eligibleSelected) { candidate in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(candidate.rule.name).font(.callout.weight(.medium))
                                        Text(candidate.path).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Text(formatBytes(candidate.size.allocatedBytes)).font(.caption.monospacedDigit())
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
                        .padding(.top, 5)
                    }
                }

                if let message = viewModel.operationMessage {
                    Label(message, systemImage: "checkmark.circle").font(.callout).foregroundStyle(.secondary)
                }
                if let error = viewModel.scanError {
                    Label(error, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
                }
                if viewModel.hasScanned {
                    CleanupScanSummary(viewModel: viewModel, developerOnly: true)
                }
                ScanIssuesSummary(issues: viewModel.issues, counts: viewModel.issueCounts)
                Text("Caches and logs are individually reviewed. Persistent data such as SDKs, emulators, VM disks, credentials, extensions, and toolchains remains protected.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(maxWidth: 1_100, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .confirmationDialog("Move selected developer items to Trash?", isPresented: $viewModel.isShowingConfirmation, titleVisibility: .visible) {
            Button("Move \(eligibleSelected.count) Items to Trash", role: .destructive) {
                Task { await viewModel.performCleanup(history: historyViewModel, onlyPaths: Set(eligibleSelected.map(\.path))) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("About \(formatBytes(selectedBytes)) will be moved to Trash. Disk space is released only after you empty Trash.")
        }
        .onAppear { viewModel.scanIfNeeded() }
    }
}

private struct DeveloperCandidateRow: View {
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
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(candidate.rule.name).font(.callout.weight(.medium))
                    Text(candidate.rule.risk.displayName)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(candidate.canBeSelected ? Color.green.opacity(0.12) : Color.gray.opacity(0.12), in: Capsule())
                    Spacer()
                    Text(sizeLabel)
                        .font(candidate.sizeIsMeasured ? .callout.monospacedDigit() : .caption)
                        .foregroundStyle(candidate.sizeIsMeasured ? .primary : .secondary)
                }
                Text(candidate.path).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                Text(candidate.rule.description).font(.caption)
                Text(candidate.rule.consequences).font(.caption).foregroundStyle(.secondary)
                if candidate.rule.requiresAppShutdown {
                    Label("Close \(candidate.rule.application) before cleanup", systemImage: "pause.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if candidate.rule.protected {
                    Label("Protected location; contents are not scanned or offered for cleanup", systemImage: "lock.fill")
                        .font(.caption).foregroundStyle(.secondary)
                } else if candidate.isProtectedBySettings {
                    Label("Protected by your settings", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
                } else if candidate.size.issueCounts.protectedContent > 0 {
                    Label("\(candidate.size.issueCounts.protectedContent.formatted()) protected contents found; this item cannot be selected", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
                } else if candidate.size.issueCounts.permissionRestricted > 0 {
                    Label("\(candidate.size.issueCounts.permissionRestricted.formatted()) items are permission restricted", systemImage: "lock.circle").font(.caption).foregroundStyle(.secondary)
                } else if candidate.size.issueCounts.readErrors > 0 {
                    Label("\(candidate.size.issueCounts.readErrors.formatted()) filesystem read errors; this item cannot be selected", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
                } else if candidate.size.issueCounts.unclassified > 0 {
                    Label("The full contents could not be classified; this item cannot be selected", systemImage: "questionmark.circle").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        .toggleStyle(.checkbox)
        .disabled(!candidate.canBeSelected)
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}
