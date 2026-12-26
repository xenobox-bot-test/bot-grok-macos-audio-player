import Foundation

public struct PlayedThresholdShowOverride: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var percent: Int
    public var isEnabled: Bool

    public var id: String { showKey }

    public init(showKey: String, showName: String, percent: Int, isEnabled: Bool = true) {
        self.showKey = showKey
        self.showName = showName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? showKey : showName
        self.percent = PlayedThresholdSettings.clampedPercent(percent)
        self.isEnabled = isEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case percent
        case isEnabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let key = try container.decode(String.self, forKey: .showKey)
        let name = (try? container.decodeIfPresent(String.self, forKey: .showName)) ?? key
        let percent = (try? container.decodeIfPresent(Int.self, forKey: .percent)) ?? PlayedThresholdSettings.defaultPercent
        let enabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? true
        self.init(showKey: key, showName: name, percent: percent, isEnabled: enabled)
    }
}

public struct PlayedThresholdMark: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var trackID: UUID
    public var trackTitle: String
    public var showName: String?
    public var previousStatus: ListeningStatus
    public var markedAt: Date
    public var positionSeconds: TimeInterval
    public var durationSeconds: TimeInterval
    public var thresholdPercent: Int
    public var wasUndone: Bool

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        trackTitle: String,
        showName: String? = nil,
        previousStatus: ListeningStatus,
        markedAt: Date = Date(),
        positionSeconds: TimeInterval,
        durationSeconds: TimeInterval,
        thresholdPercent: Int,
        wasUndone: Bool = false
    ) {
        self.id = id
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.showName = showName
        self.previousStatus = previousStatus
        self.markedAt = markedAt
        self.positionSeconds = positionSeconds.isFinite ? max(0, positionSeconds) : 0
        self.durationSeconds = durationSeconds.isFinite ? max(0, durationSeconds) : 0
        self.thresholdPercent = PlayedThresholdSettings.clampedPercent(thresholdPercent)
        self.wasUndone = wasUndone
    }

    public var progressPercent: Int {
        guard durationSeconds > 0 else { return 0 }
        return Int(min(100, max(0, positionSeconds / durationSeconds * 100)).rounded(.down))
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case trackID
        case trackTitle
        case showName
        case previousStatus
        case markedAt
        case positionSeconds
        case durationSeconds
        case thresholdPercent
        case wasUndone
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        let trackID = try container.decode(UUID.self, forKey: .trackID)
        let title = (try? container.decodeIfPresent(String.self, forKey: .trackTitle)) ?? "Untitled"
        let showName = try? container.decodeIfPresent(String.self, forKey: .showName)
        let previous = (try? container.decodeIfPresent(ListeningStatus.self, forKey: .previousStatus)) ?? .inProgress
        let markedAt = (try? container.decodeIfPresent(Date.self, forKey: .markedAt)) ?? Date(timeIntervalSince1970: 0)
        let position = (try? container.decodeIfPresent(TimeInterval.self, forKey: .positionSeconds)) ?? 0
        let duration = (try? container.decodeIfPresent(TimeInterval.self, forKey: .durationSeconds)) ?? 0
        let threshold = (try? container.decodeIfPresent(Int.self, forKey: .thresholdPercent)) ?? PlayedThresholdSettings.defaultPercent
        let undone = (try? container.decodeIfPresent(Bool.self, forKey: .wasUndone)) ?? false
        self.init(
            id: id,
            trackID: trackID,
            trackTitle: title,
            showName: showName,
            previousStatus: previous,
            markedAt: markedAt,
            positionSeconds: position,
            durationSeconds: duration,
            thresholdPercent: threshold,
            wasUndone: undone
        )
    }
}

public struct PlayedThresholdSettings: Codable, Equatable, Sendable {
    public static let standard = PlayedThresholdSettings()
    public static let minimumPercent = 50
    public static let maximumPercent = 99
    public static let defaultPercent = 90
    public static let maximumHistory = 50
    public static let percentChoices = [50, 60, 70, 75, 80, 85, 90, 95, 99]

