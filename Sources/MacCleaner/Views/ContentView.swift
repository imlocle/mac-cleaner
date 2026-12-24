import Combine
import SwiftUI

private enum AppSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case diskAnalyzer = "Disk Analyzer"
    case smartCleanup = "Smart Cleanup"
    case developerTools = "Developer Tools"
    case applications = "Applications"
    case orphanedFiles = "Orphaned Files"
    case largeFiles = "Large Files"
    case history = "History"
    case settings = "Settings"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .overview: "chart.pie"
        case .diskAnalyzer: "folder.magnifyingglass"
        case .smartCleanup: "sparkles"
        case .developerTools: "hammer"
        case .applications: "square.grid.2x2"
        case .orphanedFiles: "questionmark.folder"
        case .largeFiles: "doc.zipper"
        case .history: "clock.arrow.circlepath"
        case .settings: "gearshape"
        }
    }
}

struct ContentView: View {
    @ObservedObject var viewModel: DashboardViewModel
    @ObservedObject var cleanupViewModel: CleanupViewModel
    @ObservedObject var historyViewModel: CleanupHistoryViewModel
    @ObservedObject var settingsViewModel: SettingsViewModel
    @ObservedObject var applicationsViewModel: ApplicationManagerViewModel
    @ObservedObject var orphanedDataViewModel: OrphanedDataViewModel
    @StateObject private var navigationModel = NavigationModel()
    @StateObject private var browserModel = DirectoryBrowserViewModel()
    @StateObject private var largeFilesModel = LargeFilesViewModel()

    var body: some View {
        NavigationSplitView {
            List(selection: $navigationModel.selection) {
                Section("Storage") {
                    navigationRow(.overview)
                    navigationRow(.diskAnalyzer)
                }

                Section("Management") {
                    navigationRow(.smartCleanup)
                    navigationRow(.developerTools)
                    navigationRow(.applications)
                    navigationRow(.orphanedFiles)
                    navigationRow(.largeFiles)
                }

                Section("Activity") {
                    navigationRow(.history)
                }

                Section("Preferences") {
                    navigationRow(.settings)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("MacCleaner")
            .frame(minWidth: 210)
        } detail: {
            detailView
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 980, minHeight: 660)
        .preferredColorScheme(preferredColorScheme)
        .onChange(of: cleanupViewModel.cleanupGeneration) { _, _ in
            applicationsViewModel.invalidateScan()
            orphanedDataViewModel.invalidateScan()
            if viewModel.scanResult != nil { viewModel.rescan() }
        }
        .onChange(of: settingsViewModel.scanSettingsRevision) { _, _ in
            cleanupViewModel.invalidateScan()
            orphanedDataViewModel.invalidateScan()
            if viewModel.scanResult != nil { viewModel.rescan() }
        }
        .onChange(of: settingsViewModel.protectionSettingsRevision) { _, _ in
            cleanupViewModel.invalidateScan()
        }
        .onChange(of: applicationsViewModel.removalGeneration) { _, _ in
            cleanupViewModel.invalidateScan()
            orphanedDataViewModel.invalidateScan()
            if viewModel.scanResult != nil { viewModel.rescan() }
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch navigationModel.selection ?? .overview {
        case .overview:
            DashboardView(
                viewModel: viewModel,
                cleanupViewModel: cleanupViewModel,
                onOpenCleanup: { navigationModel.selection = .smartCleanup }
            )
        case .diskAnalyzer:
            DiskAnalyzerView(viewModel: viewModel, settingsViewModel: settingsViewModel, browserModel: browserModel)
        case .smartCleanup:
            SmartCleanupView(viewModel: cleanupViewModel, historyViewModel: historyViewModel)
        case .developerTools:
            DeveloperToolsView(viewModel: cleanupViewModel, historyViewModel: historyViewModel)
        case .applications:
            ApplicationManagerView(viewModel: applicationsViewModel, historyViewModel: historyViewModel)
        case .orphanedFiles:
            OrphanedFilesView(viewModel: orphanedDataViewModel)
        case .largeFiles:
            LargeFilesView(viewModel: viewModel, settingsViewModel: settingsViewModel, largeFilesModel: largeFilesModel)
        case .history:
            CleanupHistoryView(viewModel: historyViewModel)
        case .settings:
            SettingsView(viewModel: settingsViewModel, dashboardViewModel: viewModel)
        }
    }

    private var preferredColorScheme: ColorScheme? {
        switch settingsViewModel.settings.appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private func navigationRow(_ section: AppSection) -> some View {
        Label(section.rawValue, systemImage: section.symbol)
            .tag(section)
    }
}

@MainActor
private final class NavigationModel: ObservableObject {
    @Published var selection: AppSection? = .overview
}
