import Foundation

public struct LibraryRefreshResult: Equatable, Sendable {
    public var library: [AudioTrack]
    public var removed: [AudioTrack]
    public var added: [AudioTrack]
    public var rejections: [ImportRejection]

    public init(
        library: [AudioTrack],
        removed: [AudioTrack],
        added: [AudioTrack],
        rejections: [ImportRejection] = []
    ) {
        self.library = library
        self.removed = removed
        self.added = added
        self.rejections = rejections
    }
}

public enum LibraryRefresh {
    public static func fileIsPresent(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return exists && !isDirectory.boolValue
    }

    public static func missingTracks(in tracks: [AudioTrack]) -> [AudioTrack] {
        tracks.filter { !fileIsPresent($0.url) }
    }

    public static func removingMissingTracks(from tracks: [AudioTrack]) -> [AudioTrack] {
        tracks.filter { fileIsPresent($0.url) }
    }

    public static func refresh(
        library: [AudioTrack],
        sourceFolders: [URL],
        recursive: Bool = true
    ) async -> LibraryRefreshResult {
        let removed = missingTracks(in: library)
        var kept = removingMissingTracks(from: library)
        var added: [AudioTrack] = []
        var rejections: [ImportRejection] = []
        if !sourceFolders.isEmpty {
            let scanned = await AudioLibraryImporter.scan(sourceFolders, existing: kept, recursive: recursive)
            added = scanned.tracks
            rejections = scanned.rejections
            kept.append(contentsOf: scanned.tracks)
        }
        return LibraryRefreshResult(library: kept, removed: removed, added: added, rejections: rejections)
    }
}