    public var isEnabled: Bool
    public var defaultPercent: Int
    public var appliesToMusic: Bool
    public var showOverrides: [PlayedThresholdShowOverride]
    public var history: [PlayedThresholdMark]

    public init(
        isEnabled: Bool = false,
        defaultPercent: Int = PlayedThresholdSettings.defaultPercent,
        appliesToMusic: Bool = false,
        showOverrides: [PlayedThresholdShowOverride] = [],
        history: [PlayedThresholdMark] = []
    ) {
        self.isEnabled = isEnabled
        self.defaultPercent = Self.clampedPercent(defaultPercent)
        self.appliesToMusic = appliesToMusic
        var seen: Set<String> = []
        var overrides: [PlayedThresholdShowOverride] = []
        for override in showOverrides where !override.showKey.isEmpty && !seen.contains(override.showKey) {
            seen.insert(override.showKey)
            overrides.append(override)
        }
        self.showOverrides = overrides
        self.history = Array(history.suffix(Self.maximumHistory))
    }

    public static func clampedPercent(_ percent: Int) -> Int {
        min(max(percent, minimumPercent), maximumPercent)
    }

    public static func isValidPercent(_ percent: Int) -> Bool {
        percent >= minimumPercent && percent <= maximumPercent
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case defaultPercent
        case appliesToMusic
        case showOverrides
        case history
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let enabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let percent = (try? container.decodeIfPresent(Int.self, forKey: .defaultPercent)) ?? Self.defaultPercent
        let music = (try? container.decodeIfPresent(Bool.self, forKey: .appliesToMusic)) ?? false
        let overrides = (try? container.decodeIfPresent([PlayedThresholdShowOverride].self, forKey: .showOverrides)) ?? []
        let history = (try? container.decodeIfPresent([PlayedThresholdMark].self, forKey: .history)) ?? []
        self.init(
            isEnabled: enabled,
            defaultPercent: percent,
            appliesToMusic: music,
            showOverrides: overrides,
            history: history
        )
    }
}

public enum PlayedThresholdValidationError: Error, Equatable, Sendable {
    case percentOutOfRange
    case emptyShow
    case unknownMark
    case alreadyUndone
    case trackMissing
    case nothingToUndo

    public var message: String {
        switch self {
        case .percentOutOfRange:
            return "Played threshold must be between 50% and 99%"
        case .emptyShow:
            return "Choose a show for the override"
        case .unknownMark:
            return "That auto-mark entry is no longer in the history"
        case .alreadyUndone:
            return "That auto-mark was already undone"
        case .trackMissing:
            return "That episode is no longer in the library"
        case .nothingToUndo:
            return "There is no auto-mark to undo"
        }
    }
}

public struct PlayedThresholdDecision: Equatable, Sendable {
    public var shouldMark: Bool
    public var thresholdPercent: Int?
    public var progressPercent: Double

    public init(shouldMark: Bool, thresholdPercent: Int?, progressPercent: Double) {
        self.shouldMark = shouldMark
        self.thresholdPercent = thresholdPercent
        self.progressPercent = progressPercent
    }
}

public enum PlayedThresholdEngine {
    public static func effectiveThreshold(for track: AudioTrack, settings: PlayedThresholdSettings) -> Int? {
        guard settings.isEnabled else { return nil }
        if let key = ShowIdentity.key(for: track),
           let override = settings.showOverrides.first(where: { $0.showKey == key }) {
            return override.isEnabled ? override.percent : nil
        }
        if track.kind == .music, !settings.appliesToMusic {
            return nil
        }
        return settings.defaultPercent
    }

    public static func progressPercent(position: TimeInterval, duration: TimeInterval) -> Double {
        guard position.isFinite, duration.isFinite, duration > 0 else { return 0 }
        return min(100, max(0, position / duration * 100))
    }

