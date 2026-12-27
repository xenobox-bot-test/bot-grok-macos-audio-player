import Foundation

public enum PLSPlaylistError: Error, Equatable, LocalizedError {
    case invalid(String)
    case line(Int, String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        case .line(let number, let message): return "PLS line \(number): \(message)"
        }
    }
}

public struct PLSEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var location: String
    public var title: String
    public var length: Int
    public var trackID: UUID?
    public var baseDirectory: String? = nil

    public init(id: UUID = UUID(), location: String, title: String, length: Int = -1, trackID: UUID? = nil) {
        self.id = id
        self.location = location
        self.title = title
        self.length = length
        self.trackID = trackID
    }

    public init(track: AudioTrack) {
        self.init(
            location: track.url.isFileURL ? track.url.standardizedFileURL.path : track.url.absoluteString,
            title: track.title,
            length: track.duration > 0 ? Int(min(track.duration, 10_000_000).rounded()) : -1,
            trackID: track.id
        )
    }

    public var isRemote: Bool {
        let lower = location.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://")
    }
}

public enum PLSPathStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case relative
    case absolute
    case fileURL

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .relative: return "Relative Paths"
        case .absolute: return "Absolute Paths"
        case .fileURL: return "File URLs"
        }
    }
}

public struct PLSPlaylist: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var entries: [PLSEntry]
    public var currentEntryID: UUID?
    public var position: TimeInterval
    public var repeats: Bool
    public var skipUnavailable: Bool

    public init(id: UUID = UUID(), name: String, entries: [PLSEntry] = []) {
        self.id = id
        self.name = name
        self.entries = entries
        self.currentEntryID = nil
        self.position = 0
        self.repeats = false
        self.skipUnavailable = false
    }

    public func validate() throws {
        try PLSCodec.validateName(name)
        guard entries.count <= PLSCodec.maximumEntries else {
            throw PLSPlaylistError.invalid("A PLS playlist can contain up to \(PLSCodec.maximumEntries) entries")
        }
        guard Set(entries.map(\.id)).count == entries.count else {
            throw PLSPlaylistError.invalid("The PLS playlist contains duplicate entry identifiers")
        }
        for entry in entries {
            guard !entry.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  entry.location.count <= 4096,
                  entry.location.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw PLSPlaylistError.invalid("A PLS entry has an invalid file location")
            }
            if let baseDirectory = entry.baseDirectory {
                guard baseDirectory.hasPrefix("/"),
                      baseDirectory.rangeOfCharacter(from: .controlCharacters) == nil else {
                    throw PLSPlaylistError.invalid("A PLS entry has an invalid base folder")
                }
            }
            guard entry.title.count <= 500,
                  entry.title.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw PLSPlaylistError.invalid("PLS titles must be a single line of 500 characters or fewer")
            }
            guard entry.length >= -1, entry.length <= 10_000_000 else {
                throw PLSPlaylistError.invalid("PLS lengths must be -1 or a number of seconds up to 10000000")
            }
        }
        guard position.isFinite, position >= 0 else {
            throw PLSPlaylistError.invalid("The saved PLS listening position is invalid")
        }
        if let currentEntryID {
            guard entries.contains(where: { $0.id == currentEntryID }) else {
                throw PLSPlaylistError.invalid("The saved PLS entry no longer exists")
            }
        } else if position != 0 {
            throw PLSPlaylistError.invalid("A saved PLS position needs an entry")
        }
    }
}

public struct PLSPlaylistState: StudyPersistedState {
    public var playlists: [PLSPlaylist] = []
    public var selectedID: UUID? = nil
    public var exportStyle: PLSPathStyle = .relative

    public init() {}

    public var selected: PLSPlaylist? {
        playlists.first { $0.id == selectedID }
    }

    public func validate() throws {
        guard playlists.count <= 200 else {
            throw PLSPlaylistError.invalid("You can save up to 200 PLS playlists")
        }
        guard Set(playlists.map(\.id)).count == playlists.count else {
            throw PLSPlaylistError.invalid("Saved PLS playlists contain duplicate identifiers")
        }
        var names = Set<String>()
        for playlist in playlists {
            try playlist.validate()
            let key = playlist.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            guard names.insert(key).inserted else {
                throw PLSPlaylistError.invalid("A PLS playlist named \(playlist.name) already exists")
            }
        }
        if let selectedID, !playlists.contains(where: { $0.id == selectedID }) {
            throw PLSPlaylistError.invalid("The selected PLS playlist no longer exists")
        }
    }
}

public enum PLSCodec {
    public static let maximumBytes = 2_097_152
    public static let maximumEntries = 2000

