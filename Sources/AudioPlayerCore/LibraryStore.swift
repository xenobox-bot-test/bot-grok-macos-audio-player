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

    public init(tracks: [AudioTrack], version: Int = 1) {
        self.version = version
        self.tracks = tracks.map(StoredTrack.init)
    }
}

@MainActor
public protocol LibraryStore: AnyObject {
    func loadLibrary() -> [AudioTrack]
    func saveLibrary(_ tracks: [AudioTrack])
}

@MainActor
public final class InMemoryLibraryStore: LibraryStore {
    private var tracks: [AudioTrack]
    public private(set) var saveCount = 0

    public init(tracks: [AudioTrack] = []) {
        self.tracks = tracks
    }

    public func loadLibrary() -> [AudioTrack] {
        tracks
    }

    public func saveLibrary(_ tracks: [AudioTrack]) {
        self.tracks = tracks
        saveCount += 1
    }
}

@MainActor
public final class FileLibraryStore: LibraryStore {
    public let fileURL: URL
    public private(set) var lastError: String?
    public private(set) var recoveredFromCorruption = false

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadLibrary() -> [AudioTrack] {
        recoveredFromCorruption = false
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        guard let data = try? Data(contentsOf: fileURL) else {
            lastError = "unreadable"
            return []
        }
        do {
            let snapshot = try JSONDecoder().decode(LibrarySnapshot.self, from: data)
            lastError = nil
            var seen = Set<UUID>()
            return snapshot.tracks.map(\.track).filter { seen.insert($0.id).inserted }
        } catch {
            lastError = String(describing: error)
            recoveredFromCorruption = true
            return []
        }
    }

    public func saveLibrary(_ tracks: [AudioTrack]) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(LibrarySnapshot(tracks: tracks))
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
}
