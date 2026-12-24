import SwiftUI

@main
struct MacCleanerApp: App {
    @StateObject private var dashboardModel = DashboardViewModel()
    @StateObject private var cleanupModel = CleanupViewModel()
    @StateObject private var historyModel = CleanupHistoryViewModel()
    @StateObject private var settingsModel = SettingsViewModel()
    @StateObject private var applicationsModel = ApplicationManagerViewModel()
    @StateObject private var orphanedDataModel = OrphanedDataViewModel()

    var body: some Scene {
        WindowGroup("MacCleaner") {
            ContentView(
                viewModel: dashboardModel,
                cleanupViewModel: cleanupModel,
                historyViewModel: historyModel,
                settingsViewModel: settingsModel,
                applicationsViewModel: applicationsModel,
                orphanedDataViewModel: orphanedDataModel
            )
        }
        .defaultSize(width: 1_100, height: 760)
    }
}
