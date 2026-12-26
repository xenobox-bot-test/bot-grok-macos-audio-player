import Foundation

public struct QueueSnapshotEntry: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var title: String
    public var artist: String?
    public var duration: TimeInterval

    public var id: UUID { trackID }

    public init(trackID: UUID, title: String, artist: String? = nil, duration: TimeInterval = 0) {
        self.trackID = trackID
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = trimmedTitle.isEmpty ? "Untitled Track" : trimmedTitle
        let trimmedArtist = artist?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.artist = (trimmedArtist?.isEmpty == false) ? trimmedArtist : nil
        self.duration = duration.isFinite ? max(0, duration) : 0
    }

    public init(track: AudioTrack) {
        self.init(
            trackID: track.id,
            title: track.title,
            artist: track.artist,
            duration: track.duration
        )
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case title
        case artist
        case duration
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try container.decode(UUID.self, forKey: .trackID)
        let decodedTitle = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? "Untitled Track"
        let decodedArtist = try? container.decodeIfPresent(String.self, forKey: .artist)
        let decodedDuration = (try? container.decodeIfPresent(TimeInterval.self, forKey: .duration)) ?? 0
        self.init(
            trackID: decodedID,
            title: decodedTitle,
            artist: decodedArtist,
            duration: decodedDuration
        )
    }
}

