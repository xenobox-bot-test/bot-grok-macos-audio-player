import Foundation

public enum LibraryDropItemKind: Equatable, Sendable {
    case audioFile
    case folder
    case playlistFile
    case unsupportedFile
    case missing
}

public struct LibraryDropPlan: Equatable, Sendable {
    public var mediaURLs: [URL]
    public var playlistURLs: [URL]
    public var unsupportedURLs: [URL]
    public var missingURLs: [URL]
    public var repeatedDropCount: Int

    public init(
        mediaURLs: [URL] = [],
        playlistURLs: [URL] = [],
        unsupportedURLs: [URL] = [],
        missingURLs: [URL] = [],
        repeatedDropCount: Int = 0
    ) {
        self.mediaURLs = mediaURLs
        self.playlistURLs = playlistURLs
        self.unsupportedURLs = unsupportedURLs
        self.missingURLs = missingURLs
        self.repeatedDropCount = repeatedDropCount
    }

    public var isEmpty: Bool {
        mediaURLs.isEmpty && playlistURLs.isEmpty && unsupportedURLs.isEmpty && missingURLs.isEmpty && repeatedDropCount == 0
    }

    public var importableURLs: [URL] {
        mediaURLs + unsupportedURLs + missingURLs
    }
}

public struct LibraryDropSummary: Equatable, Sendable {
    public var importedCount: Int
    public var duplicateCount: Int
    public var rejectedCount: Int
    public var createdPlaylistCount: Int
    public var failedPlaylistCount: Int

    public init(
        importedCount: Int = 0,
        duplicateCount: Int = 0,
        rejectedCount: Int = 0,
        createdPlaylistCount: Int = 0,
        failedPlaylistCount: Int = 0
    ) {
        self.importedCount = importedCount
        self.duplicateCount = duplicateCount
        self.rejectedCount = rejectedCount
        self.createdPlaylistCount = createdPlaylistCount
        self.failedPlaylistCount = failedPlaylistCount
    }

    public var text: String {
        if importedCount == 0, duplicateCount == 0, rejectedCount == 0, createdPlaylistCount == 0, failedPlaylistCount == 0 {
            return "Nothing was dropped"
        }
        var parts = ["Imported \(importedCount) from the drop"]
        if duplicateCount > 0 {
            parts.append("duplicates skipped \(duplicateCount)")
        }
        if rejectedCount > 0 {
            parts.append("rejected \(rejectedCount)")
        }
        if createdPlaylistCount == 1 {
            parts.append("1 playlist added")
        } else if createdPlaylistCount > 1 {
            parts.append("\(createdPlaylistCount) playlists added")
        }
        if failedPlaylistCount == 1 {
            parts.append("1 playlist not added")
        } else if failedPlaylistCount > 1 {
            parts.append("\(failedPlaylistCount) playlists not added")
        }
        return parts.joined(separator: ", ")
    }
}

public enum LibraryDropImport {
    public static func kind(of url: URL, fileManager: FileManager = .default) -> LibraryDropItemKind {
        guard url.isFileURL else { return .unsupportedFile }
        var isDirectory: ObjCBool = false
        let resolved = url.resolvingSymlinksInPath()
        guard fileManager.fileExists(atPath: resolved.path, isDirectory: &isDirectory) else {
            return .missing
        }
        if isDirectory.boolValue {
            return .folder
        }
        if PlaylistM3U.fileExtensions.contains(url.pathExtension.lowercased()) {
            return .playlistFile
        }
        if AudioLibraryImporter.isSupportedAudioFile(url) {
            return .audioFile
        }
        return .unsupportedFile
    }

    public static func plan(for urls: [URL], fileManager: FileManager = .default) -> LibraryDropPlan {
        var plan = LibraryDropPlan()
        var seen = Set<String>()
        for url in urls {
            let key = url.isFileURL ? AudioLibraryImporter.normalizedPath(url) : url.absoluteString
            guard seen.insert(key).inserted else {
                plan.repeatedDropCount += 1
                continue
            }
            switch kind(of: url, fileManager: fileManager) {
            case .audioFile, .folder:
                plan.mediaURLs.append(url)
            case .playlistFile:
                plan.playlistURLs.append(url)
            case .unsupportedFile:
                plan.unsupportedURLs.append(url)
            case .missing:
                plan.missingURLs.append(url)
            }
        }
        return plan
    }

    public static func referencedLocalFiles(inPlaylistAt url: URL) -> [URL] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return [] }
        let document = PlaylistM3U.parse(text)
        let base = url.deletingLastPathComponent()
        return document.entries.compactMap { PlaylistM3U.fileURL(for: $0.location, relativeTo: base) }
    }
}
