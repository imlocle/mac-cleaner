import MacCleanerCore
import SwiftUI

struct ApplicationManagerView: View {
    @ObservedObject var viewModel: ApplicationManagerViewModel
    @ObservedObject var historyViewModel: CleanupHistoryViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if viewModel.isScanning {
                    ProgressView("Finding applications and measuring selected locations…")
                }
                if let scanError = viewModel.scanError {
                    Label(scanError, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                if viewModel.applications.isEmpty && !viewModel.isScanning {
                    MessageCard(
                        symbol: "square.grid.2x2",
                        title: viewModel.issueCounts.permissionRestricted > 0
                            ? "Some application folders are permission restricted"
                            : (viewModel.issues.isEmpty ? "No applications found" : "Application scan incomplete"),
                        message: "MacCleaner checks applications directly inside /Applications and ~/Applications. It does not scan the entire disk for app bundles."
                    ) {
                        Button("Scan Applications") { viewModel.scan(history: historyViewModel) }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    HStack(alignment: .top, spacing: 18) {
                        applicationList
                            .frame(minWidth: 270, idealWidth: 310, maxWidth: 350)
                        applicationDetails
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }

                if !viewModel.selectedRemovalItems.isEmpty {
                    selectedReview
                }
                if let message = viewModel.operationMessage {
                    Label(message, systemImage: "checkmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ScanIssuesSummary(issues: viewModel.issues, counts: viewModel.issueCounts)
                Text("App removal is optional. Protected data, permission-restricted paths, and incomplete measurements cannot be selected. All selected items go to Trash and are not permanently erased by MacCleaner.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(maxWidth: 1_200, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear { viewModel.scanIfNeeded(history: historyViewModel) }
        .confirmationDialog(
            "Move selected application items to Trash?",
            isPresented: $viewModel.isShowingConfirmation,
            titleVisibility: .visible
        ) {
            Button("Move \(viewModel.selectedRemovalItems.count) Items to Trash", role: .destructive) {
                Task { await viewModel.removeSelected() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("About \(formatBytes(viewModel.selectedBytes)) will be moved to Trash. It may be recoverable there. Disk space is released when you empty Trash.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Applications")
                    .font(.largeTitle.weight(.bold))
                Text("Review installed apps and their known associated data.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                if viewModel.isScanning { viewModel.cancelScan() }
                else { viewModel.scan(history: historyViewModel) }
            } label: {
                Label(viewModel.isScanning ? "Scanning…" : "Rescan", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isRemoving)
        }
    }

    private var applicationList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Installed Applications")
                .font(.headline)
            LazyVStack(spacing: 0) {
                ForEach(viewModel.applications) { application in
                    Button {
                        viewModel.selectedApplicationPath = application.path
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "app.fill")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(application.name)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                Text(application.bundleIdentifier ?? application.path)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 5)
                            Text(formatBytes(application.size.allocatedBytes))
                                .font(.caption.monospacedDigit())
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(viewModel.selectedApplicationPath == application.path ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
        }
    }

    @ViewBuilder
    private var applicationDetails: some View {
        if let application = viewModel.selectedApplication {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(application.name).font(.title2.weight(.semibold))
                                Text(application.path)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            Button("Reveal", systemImage: "folder") { FinderActions.reveal(application.path) }
                                .buttonStyle(.bordered)
                        }
                        HStack {
                            ApplicationSizeMetric(title: "App", value: application.size.allocatedBytes)
                            ApplicationSizeMetric(title: "Measured associated data", value: application.associatedBytes)
                            ApplicationSizeMetric(title: "Measured total", value: application.estimatedTotalBytes)
                        }
                        if viewModel.isRunning(application) {
                            Label("This app is running. Quit it before moving the app bundle to Trash.", systemImage: "pause.circle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        if application.size.isPartial {
                            Label("The app bundle measurement reached its entry limit, so the bundle is disabled for removal.", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.secondary)
                        } else if application.size.issueCounts.total > 0 {
                            Label("The full app size could not be measured, so the bundle is disabled for removal.", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Toggle(
                            "Move the application bundle to Trash",
                            isOn: removalBinding(application.path)
                        )
                        .disabled(viewModel.isRunning(application) || viewModel.isPathProtected(application.path) || application.size.issueCounts.total > 0)
                        if viewModel.isPathProtected(application.path) {
                            Label("Protected by your settings", systemImage: "lock.fill")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 4)
                }

                GroupBox("Associated data") {
                    if application.associatedData.isEmpty {
                        Text("No known associated folders or preferences were found.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(application.associatedData) { data in
                                VStack(alignment: .leading, spacing: 4) {
                                    Toggle(isOn: removalBinding(data.path)) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack {
                                                Text(data.location).font(.callout.weight(.medium))
                                                Text(data.risk.displayName).font(.caption2).foregroundStyle(.secondary)
                                                Spacer()
                                                Text(data.sizeIsMeasured ? formatBytes(data.size.allocatedBytes) : "Not scanned")
                                                    .font(data.sizeIsMeasured ? .callout.monospacedDigit() : .caption)
                                                    .foregroundStyle(data.sizeIsMeasured ? .primary : .secondary)
                                            }
                                            Text(data.path)
                                                .font(.caption.monospaced())
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                            if let reason = data.protectionReason {
                                                Text(reason).font(.caption).foregroundStyle(.secondary)
                                            }
                                            if data.isProtected {
                                                Label("Protected because this may contain persistent user data", systemImage: "lock.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            } else if data.size.isPartial {
                                                Label("The size scan reached its entry limit; this data cannot be selected.", systemImage: "questionmark.circle")
                                                    .font(.caption).foregroundStyle(.secondary)
                                            } else if data.size.issueCounts.protectedContent > 0 {
                                                Label("Protected contents were found", systemImage: "lock.fill")
                                                    .font(.caption).foregroundStyle(.secondary)
                                            } else if data.size.issueCounts.permissionRestricted > 0 {
                                                Label("Some contents are permission restricted", systemImage: "lock.circle")
                                                    .font(.caption).foregroundStyle(.secondary)
                                            } else if data.size.issueCounts.total > 0 {
                                                Label("Some contents could not be classified or measured", systemImage: "exclamationmark.triangle")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .toggleStyle(.checkbox)
                                    .disabled(!viewModel.canSelect(data) || viewModel.isPathProtected(data.path))
                                    if viewModel.isPathProtected(data.path) {
                                        Label("Protected by your settings", systemImage: "lock.fill")
                                            .font(.caption).foregroundStyle(.secondary).padding(.leading, 26)
                                    }
                                }
                                .padding(.vertical, 8)
                                if data.id != application.associatedData.last?.id { Divider() }
                            }
                        }
                        .padding(.top, 5)
                    }
                }
            }
        } else {
            MessageCard(symbol: "app", title: "Select an application", message: "Choose an application to review its bundle size and data locations.")
        }
    }

    private var selectedReview: some View {
        GroupBox("Review removal selection") {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("\(viewModel.selectedRemovalItems.count) items selected")
                    Spacer()
                    Text("About \(formatBytes(viewModel.selectedBytes))")
                        .font(.callout.monospacedDigit().weight(.semibold))
                }
                ForEach(viewModel.selectedRemovalItems) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.callout.weight(.medium))
                            Text(item.path).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(formatBytes(item.allocatedBytes)).font(.caption.monospacedDigit())
                    }
                }
                HStack {
                    Spacer()
                    Button("Move Selected to Trash…", systemImage: "trash") {
                        viewModel.isShowingConfirmation = true
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isRemoving)
                }
            }
            .padding(.top, 5)
        }
    }

    private func removalBinding(_ path: String) -> Binding<Bool> {
        Binding(
            get: { viewModel.selectedRemovalPaths.contains(path) },
            set: { viewModel.setSelected($0, path: path) }
        )
    }
}

private struct ApplicationSizeMetric: View {
    let title: String
    let value: UInt64

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(formatBytes(value)).font(.callout.monospacedDigit().weight(.medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