public struct QueueSnapshot: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var note: String
    public var entries: [QueueSnapshotEntry]
    public var currentTrackID: UUID?
    public var currentTime: TimeInterval
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        note: String = "",
        entries: [QueueSnapshotEntry],
        currentTrackID: UUID? = nil,
        currentTime: TimeInterval = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = QueueSnapshotCatalog.cleanedName(name)
        self.note = QueueSnapshotCatalog.cleanedNote(note)
        let deduplicated = QueueSnapshotCatalog.deduplicatedEntries(entries)
        self.entries = deduplicated
        let resolvedTrackID: UUID?
        if let currentTrackID, deduplicated.contains(where: { $0.trackID == currentTrackID }) {
            resolvedTrackID = currentTrackID
        } else {
            resolvedTrackID = deduplicated.first?.trackID
        }
        self.currentTrackID = resolvedTrackID
        let activeDuration = deduplicated.first(where: { $0.trackID == resolvedTrackID })?.duration ?? 0
        if currentTime.isFinite, currentTime > 0 {
            self.currentTime = activeDuration > 0 ? min(currentTime, activeDuration) : currentTime
        } else {
            self.currentTime = 0
        }
        self.createdAt = createdAt
        self.updatedAt = max(createdAt, updatedAt)
    }

    public var totalDuration: TimeInterval {
        entries.reduce(0) { $0 + $1.duration }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case note
        case entries
        case currentTrackID
        case currentTime
        case createdAt
        case updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let name = try container.decode(String.self, forKey: .name)
        let note = (try? container.decodeIfPresent(String.self, forKey: .note)) ?? ""
        let entries = (try? container.decodeIfPresent([QueueSnapshotEntry].self, forKey: .entries)) ?? []
        let currentTrackID = try? container.decodeIfPresent(UUID.self, forKey: .currentTrackID)
        let currentTime = (try? container.decodeIfPresent(TimeInterval.self, forKey: .currentTime)) ?? 0
        let createdAt = (try? container.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        let updatedAt = (try? container.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? createdAt
        self.init(
            id: id,
            name: name,
            note: note,
            entries: entries,
            currentTrackID: currentTrackID,
            currentTime: currentTime,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

public enum QueueSnapshotRestoreMode: String, CaseIterable, Identifiable, Sendable {
    case replaceQueue
    case appendToQueue

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .replaceQueue: return "Replace Queue"
        case .appendToQueue: return "Append to Queue"
        }
    }
}

public enum QueueSnapshotError: Error, Equatable, Sendable {
    case emptyQueue
    case emptyName
    case nameTooLong
    case noteTooLong
    case duplicateName
    case snapshotMissing
    case noAvailableTracks

    public var message: String {
        switch self {
        case .emptyQueue: return "Add at least one track to the queue before saving a snapshot"
        case .emptyName: return "Enter a snapshot name"
        case .nameTooLong: return "Snapshot names can be up to \(QueueSnapshotCatalog.maximumNameLength) characters"
        case .noteTooLong: return "Snapshot notes can be up to \(QueueSnapshotCatalog.maximumNoteLength) characters"
        case .duplicateName: return "A queue snapshot with that name already exists"
        case .snapshotMissing: return "That queue snapshot no longer exists"
        case .noAvailableTracks: return "None of the tracks in this snapshot are currently in the library"
        }
    }
}

public struct QueueSnapshotResolution: Equatable, Sendable {
    public var availableTracks: [AudioTrack]
    public var missingEntries: [QueueSnapshotEntry]
    public var resolvedCurrentTrackID: UUID?
    public var resolvedCurrentTime: TimeInterval

    public init(
        availableTracks: [AudioTrack],
        missingEntries: [QueueSnapshotEntry],
        resolvedCurrentTrackID: UUID?,
        resolvedCurrentTime: TimeInterval
    ) {
        self.availableTracks = availableTracks
        self.missingEntries = missingEntries
        self.resolvedCurrentTrackID = resolvedCurrentTrackID
        self.resolvedCurrentTime = resolvedCurrentTime
    }
}

public struct QueueSnapshotStoreLoadResult: Equatable, Sendable {
    public var snapshots: [QueueSnapshot]
    public var recoveryWarning: String?

    public init(snapshots: [QueueSnapshot], recoveryWarning: String? = nil) {
        self.snapshots = snapshots
        self.recoveryWarning = recoveryWarning
    }
}

public enum QueueSnapshotCatalog {
    public static let maximumNameLength = 80
    public static let maximumNoteLength = 240
    public static let maximumSnapshots = 50

    public static func cleanedName(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func cleanedNote(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func normalizedNameKey(_ value: String) -> String {
        cleanedName(value).lowercased()
    }

    public static func deduplicatedEntries(_ entries: [QueueSnapshotEntry]) -> [QueueSnapshotEntry] {
        var seen = Set<UUID>()
        return entries.filter { seen.insert($0.trackID).inserted }
    }

    public static func normalized(_ snapshots: [QueueSnapshot]) -> [QueueSnapshot] {
        var seenIDs = Set<UUID>()
        var seenNames = Set<String>()
        let valid = snapshots.filter { snapshot in
            guard !snapshot.name.isEmpty, !snapshot.entries.isEmpty else { return false }
            guard seenIDs.insert(snapshot.id).inserted else { return false }
            return seenNames.insert(normalizedNameKey(snapshot.name)).inserted
        }
        return Array(
            valid.sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }.prefix(maximumSnapshots)
        )
    }

    public static func validate(
        name: String,
        note: String,
        existing: [QueueSnapshot],
        excludingID: UUID? = nil
    ) -> QueueSnapshotError? {
        let cleaned = cleanedName(name)
        if cleaned.isEmpty { return .emptyName }
        if cleaned.count > maximumNameLength { return .nameTooLong }
        if cleanedNote(note).count > maximumNoteLength { return .noteTooLong }
        let key = normalizedNameKey(cleaned)
        if existing.contains(where: { $0.id != excludingID && normalizedNameKey($0.name) == key }) {
            return .duplicateName
        }
        return nil
    }

    public static func capture(
        name: String,
        note: String = "",
        queue: [AudioTrack],
        currentTrackID: UUID?,
        currentTime: TimeInterval,
        existing: [QueueSnapshot],
        now: Date = Date()
    ) -> Result<QueueSnapshot, QueueSnapshotError> {
        guard !queue.isEmpty else { return .failure(.emptyQueue) }
        if let error = validate(name: name, note: note, existing: existing) {
            return .failure(error)
        }
        let entries = queue.map(QueueSnapshotEntry.init(track:))
        return .success(
            QueueSnapshot(
                name: name,
                note: note,
                entries: entries,
                currentTrackID: currentTrackID,
                currentTime: currentTime,
                createdAt: now,
                updatedAt: now
            )
        )
    }

    public static func resolve(_ snapshot: QueueSnapshot, against availableTracks: [AudioTrack]) -> QueueSnapshotResolution {
        let tracksByID = Dictionary(availableTracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var matched: [AudioTrack] = []
        var missing: [QueueSnapshotEntry] = []
        for entry in snapshot.entries {
            if let track = tracksByID[entry.trackID] {
                matched.append(track)
            } else {
                missing.append(entry)
            }
        }
        let resolvedCurrentID: UUID?
        let resolvedTime: TimeInterval
        if let savedID = snapshot.currentTrackID, let activeTrack = tracksByID[savedID] {
            resolvedCurrentID = savedID
            resolvedTime = PlaybackTime.clamped(snapshot.currentTime, duration: activeTrack.duration)
        } else {
            resolvedCurrentID = matched.first?.id
            resolvedTime = 0
        }
        return QueueSnapshotResolution(
            availableTracks: matched,
            missingEntries: missing,
            resolvedCurrentTrackID: resolvedCurrentID,
            resolvedCurrentTime: resolvedTime
        )
    }

    public static func filtered(_ snapshots: [QueueSnapshot], search: String) -> [QueueSnapshot] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return snapshots }
        return snapshots.filter { snapshot in
            if snapshot.name.localizedCaseInsensitiveContains(query) { return true }
            if snapshot.note.localizedCaseInsensitiveContains(query) { return true }
            return snapshot.entries.contains { entry in
                entry.title.localizedCaseInsensitiveContains(query)
                    || (entry.artist?.localizedCaseInsensitiveContains(query) == true)
            }
        }
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.rounded()))
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func exportText(for snapshot: QueueSnapshot) -> String {
        var lines: [String] = [snapshot.name]
        if !snapshot.note.isEmpty {
            lines.append(snapshot.note)
        }
        lines.append("Tracks: \(snapshot.entries.count) | Total: \(formatDuration(snapshot.totalDuration))")
        for (index, entry) in snapshot.entries.enumerated() {
            let marker = entry.trackID == snapshot.currentTrackID ? " [Saved at \(formatDuration(snapshot.currentTime))]" : ""
            if let artist = entry.artist {
                lines.append("\(index + 1). \(entry.title) — \(artist) (\(formatDuration(entry.duration)))\(marker)")
            } else {
                lines.append("\(index + 1). \(entry.title) (\(formatDuration(entry.duration)))\(marker)")
            }
        }
        return lines.joined(separator: "\n")
    }
}

public protocol QueueSnapshotStore: AnyObject {
    func loadQueueSnapshotsWithRecovery() -> QueueSnapshotStoreLoadResult
    func saveQueueSnapshots(_ snapshots: [QueueSnapshot])
}

public extension QueueSnapshotStore {
    func loadQueueSnapshots() -> [QueueSnapshot] {
        loadQueueSnapshotsWithRecovery().snapshots
    }
}

public final class InMemoryQueueSnapshotStore: QueueSnapshotStore {
    private var snapshots: [QueueSnapshot]
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(snapshots: [QueueSnapshot] = [], simulatedRecoveryWarning: String? = nil) {
        self.snapshots = QueueSnapshotCatalog.normalized(snapshots)
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadQueueSnapshotsWithRecovery() -> QueueSnapshotStoreLoadResult {
        QueueSnapshotStoreLoadResult(snapshots: snapshots, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveQueueSnapshots(_ snapshots: [QueueSnapshot]) {
        self.snapshots = QueueSnapshotCatalog.normalized(snapshots)
        saveCount += 1
    }
}

public final class FileQueueSnapshotStore: QueueSnapshotStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadQueueSnapshotsWithRecovery() -> QueueSnapshotStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return QueueSnapshotStoreLoadResult(snapshots: [])
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return QueueSnapshotStoreLoadResult(
                snapshots: [],
                recoveryWarning: "Could not read saved queue snapshots. Starting with an empty snapshot list."
            )
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([QueueSnapshot].self, from: data) {
            return QueueSnapshotStoreLoadResult(snapshots: QueueSnapshotCatalog.normalized(decoded))
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Queue snapshots file was corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Queue snapshots file was corrupted and reset."
        }
        return QueueSnapshotStoreLoadResult(snapshots: [], recoveryWarning: warning)
    }

    public func saveQueueSnapshots(_ snapshots: [QueueSnapshot]) {
        let normalized = QueueSnapshotCatalog.normalized(snapshots)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(normalized) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
