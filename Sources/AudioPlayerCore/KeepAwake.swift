import Foundation

public enum KeepAwakeMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case off
    case whilePlaying
    case whileTrackLoaded

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Off"
        case .whilePlaying: return "While Playing"
        case .whileTrackLoaded: return "While a Track Is Loaded"
        }
    }
}

public enum KeepAwakeTarget: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case display
    case system
    case displayAndSystem

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .display: return "Display"
        case .system: return "System"
        case .displayAndSystem: return "Display and System"
        }
    }

    public var keepsDisplayAwake: Bool { self != .system }

    public var keepsSystemAwake: Bool { self != .display }
}

public struct KeepAwakeSettings: Codable, Equatable, Sendable {
    public static let standard = KeepAwakeSettings()
    public static let gracePresets: [Double] = [0, 15, 30, 60, 120, 300]
    public static let maximumGraceSeconds: Double = 600

    public var mode: KeepAwakeMode
    public var target: KeepAwakeTarget
    public var graceSeconds: Double
    public var podcastsOnly: Bool

    public init(
        mode: KeepAwakeMode = .off,
        target: KeepAwakeTarget = .display,
        graceSeconds: Double = 0,
        podcastsOnly: Bool = false
    ) {
        self.mode = mode
        self.target = target
        self.graceSeconds = KeepAwakeSettings.clampedGrace(graceSeconds)
        self.podcastsOnly = podcastsOnly
    }

    public var isCustomized: Bool { self != .standard }

    public var summary: String {
        guard mode != .off else { return "Off" }
        var parts = [mode.title, target.title]
        if graceSeconds > 0 { parts.append("\(KeepAwakePlanner.graceText(graceSeconds)) grace") }
        if podcastsOnly { parts.append("Podcasts only") }
        return parts.joined(separator: ", ")
    }

    public static func clampedGrace(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        return min(max(0, seconds.rounded()), maximumGraceSeconds)
    }

    private enum CodingKeys: String, CodingKey {
        case mode
        case target
        case graceSeconds
        case podcastsOnly
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawMode = ((try? container.decodeIfPresent(String.self, forKey: .mode)) ?? nil) ?? ""
        let rawTarget = ((try? container.decodeIfPresent(String.self, forKey: .target)) ?? nil) ?? ""
        self.init(
            mode: KeepAwakeMode(rawValue: rawMode) ?? .off,
            target: KeepAwakeTarget(rawValue: rawTarget) ?? .display,
            graceSeconds: ((try? container.decodeIfPresent(Double.self, forKey: .graceSeconds)) ?? nil) ?? 0,
            podcastsOnly: (try? container.decodeIfPresent(Bool.self, forKey: .podcastsOnly)) ?? false
        )
    }
}

public enum KeepAwakePlanner {
    public static func wantsAwake(
        settings: KeepAwakeSettings,
        isPlaying: Bool,
        hasLoadedTrack: Bool,
        currentKind: MediaKind?
    ) -> Bool {
        switch settings.mode {
        case .off:
            return false
        case .whilePlaying:
            guard isPlaying else { return false }
        case .whileTrackLoaded:
            guard hasLoadedTrack else { return false }
        }
        if settings.podcastsOnly, currentKind != .podcast { return false }
        return true
    }

    public static func graceText(_ seconds: Double) -> String {
        let total = Int(max(0, seconds).rounded())
        if total >= 60, total % 60 == 0 {
            let minutes = total / 60
            return minutes == 1 ? "1 min" : "\(minutes) min"
        }
        return "\(total) s"
    }

    public static func statusText(isHolding: Bool, settings: KeepAwakeSettings, graceRemaining: Double?) -> String {
        if isHolding {
            if let graceRemaining, graceRemaining > 0 {
                return "Keeping the \(settings.target.title.lowercased()) awake for \(graceText(graceRemaining.rounded(.up))) more"
            }
            return "Keeping the \(settings.target.title.lowercased()) awake"
        }
        guard settings.mode != .off else { return "The Mac can sleep normally" }
        return "Not keeping the Mac awake right now"
    }
}

public protocol KeepAwakeActivityManaging: AnyObject {
    func beginKeepingAwake(display: Bool, system: Bool, reason: String) -> Any?
    func endKeepingAwake(_ token: Any)
}

public final class SystemKeepAwakeActivityManager: KeepAwakeActivityManaging {
    public init() {}

    public func beginKeepingAwake(display: Bool, system: Bool, reason: String) -> Any? {
        var options: ProcessInfo.ActivityOptions = [.userInitiated]
        if display { options.insert(.idleDisplaySleepDisabled) }
        if system { options.insert(.idleSystemSleepDisabled) }
        guard display || system else { return nil }
        return ProcessInfo.processInfo.beginActivity(options: options, reason: reason)
    }

    public func endKeepingAwake(_ token: Any) {
        guard let activity = token as? NSObjectProtocol else { return }
        ProcessInfo.processInfo.endActivity(activity)
    }
}

public final class InMemoryKeepAwakeActivityManager: KeepAwakeActivityManaging {
    public private(set) var beginCount = 0
    public private(set) var endCount = 0
    public private(set) var lastDisplay = false
    public private(set) var lastSystem = false
    public var failsToBegin = false

    public init() {}

    public var isActive: Bool { beginCount > endCount }

    public func beginKeepingAwake(display: Bool, system: Bool, reason: String) -> Any? {
        guard !failsToBegin else { return nil }
        beginCount += 1
        lastDisplay = display
        lastSystem = system
        return NSObject()
    }

    public func endKeepingAwake(_ token: Any) {
        endCount += 1
    }
}

public struct KeepAwakeStoreLoadResult: Equatable, Sendable {
    public var settings: KeepAwakeSettings
    public var recoveryWarning: String?

    public init(settings: KeepAwakeSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol KeepAwakeStore: AnyObject {
    func loadKeepAwakeSettingsWithRecovery() -> KeepAwakeStoreLoadResult
    func saveKeepAwakeSettings(_ settings: KeepAwakeSettings)
}

public final class InMemoryKeepAwakeStore: KeepAwakeStore {
    private var settings: KeepAwakeSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: KeepAwakeSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedSettings: KeepAwakeSettings { settings }

    public func loadKeepAwakeSettingsWithRecovery() -> KeepAwakeStoreLoadResult {
        KeepAwakeStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveKeepAwakeSettings(_ settings: KeepAwakeSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FileKeepAwakeStore: KeepAwakeStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadKeepAwakeSettingsWithRecovery() -> KeepAwakeStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return KeepAwakeStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return KeepAwakeStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Keep Awake settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(KeepAwakeSettings.self, from: data) {
            return KeepAwakeStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Keep Awake settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Keep Awake settings were corrupted and reset."
        }
        return KeepAwakeStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveKeepAwakeSettings(_ settings: KeepAwakeSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
