import Foundation

public struct StoredTrack: Codable, Equatable, Sendable {
    public var id: UUID
    public var url: URL
    public var title: String
    public var artist: String?
    public var album: String?
    public var duration: TimeInterval
    public var kind: String

    public init(_ track: AudioTrack) {
        id = track.id
        url = track.url
        title = track.title
        artist = track.artist
        album = track.album
        duration = track.duration
        kind = track.kind.rawValue
    }

    public var track: AudioTrack {
        AudioTrack(
            id: id,
            url: url,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            kind: MediaKind(rawValue: kind) ?? .music
        )
    }
}

public struct LibrarySnapshot: Codable, Equatable, Sendable {
    public var version: Int
    public var tracks: [StoredTrack]
    public var sourceFolders: [URL]

    public init(tracks: [AudioTrack], version: Int = 1, sourceFolders: [URL] = []) {
        self.version = version
        self.tracks = tracks.map(StoredTrack.init)
        self.sourceFolders = sourceFolders
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case tracks
        case sourceFolders
    }

    public init(from decoder: Decoder) throws {
        if let legacyTracks = try? decoder.singleValueContainer().decode([StoredTrack].self) {
            version = 1
            tracks = legacyTracks
            sourceFolders = []
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        tracks = try container.decode([StoredTrack].self, forKey: .tracks)
        sourceFolders = try container.decodeIfPresent([URL].self, forKey: .sourceFolders) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(tracks, forKey: .tracks)
        try container.encode(sourceFolders, forKey: .sourceFolders)
    }
}

public enum LibrarySourceFolders {
    public static func normalizedKey(_ folder: URL) -> String {
        folder.standardizedFileURL.resolvingSymlinksInPath().path
    }

    public static func deduplicated(_ folders: [URL]) -> [URL] {
        var seen = Set<String>()
        return folders.filter { seen.insert(normalizedKey($0)).inserted }
    }

    public static func contains(_ folders: [URL], _ folder: URL) -> Bool {
        let key = normalizedKey(folder)
        return folders.contains { normalizedKey($0) == key }
    }
}

@MainActor
public protocol LibraryStore: AnyObject {
    func loadLibrary() -> [AudioTrack]
    func saveLibrary(_ tracks: [AudioTrack])
    func loadSourceFolders() -> [URL]
    func saveSourceFolders(_ folders: [URL])
    var corruptionBackupURL: URL? { get }
}

public extension LibraryStore {
    func loadSourceFolders() -> [URL] { [] }
    func saveSourceFolders(_ folders: [URL]) {}
    var corruptionBackupURL: URL? { nil }
}

@MainActor
public final class InMemoryLibraryStore: LibraryStore {
    private var tracks: [AudioTrack]
    private var sourceFolders: [URL]
    public private(set) var saveCount = 0

    public init(tracks: [AudioTrack] = [], sourceFolders: [URL] = []) {
        self.tracks = tracks
        self.sourceFolders = LibrarySourceFolders.deduplicated(sourceFolders)
    }

    public func loadLibrary() -> [AudioTrack] {
        tracks
    }

    public func saveLibrary(_ tracks: [AudioTrack]) {
        self.tracks = tracks
        saveCount += 1
    }

    public func loadSourceFolders() -> [URL] {
        sourceFolders
    }

    public func saveSourceFolders(_ folders: [URL]) {
        sourceFolders = LibrarySourceFolders.deduplicated(folders)
        saveCount += 1
    }
}

@MainActor
public final class FileLibraryStore: LibraryStore {
    public let fileURL: URL
    public private(set) var lastError: String?
    public private(set) var recoveredFromCorruption = false
    public private(set) var corruptionBackupURL: URL?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private enum ReadOutcome {
        case missing
        case unreadable
        case corrupted(String)
        case decoded(LibrarySnapshot)
    }

    private func readSnapshot() -> ReadOutcome {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .missing }
        guard let data = try? Data(contentsOf: fileURL) else { return .unreadable }
        do {
            return .decoded(try JSONDecoder().decode(LibrarySnapshot.self, from: data))
        } catch {
            return .corrupted(String(describing: error))
        }
    }

    private func existingSnapshotForSaving() -> LibrarySnapshot {
        if case .decoded(let snapshot) = readSnapshot() {
            return snapshot
        }
        return LibrarySnapshot(tracks: [])
    }

    private func writeSnapshot(_ snapshot: LibrarySnapshot) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(snapshot)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
            lastError = nil
        } catch {
            lastError = String(describing: error)
        }
    }

    public func loadLibrary() -> [AudioTrack] {
        recoveredFromCorruption = false
        switch readSnapshot() {
        case .missing:
            return []
        case .unreadable:
            lastError = "unreadable"
            return []
        case .corrupted(let message):
            lastError = message
            recoveredFromCorruption = true
            corruptionBackupURL = CorruptStoreBackup.preserveCorruptedFile(at: fileURL) ?? corruptionBackupURL
            return []
        case .decoded(let snapshot):
            lastError = nil
            var seen = Set<UUID>()
            return snapshot.tracks.map(\.track).filter { seen.insert($0.id).inserted }
        }
    }

    public func loadSourceFolders() -> [URL] {
        guard case .decoded(let snapshot) = readSnapshot() else { return [] }
        return LibrarySourceFolders.deduplicated(snapshot.sourceFolders)
    }

    public func saveLibrary(_ tracks: [AudioTrack]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.tracks = tracks.map(StoredTrack.init)
        writeSnapshot(snapshot)
    }

    public func saveSourceFolders(_ folders: [URL]) {
        var snapshot = existingSnapshotForSaving()
        snapshot.sourceFolders = LibrarySourceFolders.deduplicated(folders)
        writeSnapshot(snapshot)
    }
}
