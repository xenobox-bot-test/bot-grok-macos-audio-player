import Foundation

public enum ContinuousPlayEndBehavior: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case stop
    case restartQueue
    case playNextUnplayed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .stop: return "Stop"
        case .restartQueue: return "Restart Queue"
        case .playNextUnplayed: return "Play Next Unplayed"
        }
    }
}

public enum ContinuousPlayScope: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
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

public struct ContinuousPlaySettings: Codable, Equatable, Sendable {
    public static let standard = ContinuousPlaySettings()

    public var isEnabled: Bool
    public var endBehavior: ContinuousPlayEndBehavior
    public var scope: ContinuousPlayScope
    public var skipsHiddenTracks: Bool
    public var skipsUnplayableTracks: Bool

    public init(
        isEnabled: Bool = false,
        endBehavior: ContinuousPlayEndBehavior = .stop,
        scope: ContinuousPlayScope = .allTracks,
        skipsHiddenTracks: Bool = true,
        skipsUnplayableTracks: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.endBehavior = endBehavior
        self.scope = scope
        self.skipsHiddenTracks = skipsHiddenTracks
        self.skipsUnplayableTracks = skipsUnplayableTracks
    }

    public var isCustomized: Bool { self != .standard }

    public var summary: String {
        guard isEnabled else { return "Off" }
        var parts = ["On", scope.title, "At end: \(endBehavior.title)"]
        if skipsHiddenTracks { parts.append("Skips hidden") }
        if skipsUnplayableTracks { parts.append("Skips unplayable") }
        return parts.joined(separator: ", ")
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case endBehavior
        case scope
        case skipsHiddenTracks
        case skipsUnplayableTracks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let rawEnd = ((try? container.decodeIfPresent(String.self, forKey: .endBehavior)) ?? nil) ?? ""
        let rawScope = ((try? container.decodeIfPresent(String.self, forKey: .scope)) ?? nil) ?? ""
        let skipsHidden = (try? container.decodeIfPresent(Bool.self, forKey: .skipsHiddenTracks)) ?? true
        let skipsUnplayable = (try? container.decodeIfPresent(Bool.self, forKey: .skipsUnplayableTracks)) ?? true
        self.init(
            isEnabled: isEnabled,
            endBehavior: ContinuousPlayEndBehavior(rawValue: rawEnd) ?? .stop,
            scope: ContinuousPlayScope(rawValue: rawScope) ?? .allTracks,
            skipsHiddenTracks: skipsHidden,
            skipsUnplayableTracks: skipsUnplayable
        )
    }
}

public struct ContinuousPlayCandidate: Equatable, Sendable {
    public var id: UUID
    public var kind: MediaKind
    public var status: ListeningStatus

    public init(id: UUID, kind: MediaKind, status: ListeningStatus = .unplayed) {
        self.id = id
        self.kind = kind
        self.status = status
    }
}

public enum ContinuousPlayDecision: Equatable, Sendable {
    case disabled
    case stoppedBySleep
    case alreadyContinued
    case outOfScope
    case stopAfterCurrent(wasPlaying: Bool)
    case playQueueTrack(UUID)
    case restartQueue(UUID)
    case playLibraryTrack(UUID)
    case stopAtEnd
    case noCandidate
}

public enum ContinuousPlayPlanner {
    public static func allows(_ kind: MediaKind, scope: ContinuousPlayScope) -> Bool {
        switch scope {
        case .allTracks: return true
        case .podcastsOnly: return kind == .podcast
        }
    }

    public static func eligibleQueueTracks(
        upcoming: [ContinuousPlayCandidate],
        settings: ContinuousPlaySettings,
        hiddenTrackIDs: Set<UUID>
    ) -> [UUID] {
        upcoming.filter { candidate in
            guard allows(candidate.kind, scope: settings.scope) else { return false }
            if settings.skipsHiddenTracks, hiddenTrackIDs.contains(candidate.id) { return false }
            return true
        }.map(\.id)
    }

    public static func restartCandidates(
        queue: [ContinuousPlayCandidate],
        finishedTrackID: UUID,
        settings: ContinuousPlaySettings,
        hiddenTrackIDs: Set<UUID>
    ) -> [UUID] {
        let eligible = queue.filter { candidate in
            guard allows(candidate.kind, scope: settings.scope) else { return false }
            if settings.skipsHiddenTracks, hiddenTrackIDs.contains(candidate.id) { return false }
            return true
        }.map(\.id)
        guard let finishedIndex = eligible.firstIndex(of: finishedTrackID) else { return eligible }
        return Array(eligible[eligible.index(after: finishedIndex)...]) + Array(eligible[..<finishedIndex]) + [finishedTrackID]
    }