    public static func decision(
        for track: AudioTrack,
        position: TimeInterval,
        duration: TimeInterval,
        currentStatus: ListeningStatus,
        settings: PlayedThresholdSettings
    ) -> PlayedThresholdDecision {
        let progress = progressPercent(position: position, duration: duration)
        guard let threshold = effectiveThreshold(for: track, settings: settings) else {
            return PlayedThresholdDecision(shouldMark: false, thresholdPercent: nil, progressPercent: progress)
        }
        let reached = duration.isFinite && duration > 0 && progress + 0.0001 >= Double(threshold)
        let mark = reached && currentStatus != .played
        return PlayedThresholdDecision(shouldMark: mark, thresholdPercent: threshold, progressPercent: progress)
    }

    public static func recording(_ mark: PlayedThresholdMark, in settings: PlayedThresholdSettings) -> PlayedThresholdSettings {
        var updated = settings
        updated.history.append(mark)
        if updated.history.count > PlayedThresholdSettings.maximumHistory {
            updated.history.removeFirst(updated.history.count - PlayedThresholdSettings.maximumHistory)
        }
        return updated
    }

    public static func latestUndoableMark(in settings: PlayedThresholdSettings) -> PlayedThresholdMark? {
        settings.history.last { !$0.wasUndone }
    }

    public static func markingUndone(markID: UUID, in settings: PlayedThresholdSettings) -> PlayedThresholdSettings {
        var updated = settings
        if let index = updated.history.firstIndex(where: { $0.id == markID }) {
            updated.history[index].wasUndone = true
        }
        return updated
    }

    public static func settingOverride(
        showKey: String,
        showName: String,
        percent: Int,
        isEnabled: Bool,
        in settings: PlayedThresholdSettings
    ) -> PlayedThresholdSettings {
        var updated = settings
        let override = PlayedThresholdShowOverride(showKey: showKey, showName: showName, percent: percent, isEnabled: isEnabled)
        if let index = updated.showOverrides.firstIndex(where: { $0.showKey == showKey }) {
            updated.showOverrides[index] = override
        } else {
            updated.showOverrides.append(override)
        }
        return updated
    }

    public static func removingOverride(showKey: String, in settings: PlayedThresholdSettings) -> PlayedThresholdSettings {
        var updated = settings
        updated.showOverrides.removeAll { $0.showKey == showKey }
        return updated
    }

    public static func droppingHistory(forMissingTrackIDs present: Set<UUID>, in settings: PlayedThresholdSettings) -> PlayedThresholdSettings {
        var updated = settings
        updated.history.removeAll { !present.contains($0.trackID) }
        return updated
    }

    public static func formatClock(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.isFinite ? seconds.rounded() : 0))
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func summaryText(for mark: PlayedThresholdMark) -> String {
        let base = "\(mark.trackTitle) at \(formatClock(mark.positionSeconds)) (\(mark.progressPercent)%, threshold \(mark.thresholdPercent)%)"
        return mark.wasUndone ? base + ", undone" : base
    }
}

public struct PlayedThresholdStoreLoadResult: Equatable, Sendable {
    public var settings: PlayedThresholdSettings
    public var recoveryWarning: String?

    public init(settings: PlayedThresholdSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol PlayedThresholdStore: AnyObject {
    func loadPlayedThresholdSettingsWithRecovery() -> PlayedThresholdStoreLoadResult
    func savePlayedThresholdSettings(_ settings: PlayedThresholdSettings)
}

public final class InMemoryPlayedThresholdStore: PlayedThresholdStore {
    private var settings: PlayedThresholdSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: PlayedThresholdSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadPlayedThresholdSettingsWithRecovery() -> PlayedThresholdStoreLoadResult {
        PlayedThresholdStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func savePlayedThresholdSettings(_ settings: PlayedThresholdSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FilePlayedThresholdStore: PlayedThresholdStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadPlayedThresholdSettingsWithRecovery() -> PlayedThresholdStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return PlayedThresholdStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return PlayedThresholdStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read played threshold settings. Using default settings."
            )
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(PlayedThresholdSettings.self, from: data) {
            return PlayedThresholdStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Played threshold file was corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Played threshold file was corrupted and reset."
        }
        return PlayedThresholdStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func savePlayedThresholdSettings(_ settings: PlayedThresholdSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
