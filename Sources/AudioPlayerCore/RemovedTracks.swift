import Foundation

public enum RemovedTrackSource: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case queue
    case library

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .queue: return "Queue"
        case .library: return "Library"
        }
    }
}

public struct RemovedTrackRecord: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var trackID: UUID
    public var url: URL
    public var title: String
    public var artist: String?
    public var album: String?
    public var duration: TimeInterval
    public var kind: MediaKind
    public var source: RemovedTrackSource
    public var index: Int
    public var removedAt: Date

    public init(
        id: UUID = UUID(),
        track: AudioTrack,
        source: RemovedTrackSource,
        index: Int,
        removedAt: Date = Date()
    ) {
        self.id = id
        self.trackID = track.id
        self.url = track.url
        self.title = track.title
        self.artist = track.artist
        self.album = track.album
        self.duration = track.duration
        self.kind = track.kind
        self.source = source
        self.index = max(0, index)
        self.removedAt = removedAt
    }

    public var track: AudioTrack {
        AudioTrack(id: trackID, url: url, title: title, artist: artist, album: album, duration: duration, kind: kind)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case trackID
        case url
        case title
        case artist
        case album
        case duration
        case kind
        case source
        case index
        case removedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let trackID = try container.decode(UUID.self, forKey: .trackID)
        let urlString = try container.decode(String.self, forKey: .url)
        guard !urlString.isEmpty, let url = URL(string: urlString) else {
            throw DecodingError.dataCorruptedError(forKey: .url, in: container, debugDescription: "Invalid removed track URL")
        }
        let rawSource = ((try? container.decodeIfPresent(String.self, forKey: .source)) ?? nil) ?? ""
        let duration = ((try? container.decodeIfPresent(TimeInterval.self, forKey: .duration)) ?? nil) ?? 0
        let rawKind = ((try? container.decodeIfPresent(String.self, forKey: .kind)) ?? nil) ?? ""
        self.id = ((try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? nil) ?? UUID()
        self.trackID = trackID
        self.url = url
        let title = ((try? container.decodeIfPresent(String.self, forKey: .title)) ?? nil) ?? ""
        self.title = title.isEmpty ? url.deletingPathExtension().lastPathComponent : title
        self.artist = (try? container.decodeIfPresent(String.self, forKey: .artist)) ?? nil
        self.album = (try? container.decodeIfPresent(String.self, forKey: .album)) ?? nil
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.kind = MediaKind(rawValue: rawKind) ?? .music
        self.source = RemovedTrackSource(rawValue: rawSource) ?? .queue
        self.index = max(0, ((try? container.decodeIfPresent(Int.self, forKey: .index)) ?? nil) ?? 0)
        self.removedAt = ((try? container.decodeIfPresent(Date.self, forKey: .removedAt)) ?? nil) ?? Date(timeIntervalSince1970: 0)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(trackID, forKey: .trackID)
        try container.encode(url.absoluteString, forKey: .url)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(artist, forKey: .artist)
        try container.encodeIfPresent(album, forKey: .album)
        try container.encode(duration, forKey: .duration)
        try container.encode(kind.rawValue, forKey: .kind)
        try container.encode(source, forKey: .source)
        try container.encode(index, forKey: .index)
        try container.encode(removedAt, forKey: .removedAt)
    }
}

extension MediaKind: Codable {}

private struct RemovedTrackAnyKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

