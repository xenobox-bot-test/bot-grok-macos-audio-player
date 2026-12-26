import Foundation

public enum LaunchPlaybackBehavior: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case doNothing
    case loadPaused
    case startPlaying

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .doNothing: return "Do Nothing"
        case .loadPaused: return "Load Paused"
        case .startPlaying: return "Start Playing"
        }
    }
}

public enum LaunchPlaybackSource: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case lastPlayed
    case lastInProgress

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lastPlayed: return "Last Played"
        case .lastInProgress: return "Last In Progress"
        }
    }
}

public enum LaunchPlaybackPosition: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case savedPosition
    case beginning

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .savedPosition: return "Saved Position"
        case .beginning: return "Beginning"
        }
    }
}

public struct LaunchPlaybackSettings: Codable, Equatable, Sendable {
    public static let standard = LaunchPlaybackSettings()

    public var behavior: LaunchPlaybackBehavior
    public var source: LaunchPlaybackSource
    public var position: LaunchPlaybackPosition
    public var podcastsOnly: Bool
    public var skipsHiddenTracks: Bool
    public var skipsPlayedTracks: Bool

    public init(
        behavior: LaunchPlaybackBehavior = .doNothing,
        source: LaunchPlaybackSource = .lastPlayed,
        position: LaunchPlaybackPosition = .savedPosition,
        podcastsOnly: Bool = false,
        skipsHiddenTracks: Bool = true,
        skipsPlayedTracks: Bool = false
    ) {
        self.behavior = behavior
        self.source = source
        self.position = position
        self.podcastsOnly = podcastsOnly
        self.skipsHiddenTracks = skipsHiddenTracks
        self.skipsPlayedTracks = skipsPlayedTracks
    }

    public var isCustomized: Bool { self != .standard }

    public var summary: String {
        guard behavior != .doNothing else { return "Off" }
        var parts = [behavior.title, source.title, position.title]
        if podcastsOnly { parts.append("Podcasts only") }
        if skipsHiddenTracks { parts.append("Skips hidden") }
        if skipsPlayedTracks { parts.append("Skips played") }
        return parts.joined(separator: ", ")
    }

    private enum CodingKeys: String, CodingKey {
        case behavior
        case source
        case position
        case podcastsOnly
        case skipsHiddenTracks
        case skipsPlayedTracks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawBehavior = ((try? container.decodeIfPresent(String.self, forKey: .behavior)) ?? nil) ?? ""
        let rawSource = ((try? container.decodeIfPresent(String.self, forKey: .source)) ?? nil) ?? ""
        let rawPosition = ((try? container.decodeIfPresent(String.self, forKey: .position)) ?? nil) ?? ""
        self.init(
            behavior: LaunchPlaybackBehavior(rawValue: rawBehavior) ?? .doNothing,
            source: LaunchPlaybackSource(rawValue: rawSource) ?? .lastPlayed,
            position: LaunchPlaybackPosition(rawValue: rawPosition) ?? .savedPosition,
            podcastsOnly: (try? container.decodeIfPresent(Bool.self, forKey: .podcastsOnly)) ?? false,
            skipsHiddenTracks: (try? container.decodeIfPresent(Bool.self, forKey: .skipsHiddenTracks)) ?? true,
            skipsPlayedTracks: (try? container.decodeIfPresent(Bool.self, forKey: .skipsPlayedTracks)) ?? false
        )
    }
}

public struct LaunchPlaybackCandidate: Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var kind: MediaKind
    public var status: ListeningStatus
    public var lastPlayedAt: Date?
    public var savedPosition: TimeInterval?

    public init(
        id: UUID,
        title: String,
        kind: MediaKind,
        status: ListeningStatus,
        lastPlayedAt: Date? = nil,
        savedPosition: TimeInterval? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.status = status
        self.lastPlayedAt = lastPlayedAt
        self.savedPosition = savedPosition
    }
}