    public static func validateName(_ name: String) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 200,
              name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw PLSPlaylistError.invalid("Enter a playlist name of 1 to 200 characters on one line")
        }
    }

    private struct Fields {
        var file: String?
        var title: String?
        var length: Int?
    }

    public static func parse(_ text: String, name: String) throws -> PLSPlaylist {
        guard text.utf8.count <= maximumBytes else {
            throw PLSPlaylistError.invalid("The PLS file is larger than 2 MB")
        }
        try validateName(name)
        var content = text
        if content.hasPrefix("\u{FEFF}") { content.removeFirst() }
        var foundHeader = false
        var fields: [Int: Fields] = [:]
        var declaredCount: Int?
        var versionSeen = false

        for (offset, raw) in content.components(separatedBy: .newlines).enumerated() {
            let number = offset + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix(";") || line.hasPrefix("#") { continue }
            if line.hasPrefix("[") {
                guard line.lowercased() == "[playlist]", !foundHeader else {
                    throw PLSPlaylistError.line(number, "Expected a single [playlist] section")
                }
                foundHeader = true
                continue
            }
            guard foundHeader else {
                throw PLSPlaylistError.line(number, "The file must begin with [playlist]")
            }
            guard let equals = line.firstIndex(of: "=") else {
                throw PLSPlaylistError.line(number, "Expected a key and a value separated by =")
            }
            let key = String(line[..<equals]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: equals)...]).trimmingCharacters(in: .whitespaces)

            if key == "numberofentries" {
                guard declaredCount == nil, let count = Int(value), (0...maximumEntries).contains(count) else {
                    throw PLSPlaylistError.line(number, "NumberOfEntries is invalid or repeated")
                }
                declaredCount = count
                continue
            }
            if key == "version" {
                guard !versionSeen, value == "1" || value == "2" else {
                    throw PLSPlaylistError.line(number, "Only PLS versions 1 and 2 are supported")
                }
                versionSeen = true
                continue
            }

            var matched = false
            for prefix in ["file", "title", "length"] where key.hasPrefix(prefix) {
                let suffix = String(key.dropFirst(prefix.count))
                guard !suffix.isEmpty, suffix.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                      let index = Int(suffix), (1...maximumEntries).contains(index) else {
                    throw PLSPlaylistError.line(number, "The entry number is invalid")
                }
                var entry = fields[index] ?? Fields()
                switch prefix {
                case "file":
                    guard entry.file == nil else {
                        throw PLSPlaylistError.line(number, "File\(index) appears more than once")
                    }
                    guard !value.isEmpty else {
                        throw PLSPlaylistError.line(number, "File\(index) is empty")
                    }
                    entry.file = value
                case "title":
                    guard entry.title == nil else {
                        throw PLSPlaylistError.line(number, "Title\(index) appears more than once")
                    }
                    entry.title = value
                default:
                    guard entry.length == nil, let length = Int(value), length >= -1, length <= 10_000_000 else {
                        throw PLSPlaylistError.line(number, "Length\(index) is invalid or repeated")
                    }
                    entry.length = length
                }
                fields[index] = entry
                matched = true
                break
            }
            if !matched {
                throw PLSPlaylistError.line(number, "Unsupported PLS field \(key)")
            }
        }

        guard foundHeader else {
            throw PLSPlaylistError.invalid("The file does not contain a [playlist] section")
        }
        let indexes = fields.keys.sorted()
        guard indexes == Array(1..<(indexes.count + 1)) else {
            throw PLSPlaylistError.invalid("PLS entry numbers must be consecutive, starting at 1")
        }
        if let declaredCount, declaredCount != indexes.count {
            throw PLSPlaylistError.invalid("NumberOfEntries says \(declaredCount), but the file contains \(indexes.count) entries")
        }
        var entries: [PLSEntry] = []
        for index in indexes {
            guard let field = fields[index], let file = field.file else {
                throw PLSPlaylistError.invalid("PLS entry \(index) is missing File\(index)")
            }
            let title: String
            if let supplied = field.title, !supplied.isEmpty {
                title = supplied
            } else {
                title = fallbackTitle(for: file)
            }
            entries.append(PLSEntry(location: file, title: title, length: field.length ?? -1))
        }
        let playlist = PLSPlaylist(name: name.trimmingCharacters(in: .whitespacesAndNewlines), entries: entries)
        try playlist.validate()
        return playlist
    }

    public static func fallbackTitle(for location: String) -> String {
        let normalized = location.replacingOccurrences(of: "\\", with: "/")
        let lower = normalized.lowercased()
        let name: String
        if lower.hasPrefix("file:") || lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            name = URL(string: normalized)?.deletingPathExtension().lastPathComponent ?? ""
        } else {
            name = ((normalized as NSString).lastPathComponent as NSString).deletingPathExtension
        }
        return name.isEmpty || name == "/" ? "Untitled" : String(name.prefix(500))
    }

    public static func match(_ entry: PLSEntry, library: [AudioTrack], baseDirectory: URL?) -> UUID? {
        let location = entry.location
        if entry.isRemote {
            let matches = library.filter { !$0.url.isFileURL && $0.url.absoluteString == location }
            return matches.count == 1 ? matches[0].id : nil
        }

        var path: String?
        var filename = ""
        if location.lowercased().hasPrefix("file:") {
            guard let url = URL(string: location), url.isFileURL else { return nil }
            if let host = url.host, !host.isEmpty, host.lowercased() != "localhost" { return nil }
            path = url.standardizedFileURL.path
            filename = url.lastPathComponent
        } else {
            let normalized = location.replacingOccurrences(of: "\\", with: "/")
            filename = (normalized as NSString).lastPathComponent
            if normalized.hasPrefix("/") {
                path = URL(fileURLWithPath: normalized).standardizedFileURL.path
            } else if let baseDirectory {
                path = baseDirectory.appendingPathComponent(normalized).standardizedFileURL.path
            }
        }
        if let path {
            let exact = library.filter { $0.url.isFileURL && $0.url.standardizedFileURL.path == path }
            if exact.count == 1 { return exact[0].id }
            if exact.count > 1 { return nil }
        }
        guard !filename.isEmpty else { return nil }
        let candidates = library.filter {
            $0.url.isFileURL && $0.url.lastPathComponent.lowercased() == filename.lowercased()
        }
        if candidates.count == 1 { return candidates[0].id }
        if candidates.count > 1 && entry.length >= 0 {
            let timed = candidates.filter { abs($0.duration - Double(entry.length)) <= 1 }
            if timed.count == 1 { return timed[0].id }
        }
        return nil
    }

    public static func resolve(_ playlist: PLSPlaylist, library: [AudioTrack], baseDirectory: URL?) -> PLSPlaylist {
        var result = playlist
        let available = Set(library.map(\.id))
        for index in result.entries.indices {
            if let id = result.entries[index].trackID, available.contains(id) { continue }
            var directory = baseDirectory
            if directory == nil, let saved = result.entries[index].baseDirectory {
                directory = URL(fileURLWithPath: saved, isDirectory: true)
            }
            result.entries[index].trackID = match(result.entries[index], library: library, baseDirectory: directory)
        }
        return result
    }

    public static func relativePath(from directory: URL, to file: URL) -> String {
        let base = directory.standardizedFileURL.pathComponents
        let target = file.standardizedFileURL.pathComponents
        var common = 0
        while common < base.count && common < target.count && base[common] == target[common] {
            common += 1
        }
        guard common > 0 else { return file.standardizedFileURL.path }
        let parts = Array(repeating: "..", count: base.count - common) + Array(target.dropFirst(common))
        return parts.isEmpty ? file.lastPathComponent : parts.joined(separator: "/")
    }

    public static func export(_ playlist: PLSPlaylist, library: [AudioTrack], directory: URL, style: PLSPathStyle) throws -> String {
        try playlist.validate()
        var lines = ["[playlist]"]
        for (offset, entry) in playlist.entries.enumerated() {
            let index = offset + 1
            var location = entry.location
            if let id = entry.trackID, let track = library.first(where: { $0.id == id }) {
                if track.url.isFileURL {
                    switch style {
                    case .relative:
                        location = relativePath(from: directory, to: track.url)
                    case .absolute:
                        location = track.url.standardizedFileURL.path
                    case .fileURL:
                        location = track.url.standardizedFileURL.absoluteString
                    }
                } else {
                    location = track.url.absoluteString
                }
            } else if let base = entry.baseDirectory {
                let normalized = entry.location.replacingOccurrences(of: "\\", with: "/")
                let file = URL(fileURLWithPath: base, isDirectory: true)
                    .appendingPathComponent(normalized).standardizedFileURL
                switch style {
                case .relative:
                    location = relativePath(from: directory, to: file)
                case .absolute:
                    location = file.path
                case .fileURL:
                    location = file.absoluteString
                }
            }
            guard location.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw PLSPlaylistError.invalid("An audio location contains unsupported characters")
            }
            lines.append("File\(index)=\(location)")
            lines.append("Title\(index)=\(entry.title)")
            lines.append("Length\(index)=\(entry.length)")
        }
        lines.append("NumberOfEntries=\(playlist.entries.count)")
        lines.append("Version=2")
        let result = lines.joined(separator: "\n") + "\n"
        _ = try parse(result, name: playlist.name)
        return result
    }
}
