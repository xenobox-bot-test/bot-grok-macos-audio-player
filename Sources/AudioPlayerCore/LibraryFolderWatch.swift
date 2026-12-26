import Foundation

public struct LibraryFolderWatchPreferences: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var baseline: LibraryFolderSnapshot?

    public init(isEnabled: Bool = true, baseline: LibraryFolderSnapshot? = nil) {
        self.isEnabled = isEnabled
        self.baseline = baseline
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case baseline
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        baseline = try? container.decodeIfPresent(LibraryFolderSnapshot.self, forKey: .baseline)
    }
}

public protocol LibraryFolderWatchPreferencesStore: AnyObject {
    func loadLibraryFolderWatchPreferences() -> LibraryFolderWatchPreferences
    func saveLibraryFolderWatchPreferences(_ preferences: LibraryFolderWatchPreferences)
}

public final class InMemoryLibraryFolderWatchPreferencesStore: LibraryFolderWatchPreferencesStore {
    private var preferences: LibraryFolderWatchPreferences
    public private(set) var saveCount = 0

    public init(preferences: LibraryFolderWatchPreferences = LibraryFolderWatchPreferences()) {
        self.preferences = preferences
    }

    public func loadLibraryFolderWatchPreferences() -> LibraryFolderWatchPreferences {
        preferences
    }

    public func saveLibraryFolderWatchPreferences(_ preferences: LibraryFolderWatchPreferences) {
        self.preferences = preferences
        saveCount += 1
    }
}

public final class FileLibraryFolderWatchPreferencesStore: LibraryFolderWatchPreferencesStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadLibraryFolderWatchPreferences() -> LibraryFolderWatchPreferences {
        guard let data = try? Data(contentsOf: fileURL) else { return LibraryFolderWatchPreferences() }
        return (try? JSONDecoder().decode(LibraryFolderWatchPreferences.self, from: data)) ?? LibraryFolderWatchPreferences()
    }

    public func saveLibraryFolderWatchPreferences(_ preferences: LibraryFolderWatchPreferences) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}

public struct LibraryFolderFileStamp: Codable, Equatable, Hashable, Sendable {
    public var path: String
    public var byteCount: Int64
    public var modifiedAt: TimeInterval

    public init(path: String, byteCount: Int64, modifiedAt: TimeInterval) {
        self.path = path
        self.byteCount = byteCount
        self.modifiedAt = modifiedAt
    }
}

public struct LibraryFolderSnapshot: Codable, Equatable, Sendable {
    public var sourceFolderKeys: [String]
    public var missingFolderKeys: [String]
    public var files: [LibraryFolderFileStamp]

    public init(sourceFolderKeys: [String] = [], missingFolderKeys: [String] = [], files: [LibraryFolderFileStamp] = []) {
        self.sourceFolderKeys = sourceFolderKeys
        self.missingFolderKeys = missingFolderKeys
        self.files = files
    }

    public var filePaths: Set<String> {
        Set(files.map(\.path))
    }

    public func newFilePaths(comparedTo previous: LibraryFolderSnapshot) -> [String] {
        let known = previous.filePaths
        return files.map(\.path).filter { !known.contains($0) }
    }
}

public enum LibraryFolderSnapshotReader {
    public static func snapshot(sourceFolders: [URL], recursive: Bool = true) -> LibraryFolderSnapshot {
        var folderKeys: [String] = []
        var missing: [String] = []
        var stamps: [String: LibraryFolderFileStamp] = [:]
        for folder in LibrarySourceFolders.deduplicated(sourceFolders) {
            let key = LibrarySourceFolders.normalizedKey(folder)
            folderKeys.append(key)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                missing.append(key)
                continue
            }
            for file in audioFiles(in: folder, recursive: recursive) {
                let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let path = AudioLibraryImporter.normalizedPath(file)
                stamps[path] = LibraryFolderFileStamp(
                    path: path,
                    byteCount: Int64(values?.fileSize ?? 0),
                    modifiedAt: values?.contentModificationDate?.timeIntervalSince1970 ?? 0
                )
            }
        }
        return LibraryFolderSnapshot(
            sourceFolderKeys: folderKeys.sorted(),
            missingFolderKeys: missing.sorted(),
            files: stamps.values.sorted { $0.path < $1.path }
        )
    }

    private static func audioFiles(in folder: URL, recursive: Bool) -> [URL] {
        let options: FileManager.DirectoryEnumerationOptions = recursive ? [.skipsHiddenFiles] : [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: options
        ) else {
            return []
        }
        var files: [URL] = []
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true { continue }
            if file.lastPathComponent.hasPrefix(".") { continue }
            guard AudioLibraryImporter.isSupportedAudioFile(file) else { continue }
            files.append(file)
        }
        return files
    }
}

public enum LibraryFolderWatchObservation: Equatable, Sendable {
    case baselineRecorded
    case unchanged
    case waitingForFilesToSettle
    case settledChange(newFilePaths: [String])
}

public struct LibraryFolderWatchTracker: Equatable, Sendable {
    public private(set) var baseline: LibraryFolderSnapshot?
    public private(set) var pending: LibraryFolderSnapshot?

    public init(baseline: LibraryFolderSnapshot? = nil) {
        self.baseline = baseline
    }

    public var isWaitingForFilesToSettle: Bool {
        pending != nil
    }

    public mutating func observe(_ snapshot: LibraryFolderSnapshot) -> LibraryFolderWatchObservation {
        guard let baseline else {
            self.baseline = snapshot
            pending = nil
            return .baselineRecorded
        }
        if snapshot == baseline {
            pending = nil
            return .unchanged
        }
        if pending == snapshot {
            let newPaths = snapshot.newFilePaths(comparedTo: baseline)
            self.baseline = snapshot
            pending = nil
            return .settledChange(newFilePaths: newPaths)
        }
        pending = snapshot
        return .waitingForFilesToSettle
    }

    public mutating func adoptBaseline(_ snapshot: LibraryFolderSnapshot) {
        baseline = snapshot
        pending = nil
    }

    public mutating func mergeBaseline(_ snapshot: LibraryFolderSnapshot) {
        baseline = snapshot
    }
}

public enum LibraryFolderWatchText {
    public static func status(
        isEnabled: Bool,
        hasSourceFolders: Bool,
        isWaiting: Bool,
        lastAddedCount: Int?,
        lastRejectedCount: Int
    ) -> String {
        guard isEnabled else { return "Folder watching is off" }
        guard hasSourceFolders else { return "Add a source folder to watch for new files" }
        if isWaiting { return "Waiting for new files to finish copying" }
        guard let lastAddedCount else { return "Watching source folders for new files" }
        if lastAddedCount == 0 && lastRejectedCount == 0 { return "Watching source folders for new files" }
        var parts: [String] = []
        if lastAddedCount > 0 {
            parts.append(lastAddedCount == 1 ? "Added 1 new file" : "Added \(lastAddedCount) new files")
        }
        if lastRejectedCount > 0 {
            parts.append(lastRejectedCount == 1 ? "1 unreadable file skipped" : "\(lastRejectedCount) unreadable files skipped")
        }
        if parts.isEmpty { return "Watching source folders for new files" }
        return parts.joined(separator: ", ")
    }
}
