import Foundation

public struct TranscriptTimingOffsetSettings: Codable, Equatable, Sendable {
    public static let standard = TranscriptTimingOffsetSettings()
    public static let stepPresets: [TimeInterval] = [0.1, 0.25, 0.5, 1, 2]
    public static let defaultStep: TimeInterval = 0.5
    public static let offsetLimit: TimeInterval = 30

    public var stepSeconds: TimeInterval
    public var showsShiftedTimestamps: Bool
    public var offsetsByTrackPath: [String: TimeInterval]

    public init(
        stepSeconds: TimeInterval = TranscriptTimingOffsetSettings.defaultStep,
        showsShiftedTimestamps: Bool = true,
        offsetsByTrackPath: [String: TimeInterval] = [:]
    ) {
        self.stepSeconds = TranscriptTimingOffsetSettings.sanitizedStep(stepSeconds)
        self.showsShiftedTimestamps = showsShiftedTimestamps
        self.offsetsByTrackPath = TranscriptTimingOffsetSettings.sanitizedOffsets(offsetsByTrackPath)
    }

    public var adjustedTrackCount: Int { offsetsByTrackPath.count }

    public var isCustomized: Bool { self != .standard }

    public static func sanitizedStep(_ step: TimeInterval) -> TimeInterval {
        guard step.isFinite else { return defaultStep }
        return stepPresets.min { abs($0 - step) < abs($1 - step) } ?? defaultStep
    }

    public static func clampedOffset(_ offset: TimeInterval) -> TimeInterval {
        guard offset.isFinite else { return 0 }
        let rounded = (offset * 100).rounded() / 100
        let clamped = min(max(rounded, -offsetLimit), offsetLimit)
        return abs(clamped) < 0.05 ? 0 : clamped
    }

    public static func sanitizedOffsets(_ offsets: [String: TimeInterval]) -> [String: TimeInterval] {
        var result: [String: TimeInterval] = [:]
        for (path, offset) in offsets {
            let key = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            let clamped = clampedOffset(offset)
            guard clamped != 0 else { continue }
            result[key] = clamped
        }
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case stepSeconds
        case showsShiftedTimestamps
        case offsetsByTrackPath
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let step = ((try? container.decodeIfPresent(TimeInterval.self, forKey: .stepSeconds)) ?? nil) ?? TranscriptTimingOffsetSettings.defaultStep
        let shifted = ((try? container.decodeIfPresent(Bool.self, forKey: .showsShiftedTimestamps)) ?? nil) ?? true
        let offsets = ((try? container.decodeIfPresent([String: TimeInterval].self, forKey: .offsetsByTrackPath)) ?? nil) ?? [:]
        self.init(stepSeconds: step, showsShiftedTimestamps: shifted, offsetsByTrackPath: offsets)
    }
}

public enum TranscriptTimingOffset {
    public static func trackKey(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    public static func offset(for url: URL, in settings: TranscriptTimingOffsetSettings) -> TimeInterval {
        settings.offsetsByTrackPath[trackKey(for: url)] ?? 0
    }

    public static func transcriptTime(playbackTime: TimeInterval, offset: TimeInterval) -> TimeInterval {
        playbackTime + offset
    }

    public static func playbackTime(forCueTime cueTime: TimeInterval, offset: TimeInterval) -> TimeInterval {
        max(0, cueTime - offset)
    }

    public static func offsetAligning(cueTime: TimeInterval, withPlaybackTime playbackTime: TimeInterval) -> TimeInterval {
        TranscriptTimingOffsetSettings.clampedOffset(cueTime - playbackTime)
    }

    public static func offsetText(_ offset: TimeInterval) -> String {
        if abs(offset) < 0.05 { return "In sync" }
        let direction = offset > 0 ? "earlier" : "later"
        let magnitude = abs(offset)
        if abs(magnitude * 10 - (magnitude * 10).rounded()) < 0.001 {
            return String(format: "%.1f s %@", magnitude, direction)
        }
        return String(format: "%.2f s %@", magnitude, direction)
    }

    public static func stepText(_ step: TimeInterval) -> String {
        let value = TranscriptTimingOffsetSettings.sanitizedStep(step)
        if abs(value - value.rounded()) < 0.001 { return "\(Int(value.rounded())) s" }
        if abs(value * 10 - (value * 10).rounded()) < 0.001 { return String(format: "%.1f s", value) }
        return String(format: "%.2f s", value)
    }

    public static func summary(settings: TranscriptTimingOffsetSettings, currentOffset: TimeInterval) -> String {
        var parts = [offsetText(currentOffset)]
        parts.append("step \(stepText(settings.stepSeconds))")
        let count = settings.adjustedTrackCount
        if count > 0 {
            parts.append(count == 1 ? "1 track adjusted" : "\(count) tracks adjusted")
        }
        return parts.joined(separator: ", ")
    }

    public static func setting(
        offset: TimeInterval,
        forPaths paths: [String],
        in settings: TranscriptTimingOffsetSettings
    ) -> TranscriptTimingOffsetSettings {
        var updated = settings
        let clamped = TranscriptTimingOffsetSettings.clampedOffset(offset)
        for path in paths {
            let key = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            if clamped == 0 {
                updated.offsetsByTrackPath[key] = nil
            } else {
                updated.offsetsByTrackPath[key] = clamped
            }
        }
        return updated
    }
}

public struct TranscriptTimingOffsetStoreLoadResult: Equatable, Sendable {
    public var settings: TranscriptTimingOffsetSettings
    public var recoveryWarning: String?

    public init(settings: TranscriptTimingOffsetSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol TranscriptTimingOffsetStore: AnyObject {
    func loadTranscriptTimingOffsetSettingsWithRecovery() -> TranscriptTimingOffsetStoreLoadResult
    func saveTranscriptTimingOffsetSettings(_ settings: TranscriptTimingOffsetSettings)
}

public final class InMemoryTranscriptTimingOffsetStore: TranscriptTimingOffsetStore {
    private var settings: TranscriptTimingOffsetSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: TranscriptTimingOffsetSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedSettings: TranscriptTimingOffsetSettings { settings }

    public func loadTranscriptTimingOffsetSettingsWithRecovery() -> TranscriptTimingOffsetStoreLoadResult {
        TranscriptTimingOffsetStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveTranscriptTimingOffsetSettings(_ settings: TranscriptTimingOffsetSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FileTranscriptTimingOffsetStore: TranscriptTimingOffsetStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadTranscriptTimingOffsetSettingsWithRecovery() -> TranscriptTimingOffsetStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return TranscriptTimingOffsetStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return TranscriptTimingOffsetStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read transcript timing settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(TranscriptTimingOffsetSettings.self, from: data) {
            return TranscriptTimingOffsetStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Transcript timing settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Transcript timing settings were corrupted and reset."
        }
        return TranscriptTimingOffsetStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveTranscriptTimingOffsetSettings(_ settings: TranscriptTimingOffsetSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
