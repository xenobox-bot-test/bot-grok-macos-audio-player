import Foundation

public enum PreviousTrackRestartThreshold: Int, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case off = 0
    case threeSeconds = 3
    case fiveSeconds = 5
    case tenSeconds = 10

    public var id: Int { rawValue }

    public var seconds: TimeInterval { TimeInterval(rawValue) }

    public var title: String {
        switch self {
        case .off: return "Off"
        case .threeSeconds: return "After 3 sec"
        case .fiveSeconds: return "After 5 sec"
        case .tenSeconds: return "After 10 sec"
        }
    }

    public static func stored(_ raw: Int?) -> PreviousTrackRestartThreshold {
        guard let raw, let value = PreviousTrackRestartThreshold(rawValue: raw) else { return .threeSeconds }
        return value
    }
}

public struct PreviousTrackRestartSettings: Codable, Equatable, Sendable {
    public static let standard = PreviousTrackRestartSettings()

    public var threshold: PreviousTrackRestartThreshold

    public init(threshold: PreviousTrackRestartThreshold = .threeSeconds) {
        self.threshold = threshold
    }

    public var isEnabled: Bool { threshold != .off }

    public var summary: String {
        guard isEnabled else { return "Previous always goes to the previous track" }
        return "Previous restarts the track when it is more than \(threshold.rawValue) sec in"
    }

    private enum CodingKeys: String, CodingKey {
        case threshold
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decodeIfPresent(Int.self, forKey: .threshold)) ?? nil
        self.init(threshold: PreviousTrackRestartThreshold.stored(raw))
    }
}

public enum PreviousTrackRestartDecision: Equatable, Sendable {
    case restartCurrentTrack
    case goToPreviousTrack
}

public enum PreviousTrackRestartPlanner {
    public static func decision(
        settings: PreviousTrackRestartSettings,
        hasCurrentTrack: Bool,
        isLoaded: Bool,
        currentTime: TimeInterval
    ) -> PreviousTrackRestartDecision {
        guard settings.isEnabled, hasCurrentTrack, isLoaded, currentTime.isFinite else { return .goToPreviousTrack }
        return currentTime > settings.threshold.seconds ? .restartCurrentTrack : .goToPreviousTrack
    }
}

public struct PreviousTrackRestartStoreLoadResult: Equatable, Sendable {
    public var settings: PreviousTrackRestartSettings
    public var recoveryWarning: String?

    public init(settings: PreviousTrackRestartSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol PreviousTrackRestartStore: AnyObject {
    func loadPreviousTrackRestartSettingsWithRecovery() -> PreviousTrackRestartStoreLoadResult
    func savePreviousTrackRestartSettings(_ settings: PreviousTrackRestartSettings)
}

public final class InMemoryPreviousTrackRestartStore: PreviousTrackRestartStore {
    private var settings: PreviousTrackRestartSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: PreviousTrackRestartSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedSettings: PreviousTrackRestartSettings { settings }

    public func loadPreviousTrackRestartSettingsWithRecovery() -> PreviousTrackRestartStoreLoadResult {
        PreviousTrackRestartStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func savePreviousTrackRestartSettings(_ settings: PreviousTrackRestartSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FilePreviousTrackRestartStore: PreviousTrackRestartStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadPreviousTrackRestartSettingsWithRecovery() -> PreviousTrackRestartStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return PreviousTrackRestartStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return PreviousTrackRestartStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Previous Restart settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(PreviousTrackRestartSettings.self, from: data) {
            return PreviousTrackRestartStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Previous Restart settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Previous Restart settings were corrupted and reset."
        }
        return PreviousTrackRestartStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func savePreviousTrackRestartSettings(_ settings: PreviousTrackRestartSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
