import Foundation

public enum FinishNotificationScope: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case podcastsOnly
    case allTracks

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .podcastsOnly: return "Podcasts only"
        case .allTracks: return "All tracks"
        }
    }

    public func includes(_ kind: MediaKind) -> Bool {
        switch self {
        case .podcastsOnly: return kind == .podcast
        case .allTracks: return true
        }
    }
}

public enum FinishNotificationAuthorization: String, Codable, Equatable, Sendable {
    case unknown
    case granted
    case denied

    public var title: String {
        switch self {
        case .unknown: return "Not requested yet"
        case .granted: return "Allowed"
        case .denied: return "Not allowed in System Settings"
        }
    }
}

public struct FinishNotificationSettings: Codable, Equatable, Sendable {
    public static let standard = FinishNotificationSettings()
    public static let historyLimit = 20

    public var isEnabled: Bool
    public var scope: FinishNotificationScope
    public var onlyWhenAppIsInBackground: Bool
    public var playsSound: Bool
    public var showsUpNext: Bool

    public init(
        isEnabled: Bool = false,
        scope: FinishNotificationScope = .podcastsOnly,
        onlyWhenAppIsInBackground: Bool = true,
        playsSound: Bool = false,
        showsUpNext: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.scope = scope
        self.onlyWhenAppIsInBackground = onlyWhenAppIsInBackground
        self.playsSound = playsSound
        self.showsUpNext = showsUpNext
    }

    public var summary: String {
        guard isEnabled else { return "Off" }
        var parts = [scope.title]
        parts.append(onlyWhenAppIsInBackground ? "Only in background" : "Always")
        if playsSound { parts.append("Sound") }
        if showsUpNext { parts.append("Shows Up Next") }
        return parts.joined(separator: ", ")
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case scope
        case onlyWhenAppIsInBackground
        case playsSound
        case showsUpNext
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let scope = (try? container.decodeIfPresent(FinishNotificationScope.self, forKey: .scope)) ?? .podcastsOnly
        let onlyWhenAppIsInBackground = (try? container.decodeIfPresent(Bool.self, forKey: .onlyWhenAppIsInBackground)) ?? true
        let playsSound = (try? container.decodeIfPresent(Bool.self, forKey: .playsSound)) ?? false
        let showsUpNext = (try? container.decodeIfPresent(Bool.self, forKey: .showsUpNext)) ?? true
        self.init(
            isEnabled: isEnabled,
            scope: scope,
            onlyWhenAppIsInBackground: onlyWhenAppIsInBackground,
            playsSound: playsSound,
            showsUpNext: showsUpNext
        )
    }
}

public struct FinishNotificationContent: Equatable, Sendable {
    public var identifier: String
    public var title: String
    public var body: String
    public var playsSound: Bool

    public init(identifier: String, title: String, body: String, playsSound: Bool) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.playsSound = playsSound
    }
}

public struct FinishNotificationRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var trackID: UUID
    public var title: String
    public var body: String
    public var deliveredAt: Date
    public var wasDelivered: Bool

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        title: String,
        body: String,
        deliveredAt: Date,
        wasDelivered: Bool
    ) {
        self.id = id
        self.trackID = trackID
        self.title = title
        self.body = body
        self.deliveredAt = deliveredAt
        self.wasDelivered = wasDelivered
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case trackID
        case title
        case body
        case deliveredAt
        case wasDelivered
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        trackID = (try? container.decodeIfPresent(UUID.self, forKey: .trackID)) ?? UUID()
        title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        body = (try? container.decodeIfPresent(String.self, forKey: .body)) ?? ""
        deliveredAt = (try? container.decodeIfPresent(Date.self, forKey: .deliveredAt)) ?? Date(timeIntervalSince1970: 0)
        wasDelivered = (try? container.decodeIfPresent(Bool.self, forKey: .wasDelivered)) ?? true
    }
}

public struct FinishNotificationState: Codable, Equatable, Sendable {
    public static let empty = FinishNotificationState()

    public var settings: FinishNotificationSettings
    public var history: [FinishNotificationRecord]

