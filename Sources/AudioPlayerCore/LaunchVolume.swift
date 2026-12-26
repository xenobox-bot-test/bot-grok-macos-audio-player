import Foundation

public enum LaunchVolumeMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case rememberLast
    case fixedLevel
    case capLast
    case startMuted

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .rememberLast: return "Keep last volume"
        case .fixedLevel: return "Always start at a fixed volume"
        case .capLast: return "Keep last volume up to a limit"
        case .startMuted: return "Start muted"
        }
    }
}

public struct LaunchVolumeSettings: Codable, Equatable, Sendable {
    public static let standard = LaunchVolumeSettings()
    public static let levelRange: ClosedRange<Float> = 0...1

    public var mode: LaunchVolumeMode
    public var fixedLevel: Float
    public var maximumLevel: Float
    public var respectsShowVolume: Bool

    public init(
        mode: LaunchVolumeMode = .rememberLast,
        fixedLevel: Float = 0.4,
        maximumLevel: Float = 0.6,
        respectsShowVolume: Bool = true
    ) {
        self.mode = mode
        self.fixedLevel = LaunchVolumeSettings.clampedLevel(fixedLevel, fallback: 0.4)
        self.maximumLevel = LaunchVolumeSettings.clampedLevel(maximumLevel, fallback: 0.6)
        self.respectsShowVolume = respectsShowVolume
    }

    public static func clampedLevel(_ value: Float, fallback: Float) -> Float {
        guard value.isFinite else { return fallback }
        return min(max(value, levelRange.lowerBound), levelRange.upperBound)
    }

    public var isCustomized: Bool {
        self != .standard
    }

    public var summary: String {
        switch mode {
        case .rememberLast:
            return mode.title
        case .fixedLevel:
            return "\(mode.title) (\(LaunchVolumePlanner.percentText(fixedLevel)))"
        case .capLast:
            return "\(mode.title) (\(LaunchVolumePlanner.percentText(maximumLevel)))"
        case .startMuted:
            return "\(mode.title) at \(LaunchVolumePlanner.percentText(fixedLevel))"
        }
    }

    private enum CodingKeys: String, CodingKey {
        case mode
        case fixedLevel
        case maximumLevel
        case respectsShowVolume
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mode = (try? container.decodeIfPresent(LaunchVolumeMode.self, forKey: .mode)) ?? .rememberLast
        let fixedLevel = (try? container.decodeIfPresent(Float.self, forKey: .fixedLevel)) ?? 0.4
        let maximumLevel = (try? container.decodeIfPresent(Float.self, forKey: .maximumLevel)) ?? 0.6
        let respectsShowVolume = (try? container.decodeIfPresent(Bool.self, forKey: .respectsShowVolume)) ?? true
        self.init(
            mode: mode,
            fixedLevel: fixedLevel,
            maximumLevel: maximumLevel,
            respectsShowVolume: respectsShowVolume
        )
    }
}

public struct LaunchVolumeOutcome: Equatable, Sendable {
    public var volume: Float
    public var isMuted: Bool
    public var didChange: Bool
    public var keptShowVolume: Bool

    public init(volume: Float, isMuted: Bool, didChange: Bool, keptShowVolume: Bool = false) {
        self.volume = PlaybackVolume.clamped(volume)
        self.isMuted = isMuted
        self.didChange = didChange
        self.keptShowVolume = keptShowVolume
    }
}

public enum LaunchVolumePlanner {
    public static func percentText(_ volume: Float) -> String {
        "\(Int((PlaybackVolume.clamped(volume) * 100).rounded()))%"
    }

    public static func outcome(
        settings: LaunchVolumeSettings,
        lastVolume: Float,
        lastMuted: Bool,
        hasRememberedShowVolume: Bool
    ) -> LaunchVolumeOutcome {
        let last = PlaybackVolume.clamped(lastVolume)
        if settings.respectsShowVolume, hasRememberedShowVolume, settings.mode != .startMuted {
            return LaunchVolumeOutcome(volume: last, isMuted: lastMuted, didChange: false, keptShowVolume: true)
        }
        switch settings.mode {
        case .rememberLast:
            return LaunchVolumeOutcome(volume: last, isMuted: lastMuted, didChange: false)
        case .fixedLevel:
            let target = settings.fixedLevel
            return LaunchVolumeOutcome(
                volume: target,
                isMuted: false,
                didChange: abs(target - last) >= 0.0001 || lastMuted
            )
        case .capLast:
            let target = min(last, settings.maximumLevel)
            return LaunchVolumeOutcome(
                volume: target,
                isMuted: lastMuted,
                didChange: abs(target - last) >= 0.0001
            )
        case .startMuted:
            let target = settings.fixedLevel
            return LaunchVolumeOutcome(
                volume: target,
                isMuted: true,
                didChange: abs(target - last) >= 0.0001 || !lastMuted
            )
        }
    }

    public static func description(for outcome: LaunchVolumeOutcome, settings: LaunchVolumeSettings) -> String {
        if outcome.keptShowVolume {
            return "Kept the remembered volume for the current show"
        }
        switch settings.mode {
        case .rememberLast:
            return "Started at the last volume \(percentText(outcome.volume))"
        case .fixedLevel:
            return "Started at the fixed volume \(percentText(outcome.volume))"
        case .capLast:
            return outcome.didChange
                ? "Lowered the starting volume to the limit \(percentText(outcome.volume))"
                : "Started at the last volume \(percentText(outcome.volume)), within the limit"
        case .startMuted:
            return "Started muted at \(percentText(outcome.volume))"
        }
    }
}

public struct LaunchVolumeStoreLoadResult: Equatable, Sendable {
    public var settings: LaunchVolumeSettings
    public var recoveryWarning: String?

    public init(settings: LaunchVolumeSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol LaunchVolumeStore: AnyObject {
    func loadLaunchVolumeSettingsWithRecovery() -> LaunchVolumeStoreLoadResult
    func saveLaunchVolumeSettings(_ settings: LaunchVolumeSettings)
}

public final class InMemoryLaunchVolumeStore: LaunchVolumeStore {
    private var settings: LaunchVolumeSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: LaunchVolumeSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadLaunchVolumeSettingsWithRecovery() -> LaunchVolumeStoreLoadResult {
        LaunchVolumeStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveLaunchVolumeSettings(_ settings: LaunchVolumeSettings) {
        self.settings = settings
        saveCount += 1
    }

    public var savedSettings: LaunchVolumeSettings { settings }
}

public final class FileLaunchVolumeStore: LaunchVolumeStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadLaunchVolumeSettingsWithRecovery() -> LaunchVolumeStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return LaunchVolumeStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return LaunchVolumeStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Launch Volume settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(LaunchVolumeSettings.self, from: data) {
            return LaunchVolumeStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Launch Volume settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Launch Volume settings were corrupted and reset."
        }
        return LaunchVolumeStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveLaunchVolumeSettings(_ settings: LaunchVolumeSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
