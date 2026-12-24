import Foundation

public enum AppearancePreference: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: Self { self }
    public var title: String { rawValue.capitalized }

    public var colorScheme: ColorSchemePreference {
        switch self {
        case .system: .system
        case .light: .light
        case .dark: .dark
        }
    }
}

public enum ColorSchemePreference: Sendable {
    case system
    case light
    case dark
}

public struct LocalSettings: Codable, Equatable, Sendable {
    public var excludedDirectories: [String]
    public var protectedPaths: [String]
    public var includeHiddenItems: Bool
    public var largeFileMinimumMB: Int
    public var appearance: AppearancePreference

    public init(
        excludedDirectories: [String] = [],
        protectedPaths: [String] = [],
        includeHiddenItems: Bool = true,
        largeFileMinimumMB: Int = 100,
        appearance: AppearancePreference = .system
    ) {
        self.excludedDirectories = excludedDirectories
        self.protectedPaths = protectedPaths
        self.includeHiddenItems = includeHiddenItems
        self.largeFileMinimumMB = max(1, largeFileMinimumMB)
        self.appearance = appearance
    }
}

public enum LocalSettingsStore {
    private static let key = "MacCleaner.LocalSettings.v1"

    public static func load() -> LocalSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let settings = try? JSONDecoder().decode(LocalSettings.self, from: data) else {
            return LocalSettings()
        }
        return settings
    }

    public static func save(_ settings: LocalSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