    public init(settings: FinishNotificationSettings = .standard, history: [FinishNotificationRecord] = []) {
        self.settings = settings
        self.history = FinishNotificationState.trimmed(history)
    }

    public static func trimmed(_ records: [FinishNotificationRecord]) -> [FinishNotificationRecord] {
        let sorted = records.sorted { $0.deliveredAt > $1.deliveredAt }
        return Array(sorted.prefix(FinishNotificationSettings.historyLimit))
    }

    public func adding(_ record: FinishNotificationRecord) -> FinishNotificationState {
        var copy = self
        copy.history = FinishNotificationState.trimmed([record] + history)
        return copy
    }

    private enum CodingKeys: String, CodingKey {
        case settings
        case history
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let settings = (try? container.decodeIfPresent(FinishNotificationSettings.self, forKey: .settings)) ?? .standard
        let history = (try? container.decodeIfPresent([FinishNotificationRecord].self, forKey: .history)) ?? []
        self.init(settings: settings, history: history)
    }
}

public enum FinishNotificationPlanner {
    public static func shouldNotify(
        settings: FinishNotificationSettings,
        kind: MediaKind,
        isAppActive: Bool,
        authorization: FinishNotificationAuthorization
    ) -> Bool {
        guard settings.isEnabled, authorization != .denied else { return false }
        guard settings.scope.includes(kind) else { return false }
        if settings.onlyWhenAppIsInBackground, isAppActive { return false }
        return true
    }

    public static func content(
        for track: AudioTrack,
        displayTitle: String,
        upNextTitle: String?,
        settings: FinishNotificationSettings,
        identifier: String = UUID().uuidString
    ) -> FinishNotificationContent {
        let title = track.kind == .podcast ? "Episode finished" : "Track finished"
        var parts = [displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)]
        if let show = track.album ?? track.artist {
            parts.append(show)
        }
        var body = parts.filter { !$0.isEmpty }.joined(separator: " - ")
        if body.isEmpty { body = "Playback finished" }
        if settings.showsUpNext {
            if let next = upNextTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !next.isEmpty {
                body += ". Up Next: \(next)"
            } else {
                body += ". Nothing else is queued"
            }
        }
        return FinishNotificationContent(identifier: identifier, title: title, body: body, playsSound: settings.playsSound)
    }
}

public struct FinishNotificationStoreLoadResult: Equatable, Sendable {
    public var state: FinishNotificationState
    public var recoveryWarning: String?

    public init(state: FinishNotificationState, recoveryWarning: String? = nil) {
        self.state = state
        self.recoveryWarning = recoveryWarning
    }
}

public protocol FinishNotificationStore: AnyObject {
    func loadFinishNotificationStateWithRecovery() -> FinishNotificationStoreLoadResult
    func saveFinishNotificationState(_ state: FinishNotificationState)
}

public final class InMemoryFinishNotificationStore: FinishNotificationStore {
    private var state: FinishNotificationState
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(state: FinishNotificationState = .empty, simulatedRecoveryWarning: String? = nil) {
        self.state = state
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadFinishNotificationStateWithRecovery() -> FinishNotificationStoreLoadResult {
        FinishNotificationStoreLoadResult(state: state, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveFinishNotificationState(_ state: FinishNotificationState) {
        self.state = state
        saveCount += 1
    }

    public var savedState: FinishNotificationState { state }
}

public final class FileFinishNotificationStore: FinishNotificationStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadFinishNotificationStateWithRecovery() -> FinishNotificationStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return FinishNotificationStoreLoadResult(state: .empty)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return FinishNotificationStoreLoadResult(
                state: .empty,
                recoveryWarning: "Could not read Finish Notifications settings. Using default settings."
            )
        }
        if let decoded = try? JSONDecoder().decode(FinishNotificationState.self, from: data) {
            return FinishNotificationStoreLoadResult(state: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Finish Notifications settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Finish Notifications settings were corrupted and reset."
        }
        return FinishNotificationStoreLoadResult(state: .empty, recoveryWarning: warning)
    }

    public func saveFinishNotificationState(_ state: FinishNotificationState) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(state) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
