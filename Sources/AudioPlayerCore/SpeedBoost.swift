import Foundation

public struct SpeedBoostPreferences: Codable, Equatable, Sendable {
    public static let options: [Float] = [1.25, 1.5, 1.75, 2.0]
    public static let defaultBoostRate: Float = 2.0

    public var boostRate: Float

    public init(boostRate: Float = SpeedBoostPreferences.defaultBoostRate) {
        self.boostRate = SpeedBoostPreferences.normalized(boostRate)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try container.decodeIfPresent(Float.self, forKey: .boostRate) ?? SpeedBoostPreferences.defaultBoostRate
        boostRate = SpeedBoostPreferences.normalized(stored)
    }

    public static func normalized(_ value: Float) -> Float {
        guard value.isFinite else { return defaultBoostRate }
        if options.contains(value) { return value }
        return options.min { abs($0 - value) < abs($1 - value) } ?? defaultBoostRate
    }
}

public protocol SpeedBoostPreferencesStore: AnyObject {
    func loadSpeedBoostPreferences() -> SpeedBoostPreferences
    func saveSpeedBoostPreferences(_ preferences: SpeedBoostPreferences)
}

public final class InMemorySpeedBoostPreferencesStore: SpeedBoostPreferencesStore {
    private var preferences: SpeedBoostPreferences
    public private(set) var saveCount = 0

    public init(preferences: SpeedBoostPreferences = SpeedBoostPreferences()) {
        self.preferences = preferences
    }

    public func loadSpeedBoostPreferences() -> SpeedBoostPreferences {
        preferences
    }

    public func saveSpeedBoostPreferences(_ preferences: SpeedBoostPreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

public final class FileSpeedBoostPreferencesStore: SpeedBoostPreferencesStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadSpeedBoostPreferences() -> SpeedBoostPreferences {
        guard let data = try? Data(contentsOf: fileURL) else { return SpeedBoostPreferences() }
        return (try? JSONDecoder().decode(SpeedBoostPreferences.self, from: data)) ?? SpeedBoostPreferences()
    }

    public func saveSpeedBoostPreferences(_ preferences: SpeedBoostPreferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

public struct SpeedBoostSession: Equatable, Sendable {
    public var restoreRate: PlaybackRate
    public var appliedBoostRate: PlaybackRate
    public var trackID: UUID?
    public var listenerChangedRate: Bool

    public init(restoreRate: PlaybackRate, appliedBoostRate: PlaybackRate, trackID: UUID?, listenerChangedRate: Bool = false) {
        self.restoreRate = restoreRate
        self.appliedBoostRate = appliedBoostRate
        self.trackID = trackID
        self.listenerChangedRate = listenerChangedRate
    }
}

public enum SpeedBoostStart: Equatable, Sendable {
    case alreadyBoosting
    case notPlaying
    case alreadyAtOrAboveBoost(PlaybackRate)
    case start(SpeedBoostSession)
}

public enum SpeedBoostRelease: Equatable, Sendable {
    case restore(PlaybackRate)
    case keepCurrentRate
    case applySpeedForCurrentTrack
}

public enum SpeedBoostPolicy {
    public static func start(
        session: SpeedBoostSession?,
        isPlaying: Bool,
        currentRate: PlaybackRate,
        boostRate: Float,
        trackID: UUID?
    ) -> SpeedBoostStart {
        if session != nil { return .alreadyBoosting }
        guard isPlaying else { return .notPlaying }
        let boost = PlaybackRate(boostRate)
        guard boost > currentRate else { return .alreadyAtOrAboveBoost(currentRate) }
        return .start(SpeedBoostSession(restoreRate: currentRate, appliedBoostRate: boost, trackID: trackID))
    }

    public static func release(
        session: SpeedBoostSession,
        currentRate: PlaybackRate,
        currentTrackID: UUID?
    ) -> SpeedBoostRelease {
        if currentTrackID != session.trackID {
            return currentRate == session.appliedBoostRate ? .applySpeedForCurrentTrack : .keepCurrentRate
        }
        if session.listenerChangedRate {
            return .keepCurrentRate
        }
        return currentRate == session.appliedBoostRate ? .restore(session.restoreRate) : .keepCurrentRate
    }

    public static func shouldEndWhileHeld(
        session: SpeedBoostSession,
        isPlaying: Bool,
        currentTrackID: UUID?
    ) -> Bool {
        !isPlaying || currentTrackID != session.trackID
    }

    public static func boostRateAfterChangingChoice(
        session: SpeedBoostSession,
        newBoostRate: Float
    ) -> PlaybackRate? {
        let boost = PlaybackRate(newBoostRate)
        return boost > session.restoreRate ? boost : nil
    }

    public static func rateLabel(_ rate: PlaybackRate) -> String {
        let value = rate.value
        if value == value.rounded() {
            return String(format: "%.1f×", value)
        }
        return String(format: "%g×", value)
    }

    public static func activeStatus(boostRate: PlaybackRate, restoreRate: PlaybackRate) -> String {
        "Speeding up to \(rateLabel(boostRate)) while held. Release to return to \(rateLabel(restoreRate))."
    }

    public static func restoredStatus(restoreRate: PlaybackRate) -> String {
        "Back to \(rateLabel(restoreRate))."
    }

    public static func notPlayingStatus() -> String {
        "Hold to Speed Up works while something is playing."
    }

    public static func alreadyFastStatus(currentRate: PlaybackRate) -> String {
        "Already playing at \(rateLabel(currentRate))."
    }
}
