import Foundation

public struct PlaylistM3UEntry: Equatable, Sendable {
    public var location: String
    public var title: String?
    public var durationSeconds: Int?

    public init(location: String, title: String? = nil, durationSeconds: Int? = nil) {
        self.location = location
        self.title = title
        self.durationSeconds = durationSeconds
    }
}

public struct PlaylistM3UDocument: Equatable, Sendable {
    public var name: String?
    public var entries: [PlaylistM3UEntry]

    public init(name: String? = nil, entries: [PlaylistM3UEntry] = []) {
        self.name = name
        self.entries = entries
    }
}

public struct PlaylistM3UMatch: Equatable, Sendable {
    public var trackIDs: [UUID]
    public var unmatchedLocations: [String]
    public var duplicateCount: Int

    public init(trackIDs: [UUID] = [], unmatchedLocations: [String] = [], duplicateCount: Int = 0) {
        self.trackIDs = trackIDs
        self.unmatchedLocations = unmatchedLocations
        self.duplicateCount = duplicateCount
    }
}

public enum PlaylistM3U {
    public static let header = "#EXTM3U"
    public static let fileExtensions = ["m3u", "m3u8"]

    public static func export(name: String, tracks: [AudioTrack]) -> String {
        var lines = [header]
        if let playlistName = UserPlaylist.normalizedName(name) {
            lines.append("#PLAYLIST:\(playlistName)")
        }
        for track in tracks {
            let seconds = track.duration.isFinite ? Int(track.duration.rounded()) : -1
            lines.append("#EXTINF:\(seconds),\(displayTitle(for: track))")
            lines.append(track.url.standardizedFileURL.path)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func displayTitle(for track: AudioTrack) -> String {
        if let artist = track.artist {
            return "\(artist) - \(track.title)"
        }
        if let album = track.album, track.kind == .podcast {
            return "\(album) - \(track.title)"
        }
        return track.title
    }

    public static func parse(_ text: String) -> PlaylistM3UDocument {
        var document = PlaylistM3UDocument()
        var pendingTitle: String?
        var pendingDuration: Int?
        let cleaned = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        for rawLine in cleaned.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                if line.uppercased().hasPrefix("#PLAYLIST:") {
                    let name = String(line.dropFirst("#PLAYLIST:".count))
                    document.name = UserPlaylist.normalizedName(name)
                } else if line.uppercased().hasPrefix("#EXTINF:") {
                    let info = parseExtendedInfo(String(line.dropFirst("#EXTINF:".count)))
                    pendingDuration = info.duration
                    pendingTitle = info.title
                }
                continue
            }
            document.entries.append(PlaylistM3UEntry(location: line, title: pendingTitle, durationSeconds: pendingDuration))
            pendingTitle = nil
            pendingDuration = nil
        }
        return document
    }

    static func parseExtendedInfo(_ info: String) -> (duration: Int?, title: String?) {
        guard let comma = info.firstIndex(of: ",") else {
            return (durationValue(info), nil)
        }
        let duration = durationValue(String(info[..<comma]))
        let title = String(info[info.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
        return (duration, title.isEmpty ? nil : title)
    }

    static func durationValue(_ text: String) -> Int? {
        guard let value = Double(text.trimmingCharacters(in: .whitespaces)), value.isFinite, value >= 0 else { return nil }
        return Int(value.rounded())
    }

    public static func fileURL(for location: String, relativeTo baseDirectory: URL?) -> URL? {
        let trimmed = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let schemeRange = trimmed.range(of: "://") {
            let scheme = trimmed[..<schemeRange.lowerBound].lowercased()
            guard scheme == "file" else { return nil }
            if let url = URL(string: trimmed), url.isFileURL {
                return url.standardizedFileURL
            }
            let path = String(trimmed[schemeRange.upperBound...]).removingPercentEncoding ?? String(trimmed[schemeRange.upperBound...])
            return URL(fileURLWithPath: path).standardizedFileURL
        }
        let path = trimmed.replacingOccurrences(of: "\\\\", with: "/")
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path).standardizedFileURL
        }
        if path.hasPrefix("~/") {
            return URL(fileURLWithPath: NSString(string: path).expandingTildeInPath).standardizedFileURL
        }
        guard let baseDirectory else { return nil }
        return URL(fileURLWithPath: path, relativeTo: baseDirectory).standardizedFileURL
    }

