import AVFoundation
import Foundation

public enum ImportRejectionReason: Equatable, Hashable, Sendable {
    case missingFile
    case unsupportedFormat
    case corruptedFile
    case unreadableFolder

    public var errorKind: PlaybackErrorKind {
        switch self {
        case .missingFile:
            return .missingFile
        case .unsupportedFormat:
            return .unsupportedFormat
        case .corruptedFile, .unreadableFolder:
            return .corruptedFile
        }
    }
}

public struct ImportRejection: Equatable, Hashable, Sendable {
    public let url: URL
    public let reason: ImportRejectionReason

    public init(url: URL, reason: ImportRejectionReason) {
        self.url = url
        self.reason = reason
    }
}

public struct ImportResult: Equatable, Sendable {
    public var tracks: [AudioTrack]
    public var rejections: [ImportRejection]
    public var duplicateCount: Int

    public init(tracks: [AudioTrack] = [], rejections: [ImportRejection] = [], duplicateCount: Int = 0) {
        self.tracks = tracks
        self.rejections = rejections
        self.duplicateCount = duplicateCount
    }

    public var isEmpty: Bool { tracks.isEmpty && rejections.isEmpty }

    public func rejections(for reason: ImportRejectionReason) -> [ImportRejection] {
        rejections.filter { $0.reason == reason }
    }

    public mutating func merge(_ other: ImportResult) {
        tracks.append(contentsOf: other.tracks)
        rejections.append(contentsOf: other.rejections)
        duplicateCount += other.duplicateCount
    }
}

public struct AudioFileMetadata: Equatable, Sendable {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var duration: TimeInterval

    public init(title: String? = nil, artist: String? = nil, album: String? = nil, duration: TimeInterval) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }
}

public enum AudioLibraryImporter {
    public static let supportedExtensions: Set<String> = ["wav", "mp3", "m4a", "aac", "aif", "aiff", "caf", "flac"]

    public static func isSupportedAudioFile(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func scan(_ urls: [URL], existing: [AudioTrack] = [], recursive: Bool = true) async -> ImportResult {
        var result = ImportResult()
        var seen = Set(existing.map { normalizedPath($0.url) })
        for url in urls {
            await importURL(url, recursive: recursive, seen: &seen, into: &result)
        }
        return result
    }

    public static func scanFolder(_ folder: URL, existing: [AudioTrack] = [], recursive: Bool = true) async -> ImportResult {
        await scan([folder], existing: existing, recursive: recursive)
    }

    private static func collectFiles(in folder: URL, recursive: Bool, into files: inout [URL]) {
        let options: FileManager.DirectoryEnumerationOptions = recursive ? [.skipsHiddenFiles] : [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: options
        ) else {
            return
        }
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true { continue }
            if file.lastPathComponent.hasPrefix(".") { continue }
            files.append(file)
        }
    }

    static func normalizedPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private static func importURL(_ url: URL, recursive: Bool, seen: inout Set<String>, into result: inout ImportResult) async {
        let resolved = url.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDirectory) else {
            result.rejections.append(ImportRejection(url: url, reason: .missingFile))
            return
        }
        if isDirectory.boolValue {
            await importFolder(resolved, recursive: recursive, seen: &seen, into: &result)
            return
        }
        await importFile(url, seen: &seen, into: &result)
    }

    private static func importFolder(_ folder: URL, recursive: Bool, seen: inout Set<String>, into result: inout ImportResult) async {
        var files: [URL] = []
        collectFiles(in: folder, recursive: recursive, into: &files)
        files.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        for file in files {
            await importFile(file, seen: &seen, into: &result)
        }
    }

    private static func importFile(_ url: URL, seen: inout Set<String>, into result: inout ImportResult) async {
        guard isSupportedAudioFile(url) else {
            result.rejections.append(ImportRejection(url: url, reason: .unsupportedFormat))
            return
        }
        let key = normalizedPath(url)
        guard !seen.contains(key) else {
            result.duplicateCount += 1
            return
        }
        guard let metadata = await readMetadata(at: url) else {
            result.rejections.append(ImportRejection(url: url, reason: .corruptedFile))
            return
        }
        seen.insert(key)
        result.tracks.append(AudioTrack(
            url: url,
            title: metadata.title,
            artist: metadata.artist,
            album: metadata.album,
            duration: metadata.duration
        ))
    }

    public static func readMetadata(at url: URL) async -> AudioFileMetadata? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let sampleRate = file.fileFormat.sampleRate
        guard file.length > 0, sampleRate > 0 else { return nil }
        let duration = Double(file.length) / sampleRate
        guard duration.isFinite, duration > 0 else { return nil }
        var metadata = AudioFileMetadata(duration: duration)
        let asset = AVURLAsset(url: url)
        let items = (try? await asset.load(.commonMetadata)) ?? []
        for item in items {
            guard let loaded = try? await item.load(.stringValue) else { continue }
            let value = loaded.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { continue }
            switch item.commonKey {
            case .commonKeyTitle?:
                metadata.title = value
            case .commonKeyArtist?:
                metadata.artist = value
            case .commonKeyAlbumName?:
                metadata.album = value
            default:
                continue
            }
        }
        return metadata
    }
}
