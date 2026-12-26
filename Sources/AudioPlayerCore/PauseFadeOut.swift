import Foundation

public enum PauseFadeOutDuration: Double, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case halfSecond = 0.5
    case oneSecond = 1
    case twoSeconds = 2
    case threeSeconds = 3
    case fiveSeconds = 5
    case eightSeconds = 8

    public var id: Double { rawValue }

    public var seconds: TimeInterval { rawValue }

    public var title: String {
        switch self {
        case .halfSecond: return "0.5 sec"
        case .oneSecond: return "1 sec"
        case .twoSeconds: return "2 sec"
        case .threeSeconds: return "3 sec"
        case .fiveSeconds: return "5 sec"
        case .eightSeconds: return "8 sec"
        }
    }

    public static func stored(_ raw: Double) -> PauseFadeOutDuration {
        allCases.first { abs($0.rawValue - raw) < 0.001 } ?? .twoSeconds
    }
}

public enum PauseFadeOutSecondPress: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case pauseNow
    case keepPlaying

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pauseNow: return "Pause right away"
        case .keepPlaying: return "Keep playing at full volume"
        }
    }

    public static func stored(_ raw: String?) -> PauseFadeOutSecondPress {
        guard let raw, let value = PauseFadeOutSecondPress(rawValue: raw) else { return .pauseNow }
        return value
    }
}

public struct PauseFadeOutSettings: Codable, Equatable, Sendable {
    public static let standard = PauseFadeOutSettings()

    public var isEnabled: Bool
    public var duration: PauseFadeOutDuration
    public var secondPress: PauseFadeOutSecondPress

    public init(
        isEnabled: Bool = false,
        duration: PauseFadeOutDuration = .twoSeconds,
        secondPress: PauseFadeOutSecondPress = .pauseNow
    ) {
        self.isEnabled = isEnabled
        self.duration = duration
        self.secondPress = secondPress
    }

    public var summary: String {
        guard isEnabled else { return "Off" }
        return "On, fades out over \(duration.title), pressing pause again will \(secondPress.title.lowercased())"
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case duration
        case secondPress
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = ((try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? nil) ?? false
        let durationRaw = ((try? container.decodeIfPresent(Double.self, forKey: .duration)) ?? nil) ?? PauseFadeOutDuration.twoSeconds.rawValue
        let secondPressRaw = (try? container.decodeIfPresent(String.self, forKey: .secondPress)) ?? nil
        self.init(
            isEnabled: isEnabled,
            duration: PauseFadeOutDuration.stored(durationRaw),
            secondPress: PauseFadeOutSecondPress.stored(secondPressRaw)
        )
    }
}

public struct PauseFadeOutRamp: Equatable, Sendable {
    public private(set) var duration: TimeInterval = PauseFadeOutDuration.twoSeconds.seconds
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var isActive = false

    public init() {}

    public var gain: Float {
        guard isActive, duration > 0 else { return 1 }
        let remaining = max(0, duration - elapsed)
        return Float(remaining / duration)
    }

    public var remainingSeconds: TimeInterval {
        guard isActive else { return 0 }
        return max(0, duration - elapsed)
    }

    public mutating func begin(duration: TimeInterval) -> Bool {
        guard duration.isFinite, duration > 0 else { return false }
        self.duration = duration
        elapsed = 0
        isActive = true
        return true
    }

    public mutating func advance(by seconds: TimeInterval) -> Bool {
        guard isActive, seconds.isFinite, seconds > 0 else { return false }
        elapsed += seconds
        guard elapsed >= duration - 0.000_001 else { return false }
        elapsed = duration
        isActive = false
        return true
    }

    public mutating func cancel() {
        isActive = false
        elapsed = 0
    }
}

public enum PauseFadeOutFormatting {
    public static func countdownText(remaining: TimeInterval) -> String {
        let clamped = remaining.isFinite ? max(0, remaining) : 0
        return String(format: "Pausing in %.1f sec", clamped)
    }
}

public struct PauseFadeOutStoreLoadResult: Equatable, Sendable {
    public var settings: PauseFadeOutSettings
    public var recoveryWarning: String?

    public init(settings: PauseFadeOutSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol PauseFadeOutStore: AnyObject {
    func loadPauseFadeOutSettingsWithRecovery() -> PauseFadeOutStoreLoadResult
    func savePauseFadeOutSettings(_ settings: PauseFadeOutSettings)
}

public final class InMemoryPauseFadeOutStore: PauseFadeOutStore {
    private var settings: PauseFadeOutSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: PauseFadeOutSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedSettings: PauseFadeOutSettings { settings }

    public func loadPauseFadeOutSettingsWithRecovery() -> PauseFadeOutStoreLoadResult {
        PauseFadeOutStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func savePauseFadeOutSettings(_ settings: PauseFadeOutSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FilePauseFadeOutStore: PauseFadeOutStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadPauseFadeOutSettingsWithRecovery() -> PauseFadeOutStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return PauseFadeOutStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return PauseFadeOutStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Pause Fade-Out settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(PauseFadeOutSettings.self, from: data) {
            return PauseFadeOutStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Pause Fade-Out settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Pause Fade-Out settings were corrupted and reset."
        }
        return PauseFadeOutStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func savePauseFadeOutSettings(_ settings: PauseFadeOutSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
