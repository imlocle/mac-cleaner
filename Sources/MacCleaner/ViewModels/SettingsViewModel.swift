import AppKit
import Combine
import Foundation
import MacCleanerCore

@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var settings: LocalSettings {
        didSet {
            LocalSettingsStore.save(settings)
            if oldValue.excludedDirectories != settings.excludedDirectories
                || oldValue.includeHiddenItems != settings.includeHiddenItems {
                scanSettingsRevision += 1
            }
            if oldValue.protectedPaths != settings.protectedPaths { protectionSettingsRevision += 1 }
        }
    }
    @Published private(set) var scanSettingsRevision = 0
    @Published private(set) var protectionSettingsRevision = 0
    @Published var settingsOpenError: String?

    init() {
        settings = LocalSettingsStore.load()
    }

    func addExcludedDirectory() {
        guard let path = chooseDirectory() else { return }
        guard !settings.excludedDirectories.contains(path) else { return }
        settings.excludedDirectories.append(path)
        settings.excludedDirectories.sort()
    }

    func removeExcludedDirectory(_ path: String) {
        settings.excludedDirectories.removeAll { $0 == path }
    }

    func addProtectedPath() {
        guard let path = chooseDirectory() else { return }
        guard !settings.protectedPaths.contains(path) else { return }
        settings.protectedPaths.append(path)
        settings.protectedPaths.sort()
    }

    func removeProtectedPath(_ path: String) {
        settings.protectedPaths.removeAll { $0 == path }
    }

    func openFullDiskAccessSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"),
              NSWorkspace.shared.open(url) else {
            settingsOpenError = "Open System Settings, then choose Privacy & Security → Full Disk Access."
            return
        }
    }

    private func chooseDirectory() -> String? {
        let panel = NSOpenPanel()
        panel.title = "Choose a directory"
        panel.message = "Choose a folder on this Mac. MacCleaner stores this path locally."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.standardizedFileURL.path
    }
}
