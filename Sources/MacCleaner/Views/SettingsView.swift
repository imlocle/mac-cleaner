import MacCleanerCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @ObservedObject var dashboardViewModel: DashboardViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Settings")
                        .font(.largeTitle.weight(.bold))
                    Text("Preferences are stored locally on this Mac.")
                        .foregroundStyle(.secondary)
                }

                GroupBox("Appearance") {
                    Picker("Appearance", selection: $viewModel.settings.appearance) {
                        ForEach(AppearancePreference.allCases) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 6)
                }

                GroupBox("Scan preferences") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Include hidden files and folders in scans", isOn: $viewModel.settings.includeHiddenItems)
                        Stepper(
                            "Large file threshold: \(viewModel.settings.largeFileMinimumMB) MB",
                            value: $viewModel.settings.largeFileMinimumMB,
                            in: 25...10_000,
                            step: 25
                        )
                    }
                    .padding(.top, 6)
                }

                pathGroup(
                    title: "Excluded directories",
                    description: "Excluded folders and their contents are omitted from home-folder scans and cleanup discovery.",
                    paths: viewModel.settings.excludedDirectories,
                    addTitle: "Add Excluded Folder",
                    add: viewModel.addExcludedDirectory,
                    remove: viewModel.removeExcludedDirectory
                )

                pathGroup(
                    title: "Additional protected paths",
                    description: "Selected items inside these folders cannot be moved to Trash. Built-in protections also apply.",
                    paths: viewModel.settings.protectedPaths,
                    addTitle: "Add Protected Folder",
                    add: viewModel.addProtectedPath,
                    remove: viewModel.removeProtectedPath
                )

                GroupBox("Permissions") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Full Disk Access may let MacCleaner read some folders that macOS otherwise restricts. MacCleaner uses best-effort scan results; macOS does not provide a reliable way for this app to confirm the permission state.")
                            .foregroundStyle(.secondary)

                        permissionStatus

                        HStack {
                            Button("Open Privacy & Security Settings", systemImage: "arrow.up.forward.app") {
                                viewModel.openFullDiskAccessSettings()
                            }
                            .buttonStyle(.bordered)
                            Button("Rescan Home Folder", systemImage: "arrow.clockwise") {
                                dashboardViewModel.rescan()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(dashboardViewModel.isScanning)
                        }

                        Text("To grant access, open Privacy & Security → Full Disk Access and enable MacCleaner. Then quit and relaunch MacCleaner before scanning again. These permissions do not disable MacCleaner’s cleanup safety checks.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 6)
                }
            }
            .padding(28)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .alert("Couldn’t Open Settings", isPresented: Binding(
            get: { viewModel.settingsOpenError != nil },
            set: { if !$0 { viewModel.settingsOpenError = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.settingsOpenError = nil }
        } message: {
            Text(viewModel.settingsOpenError ?? "")
        }
    }

    @ViewBuilder
    private var permissionStatus: some View {
        if dashboardViewModel.isScanning {
            Label("Permission status will update when the current scan finishes.", systemImage: "hourglass")
                .foregroundStyle(.secondary)
        } else if let result = dashboardViewModel.scanResult {
            if result.issueCounts.permissionRestricted > 0 {
                Label("The last scan encountered \(result.issueCounts.permissionRestricted.formatted()) permission-restricted items. Full Disk Access may help with some locations.", systemImage: "lock.circle")
                    .foregroundStyle(.secondary)
            } else {
                Label("No permission restrictions were observed in the last scan. This does not confirm Full Disk Access is enabled.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
        } else {
            Label("Run a home-folder scan to check whether any items appear permission restricted.", systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
    }

    private func pathGroup(
        title: String,
        description: String,
        paths: [String],
        addTitle: String,
        add: @escaping () -> Void,
        remove: @escaping (String) -> Void
    ) -> some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: 10) {
                Text(description)
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if paths.isEmpty {
                    Text("None added")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(paths, id: \.self) { path in
                        HStack {
                            Text(path)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .lineLimit(1)
                            Spacer()
                            Button("Remove", systemImage: "minus.circle") { remove(path) }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.plain)
                                .help("Remove \(path)")
                        }
                    }
                }

                Button(addTitle, systemImage: "plus") { add() }
                    .buttonStyle(.bordered)
            }
            .padding(.top, 6)
        }
    }
}