    public static func libraryCandidates(
        library: [ContinuousPlayCandidate],
        finishedTrackID: UUID,
        settings: ContinuousPlaySettings,
        hiddenTrackIDs: Set<UUID>
    ) -> [UUID] {
        let eligible = library.filter { candidate in
            guard candidate.id != finishedTrackID else { return false }
            guard allows(candidate.kind, scope: settings.scope) else { return false }
            if settings.skipsHiddenTracks, hiddenTrackIDs.contains(candidate.id) { return false }
            return candidate.status != .played
        }
        let inProgress = eligible.filter { $0.status == .inProgress }.map(\.id)
        let unplayed = eligible.filter { $0.status == .unplayed }.map(\.id)
        return inProgress + unplayed
    }

    public static func decision(
        settings: ContinuousPlaySettings,
        stopAfterCurrentArmed: Bool,
        finishedTrack: ContinuousPlayCandidate,
        repeatMode: RepeatMode,
        isShuffleEnabled: Bool,
        stoppedBySleep: Bool,
        isPlaying: Bool,
        currentTrackID: UUID?,
        upcoming: [ContinuousPlayCandidate],
        queue: [ContinuousPlayCandidate],
        library: [ContinuousPlayCandidate],
        hiddenTrackIDs: Set<UUID>
    ) -> ContinuousPlayDecision {
        if stoppedBySleep { return .stoppedBySleep }
        if stopAfterCurrentArmed {
            let continued = isPlaying || currentTrackID != finishedTrack.id
            return .stopAfterCurrent(wasPlaying: continued)
        }
        guard settings.isEnabled else { return .disabled }
        if isPlaying || currentTrackID != finishedTrack.id { return .alreadyContinued }
        guard repeatMode == .off, !isShuffleEnabled else { return .alreadyContinued }
        guard allows(finishedTrack.kind, scope: settings.scope) else { return .outOfScope }
        if let next = eligibleQueueTracks(upcoming: upcoming, settings: settings, hiddenTrackIDs: hiddenTrackIDs).first {
            return .playQueueTrack(next)
        }
        switch settings.endBehavior {
        case .stop:
            return .stopAtEnd
        case .restartQueue:
            let candidates = queue.filter { candidate in
                guard allows(candidate.kind, scope: settings.scope) else { return false }
                if settings.skipsHiddenTracks, hiddenTrackIDs.contains(candidate.id) { return false }
                return true
            }.map(\.id)
            guard let first = candidates.first else { return .noCandidate }
            return .restartQueue(first)
        case .playNextUnplayed:
            let candidates = libraryCandidates(library: library, finishedTrackID: finishedTrack.id, settings: settings, hiddenTrackIDs: hiddenTrackIDs)
            guard let first = candidates.first else { return .noCandidate }
            return .playLibraryTrack(first)
        }
    }
}

public struct ContinuousPlayStoreLoadResult: Equatable, Sendable {
    public var settings: ContinuousPlaySettings
    public var recoveryWarning: String?

    public init(settings: ContinuousPlaySettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol ContinuousPlayStore: AnyObject {
    func loadContinuousPlaySettingsWithRecovery() -> ContinuousPlayStoreLoadResult
    func saveContinuousPlaySettings(_ settings: ContinuousPlaySettings)
}

public final class InMemoryContinuousPlayStore: ContinuousPlayStore {
    private var settings: ContinuousPlaySettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: ContinuousPlaySettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedSettings: ContinuousPlaySettings { settings }

    public func loadContinuousPlaySettingsWithRecovery() -> ContinuousPlayStoreLoadResult {
        ContinuousPlayStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveContinuousPlaySettings(_ settings: ContinuousPlaySettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FileContinuousPlayStore: ContinuousPlayStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadContinuousPlaySettingsWithRecovery() -> ContinuousPlayStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return ContinuousPlayStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return ContinuousPlayStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Continuous Play settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(ContinuousPlaySettings.self, from: data) {
            return ContinuousPlayStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Continuous Play settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Continuous Play settings were corrupted and reset."
        }
        return ContinuousPlayStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveContinuousPlaySettings(_ settings: ContinuousPlaySettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
