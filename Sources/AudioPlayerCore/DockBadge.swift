import Foundation

public enum DockBadgeCountMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case unplayedOnly
    case unplayedAndInProgress

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unplayedOnly: return "Unplayed only"
        case .unplayedAndInProgress: return "Unplayed and in progress"
        }
    }

    public func includes(_ status: ListeningStatus) -> Bool {
        switch status {
        case .unplayed: return true
        case .inProgress: return self == .unplayedAndInProgress
        case .played: return false
        }
    }
}

public enum DockBadgeScope: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case wholeLibrary
    case podcastsOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .wholeLibrary: return "Whole library"
        case .podcastsOnly: return "Podcasts only"
        }
    }

    public func includes(_ kind: MediaKind) -> Bool {
        switch self {
        case .wholeLibrary: return true
        case .podcastsOnly: return kind == .podcast
        }
    }
}

public struct DockBadgeSettings: Codable, Equatable, Sendable {
    public static let standard = DockBadgeSettings()
    public static let displayCap = 999

    public var isEnabled: Bool
    public var countMode: DockBadgeCountMode
    public var scope: DockBadgeScope
    public var excludesHiddenTracks: Bool

    public init(
        isEnabled: Bool = false,
        countMode: DockBadgeCountMode = .unplayedOnly,
        scope: DockBadgeScope = .wholeLibrary,
        excludesHiddenTracks: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.countMode = countMode
        self.scope = scope
        self.excludesHiddenTracks = excludesHiddenTracks
    }

    public var summary: String {
        guard isEnabled else { return "Off" }
        var parts = [countMode.title, scope.title]
        if excludesHiddenTracks { parts.append("Hidden tracks excluded") }
        return parts.joined(separator: ", ")
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case countMode
        case scope
        case excludesHiddenTracks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let countMode = (try? container.decodeIfPresent(DockBadgeCountMode.self, forKey: .countMode)) ?? .unplayedOnly
        let scope = (try? container.decodeIfPresent(DockBadgeScope.self, forKey: .scope)) ?? .wholeLibrary
        let excludesHiddenTracks = (try? container.decodeIfPresent(Bool.self, forKey: .excludesHiddenTracks)) ?? true
        self.init(
            isEnabled: isEnabled,
            countMode: countMode,
            scope: scope,
            excludesHiddenTracks: excludesHiddenTracks
        )
    }
}

public struct DockBadgeCount: Equatable, Sendable {
    public var unplayed: Int
    public var inProgress: Int

    public init(unplayed: Int = 0, inProgress: Int = 0) {
        self.unplayed = max(0, unplayed)
        self.inProgress = max(0, inProgress)
    }

    public var total: Int { unplayed + inProgress }
}

public enum DockBadgeCounter {
    public static func count(
        tracks: [AudioTrack],
        statuses: [ListeningStatusRecord],
        hiddenTrackIDs: Set<UUID>,
        settings: DockBadgeSettings
    ) -> DockBadgeCount {
        var statusByID: [UUID: ListeningStatus] = [:]
        for record in statuses {
            statusByID[record.trackID] = record.status
        }
        var result = DockBadgeCount()
        var seen: Set<UUID> = []
        for track in tracks {
            guard seen.insert(track.id).inserted else { continue }
            guard settings.scope.includes(track.kind) else { continue }
            if settings.excludesHiddenTracks, hiddenTrackIDs.contains(track.id) { continue }
            let status = statusByID[track.id] ?? .unplayed
            guard settings.countMode.includes(status) else { continue }
            switch status {
            case .unplayed: result.unplayed += 1
            case .inProgress: result.inProgress += 1
            case .played: break
            }
        }
        return result
    }

    public static func badgeLabel(for count: Int, settings: DockBadgeSettings) -> String? {
        guard settings.isEnabled, count > 0 else { return nil }
        if count > DockBadgeSettings.displayCap {
            return "\(DockBadgeSettings.displayCap)+"
        }
        return "\(count)"
    }

    public static func description(for count: DockBadgeCount, settings: DockBadgeSettings) -> String {
        guard settings.isEnabled else { return "Dock badge is off" }
        guard count.total > 0 else { return "Nothing left to listen to" }
        if settings.countMode == .unplayedAndInProgress {
            return "\(count.unplayed) unplayed, \(count.inProgress) in progress"
        }
        return count.unplayed == 1 ? "1 unplayed track" : "\(count.unplayed) unplayed tracks"
    }
}

public struct DockBadgeStoreLoadResult: Equatable, Sendable {
    public var settings: DockBadgeSettings
    public var recoveryWarning: String?

    public init(settings: DockBadgeSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol DockBadgeStore: AnyObject {
    func loadDockBadgeSettingsWithRecovery() -> DockBadgeStoreLoadResult
    func saveDockBadgeSettings(_ settings: DockBadgeSettings)
}

public final class InMemoryDockBadgeStore: DockBadgeStore {
    private var settings: DockBadgeSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: DockBadgeSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadDockBadgeSettingsWithRecovery() -> DockBadgeStoreLoadResult {
        DockBadgeStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveDockBadgeSettings(_ settings: DockBadgeSettings) {
        self.settings = settings
        saveCount += 1
    }

    public var savedSettings: DockBadgeSettings { settings }
}

public final class FileDockBadgeStore: DockBadgeStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadDockBadgeSettingsWithRecovery() -> DockBadgeStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return DockBadgeStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return DockBadgeStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read Dock Badge settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(DockBadgeSettings.self, from: data) {
            return DockBadgeStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Dock Badge settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Dock Badge settings were corrupted and reset."
        }
        return DockBadgeStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveDockBadgeSettings(_ settings: DockBadgeSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