    public static func match(_ entries: [PlaylistM3UEntry], library: [AudioTrack], relativeTo baseDirectory: URL?) -> PlaylistM3UMatch {
        var byPath: [String: UUID] = [:]
        var byFileName: [String: [UUID]] = [:]
        for track in library {
            let standardized = track.url.standardizedFileURL
            byPath[standardized.path] = byPath[standardized.path] ?? track.id
            let resolved = standardized.resolvingSymlinksInPath().path
            byPath[resolved] = byPath[resolved] ?? track.id
            let fileName = standardized.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased()
            byFileName[fileName, default: []].append(track.id)
        }
        var result = PlaylistM3UMatch()
        var seen = Set<UUID>()
        for entry in entries {
            guard let matched = matchedTrackID(for: entry.location, relativeTo: baseDirectory, byPath: byPath, byFileName: byFileName) else {
                result.unmatchedLocations.append(entry.location)
                continue
            }
            if seen.insert(matched).inserted {
                result.trackIDs.append(matched)
            } else {
                result.duplicateCount += 1
            }
        }
        return result
    }

    static func matchedTrackID(for location: String, relativeTo baseDirectory: URL?, byPath: [String: UUID], byFileName: [String: [UUID]]) -> UUID? {
        if let url = fileURL(for: location, relativeTo: baseDirectory) {
            if let id = byPath[url.path] { return id }
            if let id = byPath[url.resolvingSymlinksInPath().path] { return id }
        }
        let fileName = (location.replacingOccurrences(of: "\\\\", with: "/") as NSString).lastPathComponent
            .removingPercentEncoding ?? (location as NSString).lastPathComponent
        let key = fileName.precomposedStringWithCanonicalMapping.lowercased()
        guard let candidates = byFileName[key], candidates.count == 1 else { return nil }
        return candidates[0]
    }

    public static func suggestedFileName(for playlistName: String) -> String {
        let name = UserPlaylist.normalizedName(playlistName) ?? "Playlist"
        let invalid = CharacterSet(charactersIn: "/:\\\\?*\"<>|")
        let safe = name.components(separatedBy: invalid).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        return (safe.isEmpty ? "Playlist" : safe) + ".m3u8"
    }

    public static func fallbackPlaylistName(for fileURL: URL) -> String {
        let fileName = fileURL.lastPathComponent
        let isExtensionOnly = fileName.hasPrefix(".") && !fileName.dropFirst().contains(".")
        let stem = isExtensionOnly ? "" : fileURL.deletingPathExtension().lastPathComponent
        return UserPlaylist.normalizedName(stem) ?? "Imported Playlist"
    }

    public static func availableName(preferred: String, existing: [UserPlaylist]) -> String {
        let base = UserPlaylist.normalizedName(preferred) ?? "Imported Playlist"
        guard UserPlaylistCollection.containsName(base, in: existing) else { return base }
        var suffix = 2
        while UserPlaylistCollection.containsName("\(base) \(suffix)", in: existing) {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }

    public static func importStatusText(playlistName: String, addedCount: Int, unmatchedCount: Int, duplicateCount: Int) -> String {
        var parts = [addedCount == 1 ? "1 track" : "\(addedCount) tracks"]
        if unmatchedCount > 0 {
            parts.append(unmatchedCount == 1 ? "1 file not in the library" : "\(unmatchedCount) files not in the library")
        }
        if duplicateCount > 0 {
            parts.append(duplicateCount == 1 ? "1 duplicate skipped" : "\(duplicateCount) duplicates skipped")
        }
        return "Imported \(playlistName) with \(parts.joined(separator: ", "))"
    }
}
