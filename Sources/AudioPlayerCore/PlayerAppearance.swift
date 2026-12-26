import Foundation

public enum PlayerAppearanceTheme: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "Match System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public enum PlayerAppearanceAccent: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case system
    case blue
    case purple
    case pink
    case red
    case orange
    case yellow
    case green
    case teal
    case graphite

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "System Accent"
        case .blue: return "Blue"
        case .purple: return "Purple"
        case .pink: return "Pink"
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .teal: return "Teal"
        case .graphite: return "Graphite"
        }
    }
}

public enum PlayerAppearanceDensity: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case compact
    case regular
    case spacious

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .compact: return "Compact"
        case .regular: return "Regular"
        case .spacious: return "Spacious"
        }
    }
}

public enum PlayerAppearanceTextSize: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case small
    case standard
    case large
    case extraLarge

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .small: return "Small"
        case .standard: return "Standard"
        case .large: return "Large"
        case .extraLarge: return "Extra Large"
        }
    }

    public var stepFromStandard: Int {
        switch self {
        case .small: return -1
        case .standard: return 0
        case .large: return 1
        case .extraLarge: return 2
        }
    }
}

public struct PlayerAppearanceSettings: Codable, Equatable, Sendable {
    public static let standard = PlayerAppearanceSettings()

    public var theme: PlayerAppearanceTheme
    public var accent: PlayerAppearanceAccent
    public var density: PlayerAppearanceDensity
    public var textSize: PlayerAppearanceTextSize
    public var usesAlternatingRowBackgrounds: Bool

    public init(
        theme: PlayerAppearanceTheme = .system,
        accent: PlayerAppearanceAccent = .system,
        density: PlayerAppearanceDensity = .regular,
        textSize: PlayerAppearanceTextSize = .standard,
        usesAlternatingRowBackgrounds: Bool = false
    ) {
        self.theme = theme
        self.accent = accent
        self.density = density
        self.textSize = textSize
        self.usesAlternatingRowBackgrounds = usesAlternatingRowBackgrounds
    }

    public var isStandard: Bool {
        self == .standard
    }

    public var summary: String {
        var parts = [theme.title, accent.title, "\(density.title) density", "\(textSize.title) text"]
        if usesAlternatingRowBackgrounds {
            parts.append("Alternating rows")
        }
        return parts.joined(separator: ", ")
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let theme = (try? container.decodeIfPresent(PlayerAppearanceTheme.self, forKey: .theme)) ?? .system
        let accent = (try? container.decodeIfPresent(PlayerAppearanceAccent.self, forKey: .accent)) ?? .system
        let density = (try? container.decodeIfPresent(PlayerAppearanceDensity.self, forKey: .density)) ?? .regular
        let textSize = (try? container.decodeIfPresent(PlayerAppearanceTextSize.self, forKey: .textSize)) ?? .standard
        let alternating = (try? container.decodeIfPresent(Bool.self, forKey: .usesAlternatingRowBackgrounds)) ?? false
        self.init(
            theme: theme,
            accent: accent,
            density: density,
            textSize: textSize,
            usesAlternatingRowBackgrounds: alternating
        )
    }
}

public struct PlayerAppearanceStoreLoadResult: Equatable, Sendable {
    public var settings: PlayerAppearanceSettings
    public var recoveryWarning: String?

    public init(settings: PlayerAppearanceSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol PlayerAppearanceStore: AnyObject {
    func loadPlayerAppearanceSettingsWithRecovery() -> PlayerAppearanceStoreLoadResult
    func savePlayerAppearanceSettings(_ settings: PlayerAppearanceSettings)
}

public final class InMemoryPlayerAppearanceStore: PlayerAppearanceStore {
    private var settings: PlayerAppearanceSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: PlayerAppearanceSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadPlayerAppearanceSettingsWithRecovery() -> PlayerAppearanceStoreLoadResult {
        PlayerAppearanceStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func savePlayerAppearanceSettings(_ settings: PlayerAppearanceSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FilePlayerAppearanceStore: PlayerAppearanceStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadPlayerAppearanceSettingsWithRecovery() -> PlayerAppearanceStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return PlayerAppearanceStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return PlayerAppearanceStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read appearance settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(PlayerAppearanceSettings.self, from: data) {
            return PlayerAppearanceStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Appearance settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Appearance settings were corrupted and reset."
        }
        return PlayerAppearanceStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func savePlayerAppearanceSettings(_ settings: PlayerAppearanceSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
