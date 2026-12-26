import Foundation

public enum DrivingModeSkipInterval: Int, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case fifteen = 15
    case thirty = 30
    case fortyFive = 45
    case sixty = 60

    public var id: Int { rawValue }

    public var title: String { "\(rawValue) sec" }

    public var seconds: TimeInterval { TimeInterval(rawValue) }

    public var backwardSymbolName: String { "gobackward.\(rawValue)" }

    public var forwardSymbolName: String { "goforward.\(rawValue)" }
}

public enum DrivingModeTextScale: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case regular
    case large
    case huge

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .regular: return "Regular"
        case .large: return "Large"
        case .huge: return "Huge"
        }
    }

    public var multiplier: Double {
        switch self {
        case .regular: return 1
        case .large: return 1.25
        case .huge: return 1.5
        }
    }
}

public struct DrivingModeSettings: Codable, Equatable, Sendable {
    public static let standard = DrivingModeSettings()
    public static let upcomingTrackLimitRange = 1...5

    public var isActive: Bool
    public var skipInterval: DrivingModeSkipInterval
    public var textScale: DrivingModeTextScale
    public var usesHighContrast: Bool
    public var showsUpcomingTracks: Bool
    public var upcomingTrackLimit: Int
    public var keepsScreenAwake: Bool

    public init(
        isActive: Bool = false,
        skipInterval: DrivingModeSkipInterval = .thirty,
        textScale: DrivingModeTextScale = .large,
        usesHighContrast: Bool = false,
        showsUpcomingTracks: Bool = true,
        upcomingTrackLimit: Int = 3,
        keepsScreenAwake: Bool = true
    ) {
        self.isActive = isActive
        self.skipInterval = skipInterval
        self.textScale = textScale
        self.usesHighContrast = usesHighContrast
        self.showsUpcomingTracks = showsUpcomingTracks
        self.upcomingTrackLimit = DrivingModeSettings.clampedUpcomingTrackLimit(upcomingTrackLimit)
        self.keepsScreenAwake = keepsScreenAwake
    }

    public static func clampedUpcomingTrackLimit(_ value: Int) -> Int {
        min(max(value, upcomingTrackLimitRange.lowerBound), upcomingTrackLimitRange.upperBound)
    }

    public var summary: String {
        var parts = [isActive ? "On" : "Off", "Skip \(skipInterval.rawValue) sec", "\(textScale.title) text"]
        if usesHighContrast { parts.append("High contrast") }
        if showsUpcomingTracks { parts.append("Up Next \(upcomingTrackLimit)") }
        if keepsScreenAwake { parts.append("Screen awake") }
        return parts.joined(separator: ", ")
    }

    public var preferencesOnly: DrivingModeSettings {
        var copy = self
        copy.isActive = false
        return copy
    }

    public var hasCustomPreferences: Bool {
        preferencesOnly != .standard
    }

    private enum CodingKeys: String, CodingKey {
        case isActive
        case skipInterval
        case textScale
        case usesHighContrast
        case showsUpcomingTracks
        case upcomingTrackLimit
        case keepsScreenAwake
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isActive = (try? container.decodeIfPresent(Bool.self, forKey: .isActive)) ?? false
        let skipRaw = (try? container.decodeIfPresent(Int.self, forKey: .skipInterval)) ?? DrivingModeSkipInterval.thirty.rawValue
        let skipInterval = DrivingModeSkipInterval(rawValue: skipRaw) ?? .thirty
        let textScale = (try? container.decodeIfPresent(DrivingModeTextScale.self, forKey: .textScale)) ?? .large
        let usesHighContrast = (try? container.decodeIfPresent(Bool.self, forKey: .usesHighContrast)) ?? false
        let showsUpcomingTracks = (try? container.decodeIfPresent(Bool.self, forKey: .showsUpcomingTracks)) ?? true
        let upcomingTrackLimit = (try? container.decodeIfPresent(Int.self, forKey: .upcomingTrackLimit)) ?? 3
        let keepsScreenAwake = (try? container.decodeIfPresent(Bool.self, forKey: .keepsScreenAwake)) ?? true
        self.init(
            isActive: isActive,
            skipInterval: skipInterval,
            textScale: textScale,
            usesHighContrast: usesHighContrast,
            showsUpcomingTracks: showsUpcomingTracks,
            upcomingTrackLimit: upcomingTrackLimit,
            keepsScreenAwake: keepsScreenAwake
        )
    }
}

public enum DrivingModeProgress {
    public static func fraction(currentTime: TimeInterval, duration: TimeInterval) -> Double {
        guard currentTime.isFinite, duration.isFinite, duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    public static func remaining(currentTime: TimeInterval, duration: TimeInterval) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        let elapsed = currentTime.isFinite ? max(currentTime, 0) : 0
        return max(duration - elapsed, 0)
    }

    public static func clock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let rest = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }
}

public struct DrivingModeStoreLoadResult: Equatable, Sendable {
    public var settings: DrivingModeSettings
    public var recoveryWarning: String?

    public init(settings: DrivingModeSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol DrivingModeStore: AnyObject {
    func loadDrivingModeSettingsWithRecovery() -> DrivingModeStoreLoadResult
    func saveDrivingModeSettings(_ settings: DrivingModeSettings)
}

public final class InMemoryDrivingModeStore: DrivingModeStore {
    private var settings: DrivingModeSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: DrivingModeSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadDrivingModeSettingsWithRecovery() -> DrivingModeStoreLoadResult {
        DrivingModeStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveDrivingModeSettings(_ settings: DrivingModeSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FileDrivingModeStore: DrivingModeStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadDrivingModeSettingsWithRecovery() -> DrivingModeStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return DrivingModeStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return DrivingModeStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Driving Mode settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(DrivingModeSettings.self, from: data) {
            return DrivingModeStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Driving Mode settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Driving Mode settings were corrupted and reset."
        }
        return DrivingModeStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveDrivingModeSettings(_ settings: DrivingModeSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