private struct RemovedTrackSkippedEntry: Decodable {
    init(from decoder: Decoder) throws {
        if var array = try? decoder.unkeyedContainer() {
            while !array.isAtEnd {
                _ = try array.decode(RemovedTrackSkippedEntry.self)
            }
            return
        }
        if let object = try? decoder.container(keyedBy: RemovedTrackAnyKey.self) {
            for key in object.allKeys {
                _ = try object.decode(RemovedTrackSkippedEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

public struct RemovedTracksLog: Codable, Equatable, Sendable {
    public static let standard = RemovedTracksLog()
    public static let historyLimits = [20, 50, 100, 200]
    public static let defaultHistoryLimit = 50

    public var isRecordingEnabled: Bool
    public var recordsQueueRemovals: Bool
    public var recordsLibraryRemovals: Bool
    public var restoresToOriginalPosition: Bool
    public var historyLimit: Int
    public var records: [RemovedTrackRecord]

    public init(
        isRecordingEnabled: Bool = true,
        recordsQueueRemovals: Bool = true,
        recordsLibraryRemovals: Bool = true,
        restoresToOriginalPosition: Bool = true,
        historyLimit: Int = RemovedTracksLog.defaultHistoryLimit,
        records: [RemovedTrackRecord] = []
    ) {
        self.isRecordingEnabled = isRecordingEnabled
        self.recordsQueueRemovals = recordsQueueRemovals
        self.recordsLibraryRemovals = recordsLibraryRemovals
        self.restoresToOriginalPosition = restoresToOriginalPosition
        self.historyLimit = RemovedTracksLog.normalizedLimit(historyLimit)
        self.records = RemovedTracksLog.trimmed(records, limit: self.historyLimit)
    }

    public var settingsAreDefault: Bool {
        var copy = self
        copy.records = []
        var standard = RemovedTracksLog.standard
        standard.records = []
        return copy == standard
    }

    public var summary: String {
        guard isRecordingEnabled else { return "Not recording removals" }
        var parts = [records.count == 1 ? "1 removed track" : "\(records.count) removed tracks"]
        if !recordsQueueRemovals { parts.append("Queue removals ignored") }
        if !recordsLibraryRemovals { parts.append("Library removals ignored") }
        parts.append("Keeps \(historyLimit)")
        return parts.joined(separator: ", ")
    }

    public static func normalizedLimit(_ limit: Int) -> Int {
        min(max(limit, historyLimits.first ?? 20), historyLimits.last ?? 200)
    }

    public static func trimmed(_ records: [RemovedTrackRecord], limit: Int) -> [RemovedTrackRecord] {
        var seen = Set<UUID>()
        let unique = records.filter { seen.insert($0.id).inserted }
        let sorted = unique.enumerated().sorted { lhs, rhs in
            if lhs.element.removedAt != rhs.element.removedAt { return lhs.element.removedAt > rhs.element.removedAt }
            return lhs.offset < rhs.offset
        }.map(\.element)
        return Array(sorted.prefix(max(0, limit)))
    }

    public func recordsRemoval(_ record: RemovedTrackRecord) -> RemovedTracksLog {
        guard isRecordingEnabled else { return self }
        switch record.source {
        case .queue:
            guard recordsQueueRemovals else { return self }
        case .library:
            guard recordsLibraryRemovals else { return self }
        }
        var updated = self
        updated.records = RemovedTracksLog.trimmed([record] + records, limit: historyLimit)
        return updated
    }

    public func removing(recordIDs: Set<UUID>) -> RemovedTracksLog {
        var updated = self
        updated.records = records.filter { !recordIDs.contains($0.id) }
        return updated
    }

    public func filtered(searchText: String, source: RemovedTrackSource?) -> [RemovedTrackRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return records.filter { record in
            if let source, record.source != source { return false }
            guard !query.isEmpty else { return true }
            let fields = [record.title, record.artist ?? "", record.album ?? "", record.url.lastPathComponent]
            return fields.contains { $0.lowercased().contains(query) }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case isRecordingEnabled
        case recordsQueueRemovals
        case recordsLibraryRemovals
        case restoresToOriginalPosition
        case historyLimit
        case records
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var records: [RemovedTrackRecord] = []
        if var array = try? container.nestedUnkeyedContainer(forKey: .records) {
            while !array.isAtEnd {
                if let record = try? array.decode(RemovedTrackRecord.self) {
                    records.append(record)
                } else if (try? array.decode(RemovedTrackSkippedEntry.self)) == nil {
                    break
                }
            }
        }
        self.init(
            isRecordingEnabled: (try? container.decodeIfPresent(Bool.self, forKey: .isRecordingEnabled)) ?? true,
            recordsQueueRemovals: (try? container.decodeIfPresent(Bool.self, forKey: .recordsQueueRemovals)) ?? true,
            recordsLibraryRemovals: (try? container.decodeIfPresent(Bool.self, forKey: .recordsLibraryRemovals)) ?? true,
            restoresToOriginalPosition: (try? container.decodeIfPresent(Bool.self, forKey: .restoresToOriginalPosition)) ?? true,
            historyLimit: ((try? container.decodeIfPresent(Int.self, forKey: .historyLimit)) ?? nil) ?? RemovedTracksLog.defaultHistoryLimit,
            records: records
        )
    }
}

public struct RemovedTracksStoreLoadResult: Equatable, Sendable {
    public var log: RemovedTracksLog
    public var recoveryWarning: String?

    public init(log: RemovedTracksLog, recoveryWarning: String? = nil) {
        self.log = log
        self.recoveryWarning = recoveryWarning
    }
}

public protocol RemovedTracksStore: AnyObject {
    func loadRemovedTracksWithRecovery() -> RemovedTracksStoreLoadResult
    func saveRemovedTracks(_ log: RemovedTracksLog)
}

public final class InMemoryRemovedTracksStore: RemovedTracksStore {
    private var log: RemovedTracksLog
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(log: RemovedTracksLog = .standard, simulatedRecoveryWarning: String? = nil) {
        self.log = log
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public var savedLog: RemovedTracksLog { log }

    public func loadRemovedTracksWithRecovery() -> RemovedTracksStoreLoadResult {
        RemovedTracksStoreLoadResult(log: log, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveRemovedTracks(_ log: RemovedTracksLog) {
        self.log = log
        saveCount += 1
    }
}

public final class FileRemovedTracksStore: RemovedTracksStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadRemovedTracksWithRecovery() -> RemovedTracksStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return RemovedTracksStoreLoadResult(log: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return RemovedTracksStoreLoadResult(
                log: .standard,
                recoveryWarning: "Could not read Removed Tracks history. Starting with an empty history."
            )
        }
        if let decoded = try? JSONDecoder().decode(RemovedTracksLog.self, from: data) {
            return RemovedTracksStoreLoadResult(log: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Removed Tracks history was corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Removed Tracks history was corrupted and reset."
        }
        return RemovedTracksStoreLoadResult(log: .standard, recoveryWarning: warning)
    }

    public func saveRemovedTracks(_ log: RemovedTracksLog) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(log) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
