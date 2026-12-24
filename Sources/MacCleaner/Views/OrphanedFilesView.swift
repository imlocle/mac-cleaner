import SwiftUI

struct OrphanedFilesView: View {
    @ObservedObject var viewModel: OrphanedDataViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Orphaned Files").font(.largeTitle.weight(.bold))
                        Text("Possible leftover app data without a matching installed app.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Scan Again", systemImage: "arrow.clockwise") { viewModel.scan() }
                        .buttonStyle(.borderedProminent)
                        .disabled(viewModel.isScanning)
                }

                if viewModel.isScanning {
                    ProgressView("Comparing app data locations with installed applications…")
                } else if viewModel.candidates.isEmpty {
                    MessageCard(
                        symbol: "questionmark.folder",
                        title: viewModel.hasScanned ? "No likely orphans found" : "Review leftover app data",
                        message: viewModel.hasScanned
                            ? "No likely app-specific folders without a matching installed app were found in the reviewed Library locations."
                            : "This read-only scan uses bundle identifier names as a clue. It does not delete or move anything."
                    ) {
                        if !viewModel.hasScanned {
                            Button("Scan for Possible Orphans") { viewModel.scan() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    if viewModel.isPartial {
                        Label("The display reached its 1,000 candidate limit. Some possible locations were not checked.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("These are suggestions only. An app can use a different identifier, store data for another device, or be installed outside the scanned folders. Review each item in Finder before changing it.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    LazyVStack(spacing: 0) {
                        ForEach(viewModel.candidates) { candidate in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "questionmark.folder.fill")
                                    .font(.title3).foregroundStyle(.orange).frame(width: 28)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(candidate.suspectedBundleIdentifier).font(.callout.weight(.semibold))
                                        Spacer()
                                        Text(candidate.size.isPartial ? "Partial · \(formatBytes(candidate.size.allocatedBytes))" : formatBytes(candidate.size.allocatedBytes))
                                            .font(.callout.monospacedDigit().weight(.medium))
                                    }
                                    Text("Possible owner: \(candidate.suspectedBundleIdentifier) · no matching bundle ID found in /Applications or ~/Applications · \(candidate.location)")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(candidate.path)
                                        .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(1)
                                }
                                Button("Reveal", systemImage: "folder") { FinderActions.reveal(candidate.path) }
                                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Reveal in Finder")
                            }
                            .padding(14)
                            if candidate.id != viewModel.candidates.last?.id { Divider().padding(.leading, 54) }
                        }
                    }
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
                }

                if let error = viewModel.scanError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                }
                ScanIssuesSummary(issues: viewModel.issues, counts: viewModel.issueCounts)
            }
            .padding(28)
            .frame(maxWidth: 1_100, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear { viewModel.scanIfNeeded() }
    }
}