public enum LaunchPlaybackPlan: Equatable, Sendable {
    case disabled
    case alreadyLoaded
    case noCandidate
    case restore(trackID: UUID, startsPlaying: Bool, startsAtBeginning: Bool)
}

public enum LaunchPlaybackPlanner {
    public static func isEligible(
        _ candidate: LaunchPlaybackCandidate,
        settings: LaunchPlaybackSettings,
        hiddenTrackIDs: Set<UUID>
    ) -> Bool {
        if settings.podcastsOnly, candidate.kind != .podcast { return false }
        if settings.skipsHiddenTracks, hiddenTrackIDs.contains(candidate.id) { return false }
        if settings.skipsPlayedTracks, candidate.status == .played { return false }
        switch settings.source {
        case .lastPlayed:
            return candidate.lastPlayedAt != nil
        case .lastInProgress:
            return candidate.status == .inProgress
        }
    }

    public static func orderedCandidates(
        _ candidates: [LaunchPlaybackCandidate],
        settings: LaunchPlaybackSettings,
        hiddenTrackIDs: Set<UUID>
    ) -> [LaunchPlaybackCandidate] {
        let eligible = candidates.filter { isEligible($0, settings: settings, hiddenTrackIDs: hiddenTrackIDs) }
        let indexed = Array(eligible.enumerated())
        return indexed.sorted { lhs, rhs in
            let left = lhs.element.lastPlayedAt ?? Date.distantPast
            let right = rhs.element.lastPlayedAt ?? Date.distantPast
            if left != right { return left > right }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    public static func plan(
        settings: LaunchPlaybackSettings,
        candidates: [LaunchPlaybackCandidate],
        hiddenTrackIDs: Set<UUID>,
        hasLoadedTrack: Bool
    ) -> LaunchPlaybackPlan {
        guard settings.behavior != .doNothing else { return .disabled }
        guard !hasLoadedTrack else { return .alreadyLoaded }
        guard let first = orderedCandidates(candidates, settings: settings, hiddenTrackIDs: hiddenTrackIDs).first else {
            return .noCandidate
        }
        return .restore(
            trackID: first.id,
            startsPlaying: settings.behavior == .startPlaying,
            startsAtBeginning: settings.position == .beginning
        )
    }

    public static func positionText(_ seconds: TimeInterval) -> String {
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

    public static func restoredText(
        title: String,
        startsPlaying: Bool,
        startsAtBeginning: Bool,
        position: TimeInterval
    ) -> String {
        let place = startsAtBeginning ? "from the beginning" : "at \(positionText(position))"
        return startsPlaying ? "Resumed \(title) \(place)" : "Loaded \(title) \(place), paused"
    }
}

public struct LaunchPlaybackStoreLoadResult: Equatable, Sendable {
    public var settings: LaunchPlaybackSettings
    public var recoveryWarning: String?

    public init(settings: LaunchPlaybackSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol LaunchPlaybackStore: AnyObject {
    func loadLaunchPlaybackSettingsWithRecovery() -> LaunchPlaybackStoreLoadResult
    func saveLaunchPlaybackSettings(_ settings: LaunchPlaybackSettings)
}

public final class InMemoryLaunchPlaybackStore: LaunchPlaybackStore {
    private var settings: LaunchPlaybackSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: LaunchPlaybackSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedSettings: LaunchPlaybackSettings { settings }

    public func loadLaunchPlaybackSettingsWithRecovery() -> LaunchPlaybackStoreLoadResult {
        LaunchPlaybackStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveLaunchPlaybackSettings(_ settings: LaunchPlaybackSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FileLaunchPlaybackStore: LaunchPlaybackStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadLaunchPlaybackSettingsWithRecovery() -> LaunchPlaybackStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return LaunchPlaybackStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return LaunchPlaybackStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Launch Playback settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(LaunchPlaybackSettings.self, from: data) {
            return LaunchPlaybackStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Launch Playback settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Launch Playback settings were corrupted and reset."
        }
        return LaunchPlaybackStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveLaunchPlaybackSettings(_ settings: LaunchPlaybackSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
