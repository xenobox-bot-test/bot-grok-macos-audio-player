import Foundation

public enum TrackGapScope: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case allTracks
    case podcastsOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allTracks: return "All Tracks"
        case .podcastsOnly: return "Podcasts Only"
        }
    }
}

public struct TrackGapSettings: Codable, Equatable, Sendable {
    public static let standard = TrackGapSettings()
    public static let presets: [Double] = [1, 2, 3, 5, 10, 15, 30]
    public static let minimumSeconds: Double = 1
    public static let maximumSeconds: Double = 60

    public var isEnabled: Bool
    public var seconds: Double
    public var scope: TrackGapScope
    public var appliesToRepeatedTrack: Bool
    public var showsCountdown: Bool

    public init(
        isEnabled: Bool = false,
        seconds: Double = 3,
        scope: TrackGapScope = .allTracks,
        appliesToRepeatedTrack: Bool = false,
        showsCountdown: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.seconds = TrackGapSettings.clampedSeconds(seconds, fallback: 3)
        self.scope = scope
        self.appliesToRepeatedTrack = appliesToRepeatedTrack
        self.showsCountdown = showsCountdown
    }

    public var isCustomized: Bool { self != .standard }

    public var summary: String {
        guard isEnabled else { return "Off" }
        var parts = ["\(TrackGapPlanner.secondsText(seconds)) pause", scope.title]
        if appliesToRepeatedTrack { parts.append("Also repeated tracks") }
        if !showsCountdown { parts.append("Countdown hidden") }
        return parts.joined(separator: ", ")
    }

    public static func clampedSeconds(_ seconds: Double, fallback: Double) -> Double {
        guard seconds.isFinite else { return fallback }
        let rounded = (seconds * 2).rounded() / 2
        return min(max(rounded, minimumSeconds), maximumSeconds)
    }

    public static func parseSeconds(_ text: String) -> Double? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for suffix in ["seconds", "second", "secs", "sec", "s"] where trimmed.hasSuffix(suffix) {
            trimmed = String(trimmed.dropLast(suffix.count))
            break
        }
        trimmed = trimmed.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite else { return nil }
        guard value >= minimumSeconds, value <= maximumSeconds else { return nil }
        return (value * 2).rounded() / 2
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case seconds
        case scope
        case appliesToRepeatedTrack
        case showsCountdown
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawSeconds = ((try? container.decodeIfPresent(Double.self, forKey: .seconds)) ?? nil) ?? 3
        let rawScope = ((try? container.decodeIfPresent(String.self, forKey: .scope)) ?? nil) ?? ""
        self.init(
            isEnabled: (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false,
            seconds: rawSeconds,
            scope: TrackGapScope(rawValue: rawScope) ?? .allTracks,
            appliesToRepeatedTrack: (try? container.decodeIfPresent(Bool.self, forKey: .appliesToRepeatedTrack)) ?? false,
            showsCountdown: (try? container.decodeIfPresent(Bool.self, forKey: .showsCountdown)) ?? true
        )
    }
}

public enum TrackGapDecision: Equatable, Sendable {
    case disabled
    case stoppedBySleep
    case nothingContinued
    case repeatedTrackExcluded
    case outOfScope
    case hold(seconds: Double)
}

public enum TrackGapPlanner {
    public static func decision(
        settings: TrackGapSettings,
        finishedKind: MediaKind,
        nextKind: MediaKind?,
        stoppedBySleep: Bool,
        continuedAutomatically: Bool,
        repeatedSameTrack: Bool
    ) -> TrackGapDecision {
        guard settings.isEnabled else { return .disabled }
        if stoppedBySleep { return .stoppedBySleep }
        guard continuedAutomatically, let nextKind else { return .nothingContinued }
        if repeatedSameTrack, !settings.appliesToRepeatedTrack { return .repeatedTrackExcluded }
        if settings.scope == .podcastsOnly, finishedKind != .podcast, nextKind != .podcast { return .outOfScope }
        return .hold(seconds: settings.seconds)
    }

    public static func advanced(remaining: Double, by elapsed: TimeInterval) -> Double {
        guard elapsed.isFinite, elapsed > 0 else { return max(0, remaining) }
        return max(0, remaining - elapsed)
    }

    public static func secondsText(_ seconds: Double) -> String {
        let rounded = (seconds * 10).rounded() / 10
        if rounded == rounded.rounded() {
            return "\(Int(rounded)) s"
        }
        return String(format: "%.1f s", rounded)
    }

    public static func countdownText(remaining: Double) -> String {
        let shown = max(0, remaining)
        return "Next track in \(secondsText(shown.rounded(.up)))"
    }
}

public struct TrackGapStoreLoadResult: Equatable, Sendable {
    public var settings: TrackGapSettings
    public var recoveryWarning: String?

    public init(settings: TrackGapSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol TrackGapStore: AnyObject {
    func loadTrackGapSettingsWithRecovery() -> TrackGapStoreLoadResult
    func saveTrackGapSettings(_ settings: TrackGapSettings)
}

public final class InMemoryTrackGapStore: TrackGapStore {
    private var settings: TrackGapSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: TrackGapSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedSettings: TrackGapSettings { settings }

    public func loadTrackGapSettingsWithRecovery() -> TrackGapStoreLoadResult {
        TrackGapStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveTrackGapSettings(_ settings: TrackGapSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FileTrackGapStore: TrackGapStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadTrackGapSettingsWithRecovery() -> TrackGapStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return TrackGapStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return TrackGapStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Track Gap settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(TrackGapSettings.self, from: data) {
            return TrackGapStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Track Gap settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Track Gap settings were corrupted and reset."
        }
        return TrackGapStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveTrackGapSettings(_ settings: TrackGapSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
