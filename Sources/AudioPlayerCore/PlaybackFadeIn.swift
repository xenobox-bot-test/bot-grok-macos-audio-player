import Foundation

public enum PlaybackFadeInDuration: Double, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case halfSecond = 0.5
    case oneSecond = 1
    case twoSeconds = 2
    case threeSeconds = 3
    case fiveSeconds = 5

    public var id: Double { rawValue }

    public var seconds: TimeInterval { rawValue }

    public var title: String {
        switch self {
        case .halfSecond: return "0.5 sec"
        case .oneSecond: return "1 sec"
        case .twoSeconds: return "2 sec"
        case .threeSeconds: return "3 sec"
        case .fiveSeconds: return "5 sec"
        }
    }

    public static func stored(_ raw: Double) -> PlaybackFadeInDuration {
        allCases.first { abs($0.rawValue - raw) < 0.001 } ?? .twoSeconds
    }
}

public enum PlaybackFadeInStartLevel: Int, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case silent = 0
    case tenPercent = 10
    case quarter = 25
    case half = 50

    public var id: Int { rawValue }

    public var gain: Float { Float(rawValue) / 100 }

    public var title: String {
        self == .silent ? "Silence" : "\(rawValue)%"
    }

    public static func stored(_ raw: Int) -> PlaybackFadeInStartLevel {
        PlaybackFadeInStartLevel(rawValue: raw) ?? .silent
    }
}

public enum PlaybackFadeInTrigger: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case everyPlay
    case resumeOnly
    case trackStartOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .everyPlay: return "Every time playback starts"
        case .resumeOnly: return "Only when resuming from pause"
        case .trackStartOnly: return "Only when a track starts"
        }
    }

    public func applies(isResume: Bool) -> Bool {
        switch self {
        case .everyPlay: return true
        case .resumeOnly: return isResume
        case .trackStartOnly: return !isResume
        }
    }
}

public struct PlaybackFadeInSettings: Codable, Equatable, Sendable {
    public static let standard = PlaybackFadeInSettings()

    public var isEnabled: Bool
    public var duration: PlaybackFadeInDuration
    public var startLevel: PlaybackFadeInStartLevel
    public var trigger: PlaybackFadeInTrigger

    public init(
        isEnabled: Bool = false,
        duration: PlaybackFadeInDuration = .twoSeconds,
        startLevel: PlaybackFadeInStartLevel = .silent,
        trigger: PlaybackFadeInTrigger = .everyPlay
    ) {
        self.isEnabled = isEnabled
        self.duration = duration
        self.startLevel = startLevel
        self.trigger = trigger
    }

    public var summary: String {
        guard isEnabled else { return "Off" }
        return "On, \(duration.title) from \(startLevel.title.lowercased()), \(trigger.title.lowercased())"
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case duration
        case startLevel
        case trigger
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let durationRaw = (try? container.decodeIfPresent(Double.self, forKey: .duration)) ?? PlaybackFadeInDuration.twoSeconds.rawValue
        let startRaw = (try? container.decodeIfPresent(Int.self, forKey: .startLevel)) ?? PlaybackFadeInStartLevel.silent.rawValue
        let trigger = (try? container.decodeIfPresent(PlaybackFadeInTrigger.self, forKey: .trigger)) ?? .everyPlay
        self.init(
            isEnabled: isEnabled,
            duration: PlaybackFadeInDuration.stored(durationRaw),
            startLevel: PlaybackFadeInStartLevel.stored(startRaw),
            trigger: trigger
        )
    }
}

public struct PlaybackFadeInRamp: Equatable, Sendable {
    public private(set) var settings: PlaybackFadeInSettings
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var isActive = false

    public init(settings: PlaybackFadeInSettings = .standard) {
        self.settings = settings
    }

    public var gain: Float {
        guard isActive else { return 1 }
        let duration = settings.duration.seconds
        guard duration > 0 else { return 1 }
        let progress = Float(min(max(elapsed / duration, 0), 1))
        let start = settings.startLevel.gain
        return min(max(start + (1 - start) * progress, 0), 1)
    }

    public var progress: Double {
        guard isActive else { return 1 }
        return min(max(elapsed / settings.duration.seconds, 0), 1)
    }

    public mutating func updateSettings(_ newSettings: PlaybackFadeInSettings) {
        settings = newSettings
        if !newSettings.isEnabled {
            cancel()
        }
    }

    @discardableResult
    public mutating func begin(isResume: Bool) -> Bool {
        guard settings.isEnabled, settings.trigger.applies(isResume: isResume) else {
            cancel()
            return false
        }
        elapsed = 0
        isActive = true
        return true
    }

    public mutating func advance(by seconds: TimeInterval, isPlaying: Bool) {
        guard isActive, isPlaying, seconds.isFinite, seconds > 0 else { return }
        elapsed += seconds
        if elapsed >= settings.duration.seconds {
            cancel()
        }
    }

    public mutating func cancel() {
        isActive = false
        elapsed = 0
    }
}

public struct PlaybackFadeInStoreLoadResult: Equatable, Sendable {
    public var settings: PlaybackFadeInSettings
    public var recoveryWarning: String?

    public init(settings: PlaybackFadeInSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol PlaybackFadeInStore: AnyObject {
    func loadPlaybackFadeInSettingsWithRecovery() -> PlaybackFadeInStoreLoadResult
    func savePlaybackFadeInSettings(_ settings: PlaybackFadeInSettings)
}

public final class InMemoryPlaybackFadeInStore: PlaybackFadeInStore {
    private var settings: PlaybackFadeInSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: PlaybackFadeInSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadPlaybackFadeInSettingsWithRecovery() -> PlaybackFadeInStoreLoadResult {
        PlaybackFadeInStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func savePlaybackFadeInSettings(_ settings: PlaybackFadeInSettings) {
        self.settings = settings
        saveCount += 1
    }

    public var savedSettings: PlaybackFadeInSettings { settings }
}

public final class FilePlaybackFadeInStore: PlaybackFadeInStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadPlaybackFadeInSettingsWithRecovery() -> PlaybackFadeInStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return PlaybackFadeInStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return PlaybackFadeInStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Playback Fade-In settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(PlaybackFadeInSettings.self, from: data) {
            return PlaybackFadeInStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Playback Fade-In settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Playback Fade-In settings were corrupted and reset."
        }
        return PlaybackFadeInStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func savePlaybackFadeInSettings(_ settings: PlaybackFadeInSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
