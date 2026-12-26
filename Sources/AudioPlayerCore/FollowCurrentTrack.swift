import Foundation

public enum FollowCurrentTrackAnchor: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case top
    case center
    case bottom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .top: return "Top"
        case .center: return "Center"
        case .bottom: return "Bottom"
        }
    }
}

public struct FollowCurrentTrackSettings: Codable, Equatable, Sendable {
    public static let standard = FollowCurrentTrackSettings()

    public var isEnabled: Bool
    public var followsLibrary: Bool
    public var followsQueue: Bool
    public var onlyWhilePlaying: Bool
    public var animatesScrolling: Bool
    public var anchor: FollowCurrentTrackAnchor

    public init(
        isEnabled: Bool = false,
        followsLibrary: Bool = true,
        followsQueue: Bool = true,
        onlyWhilePlaying: Bool = false,
        animatesScrolling: Bool = true,
        anchor: FollowCurrentTrackAnchor = .center
    ) {
        self.isEnabled = isEnabled
        self.followsLibrary = followsLibrary
        self.followsQueue = followsQueue
        self.onlyWhilePlaying = onlyWhilePlaying
        self.animatesScrolling = animatesScrolling
        self.anchor = anchor
    }

    public var summary: String {
        guard isEnabled else { return "Off" }
        var parts: [String] = []
        if followsLibrary { parts.append("Library") }
        if followsQueue { parts.append("Queue") }
        if parts.isEmpty { parts.append("No lists") }
        parts.append(anchor.title)
        if onlyWhilePlaying { parts.append("Only while playing") }
        if !animatesScrolling { parts.append("No animation") }
        return parts.joined(separator: ", ")
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case followsLibrary
        case followsQueue
        case onlyWhilePlaying
        case animatesScrolling
        case anchor
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let followsLibrary = (try? container.decodeIfPresent(Bool.self, forKey: .followsLibrary)) ?? true
        let followsQueue = (try? container.decodeIfPresent(Bool.self, forKey: .followsQueue)) ?? true
        let onlyWhilePlaying = (try? container.decodeIfPresent(Bool.self, forKey: .onlyWhilePlaying)) ?? false
        let animatesScrolling = (try? container.decodeIfPresent(Bool.self, forKey: .animatesScrolling)) ?? true
        let anchor = (try? container.decodeIfPresent(FollowCurrentTrackAnchor.self, forKey: .anchor)) ?? .center
        self.init(
            isEnabled: isEnabled,
            followsLibrary: followsLibrary,
            followsQueue: followsQueue,
            onlyWhilePlaying: onlyWhilePlaying,
            animatesScrolling: animatesScrolling,
            anchor: anchor
        )
    }
}

public enum FollowCurrentTrackList: String, Sendable {
    case library
    case queue
}

public enum FollowCurrentTrackOutcome: Equatable, Sendable {
    case scroll(UUID)
    case disabled
    case listNotFollowed
    case waitingForPlayback
    case noCurrentTrack
    case hiddenByFilter
    case hiddenInCollapsedGroup
}

public enum FollowCurrentTrackPlanner {
    public static func outcome(
        settings: FollowCurrentTrackSettings,
        list: FollowCurrentTrackList,
        currentTrackID: UUID?,
        isPlaying: Bool,
        visibleTrackIDs: [UUID],
        collapsedTrackIDs: Set<UUID>,
        manual: Bool
    ) -> FollowCurrentTrackOutcome {
        if !manual {
            guard settings.isEnabled else { return .disabled }
            switch list {
            case .library:
                guard settings.followsLibrary else { return .listNotFollowed }
            case .queue:
                guard settings.followsQueue else { return .listNotFollowed }
            }
            if settings.onlyWhilePlaying, !isPlaying { return .waitingForPlayback }
        }
        guard let currentTrackID else { return .noCurrentTrack }
        if visibleTrackIDs.contains(currentTrackID) { return .scroll(currentTrackID) }
        if collapsedTrackIDs.contains(currentTrackID) { return .hiddenInCollapsedGroup }
        return .hiddenByFilter
    }

    public static func statusText(for outcome: FollowCurrentTrackOutcome, list: FollowCurrentTrackList) -> String {
        let name = list == .library ? "library" : "queue"
        switch outcome {
        case .scroll:
            return "Scrolled the \(name) to the current track"
        case .disabled:
            return "Follow Current Track is off"
        case .listNotFollowed:
            return "The \(name) does not follow the current track"
        case .waitingForPlayback:
            return "Waiting for playback to follow the current track"
        case .noCurrentTrack:
            return "No track is selected to follow"
        case .hiddenByFilter:
            return "The current track is hidden by the \(name) search or filters"
        case .hiddenInCollapsedGroup:
            return "The current track is inside a collapsed show"
        }
    }
}

public struct FollowCurrentTrackStoreLoadResult: Equatable, Sendable {
    public var settings: FollowCurrentTrackSettings
    public var recoveryWarning: String?

    public init(settings: FollowCurrentTrackSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol FollowCurrentTrackStore: AnyObject {
    func loadFollowCurrentTrackSettingsWithRecovery() -> FollowCurrentTrackStoreLoadResult
    func saveFollowCurrentTrackSettings(_ settings: FollowCurrentTrackSettings)
}

public final class InMemoryFollowCurrentTrackStore: FollowCurrentTrackStore {
    private var settings: FollowCurrentTrackSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: FollowCurrentTrackSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadFollowCurrentTrackSettingsWithRecovery() -> FollowCurrentTrackStoreLoadResult {
        FollowCurrentTrackStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveFollowCurrentTrackSettings(_ settings: FollowCurrentTrackSettings) {
        self.settings = settings
        saveCount += 1
    }

    public var savedSettings: FollowCurrentTrackSettings { settings }
}

public final class FileFollowCurrentTrackStore: FollowCurrentTrackStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadFollowCurrentTrackSettingsWithRecovery() -> FollowCurrentTrackStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return FollowCurrentTrackStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return FollowCurrentTrackStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Follow Current Track settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(FollowCurrentTrackSettings.self, from: data) {
            return FollowCurrentTrackStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Follow Current Track settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Follow Current Track settings were corrupted and reset."
        }
        return FollowCurrentTrackStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveFollowCurrentTrackSettings(_ settings: FollowCurrentTrackSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
