import Foundation

public enum CueAlbumError: Error, Equatable, LocalizedError {
    case invalid(String)
    case line(Int, String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        case .line(let number, let message): return "CUE line \(number): \(message)"
        }
    }
}

public struct CueAlbumSource: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var reference: String
    public var trackID: UUID?

    public init(id: UUID = UUID(), reference: String, trackID: UUID? = nil) {
        self.id = id
        self.reference = reference
        self.trackID = trackID
    }
}

public struct CueAlbumEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var sourceID: UUID
    public var title: String
    public var performer: String
    public var start: TimeInterval

    public init(id: UUID = UUID(), sourceID: UUID, title: String, performer: String = "", start: TimeInterval) {
        self.id = id
        self.sourceID = sourceID
        self.title = title
        self.performer = performer
        self.start = start
    }
}

public struct CueAlbumCheckpoint: Codable, Equatable, Sendable {
    public var entryID: UUID
    public var position: TimeInterval

    public init(entryID: UUID, position: TimeInterval) {
        self.entryID = entryID
        self.position = position
    }
}

public enum CuePlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case continuous
    case single
    case repeatEntry
    case repeatAlbum

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .continuous: return "Play Through"
        case .single: return "Stop After Each Track"
        case .repeatEntry: return "Repeat Track"
        case .repeatAlbum: return "Repeat Album"
        }
    }
}

public struct CueAlbum: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var performer: String
    public var sources: [CueAlbumSource]
    public var entries: [CueAlbumEntry]
    public var checkpoint: CueAlbumCheckpoint?
    public var mode: CuePlaybackMode
    public var completedEntryIDs: [UUID]

    public init(id: UUID = UUID(), title: String, performer: String = "", sources: [CueAlbumSource], entries: [CueAlbumEntry]) {
        self.id = id
        self.title = title
        self.performer = performer
        self.sources = sources
        self.entries = entries
        self.checkpoint = nil
        self.mode = .continuous
        self.completedEntryIDs = []
    }

    public func source(for entry: CueAlbumEntry) -> CueAlbumSource? {
        sources.first { $0.id == entry.sourceID }
    }

    public func endTime(for entryID: UUID, library: [AudioTrack]) -> TimeInterval? {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return nil }
        let entry = entries[index]
        if let next = entries.dropFirst(index + 1).first(where: { $0.sourceID == entry.sourceID }) {
            return next.start
        }
        guard let trackID = source(for: entry)?.trackID,
              let track = library.first(where: { $0.id == trackID }) else { return nil }
        return track.duration
    }

    public func validate() throws {
        try CueSheet.validateText(title, label: "Album title", allowEmpty: false)
        try CueSheet.validateText(performer, label: "Album performer", allowEmpty: true)
        guard !sources.isEmpty, sources.count <= 99 else {
            throw CueAlbumError.invalid("A CUE album must contain between 1 and 99 audio files")
        }
        guard !entries.isEmpty, entries.count <= 99 else {
            throw CueAlbumError.invalid("A CUE album must contain between 1 and 99 tracks")
        }
        guard Set(sources.map(\.id)).count == sources.count,
              Set(entries.map(\.id)).count == entries.count else {
            throw CueAlbumError.invalid("The CUE album contains duplicate identifiers")
        }
        for source in sources {
            try CueSheet.validateText(source.reference, label: "Audio file", allowEmpty: false, limit: 4096)
        }
        var previous: [UUID: TimeInterval] = [:]
        var closed = Set<UUID>()
        var currentSource: UUID?
        for entry in entries {
            guard sources.contains(where: { $0.id == entry.sourceID }) else {
                throw CueAlbumError.invalid("A CUE track refers to an unknown audio file")
            }
            if currentSource != entry.sourceID {
                if let currentSource { closed.insert(currentSource) }
                guard !closed.contains(entry.sourceID) else {
                    throw CueAlbumError.invalid("Tracks for the same audio file must stay together")
                }
                currentSource = entry.sourceID
            }
            try CueSheet.validateText(entry.title, label: "Track title", allowEmpty: false)
            try CueSheet.validateText(entry.performer, label: "Track performer", allowEmpty: true)
            guard entry.start.isFinite, entry.start >= 0, entry.start <= 604_800 else {
                throw CueAlbumError.invalid("A CUE track has an invalid start time")
            }
            if let last = previous[entry.sourceID], entry.start <= last {
                throw CueAlbumError.invalid("CUE tracks must start in increasing time order")
            }
            previous[entry.sourceID] = entry.start
        }
        guard sources.allSatisfy({ previous[$0.id] != nil }) else {
            throw CueAlbumError.invalid("Every audio file in a CUE album needs at least one track")
        }
        if let checkpoint {
            guard let entry = entries.first(where: { $0.id == checkpoint.entryID }),
                  checkpoint.position.isFinite, checkpoint.position >= entry.start else {
                throw CueAlbumError.invalid("The saved CUE listening position is invalid")
            }
            if let index = entries.firstIndex(where: { $0.id == entry.id }),
               let next = entries.dropFirst(index + 1).first(where: { $0.sourceID == entry.sourceID }),
               checkpoint.position > next.start {
                throw CueAlbumError.invalid("The saved CUE listening position is outside its track")
            }
        }
        let ids = Set(entries.map(\.id))
        guard Set(completedEntryIDs).count == completedEntryIDs.count,
              completedEntryIDs.allSatisfy({ ids.contains($0) }) else {
            throw CueAlbumError.invalid("The CUE album contains invalid completion records")
        }
    }
}

public struct CueAlbumState: StudyPersistedState {
    public var albums: [CueAlbum] = []
    public var selectedID: UUID? = nil

    public init() {}

    public var selected: CueAlbum? {
        albums.first { $0.id == selectedID }
    }

    public func validate() throws {
        guard albums.count <= 200 else {
            throw CueAlbumError.invalid("You can save up to 200 CUE albums")
        }
        guard Set(albums.map(\.id)).count == albums.count else {
            throw CueAlbumError.invalid("Saved CUE albums contain duplicate identifiers")
        }
        for album in albums { try album.validate() }
        if let selectedID, !albums.contains(where: { $0.id == selectedID }) {
            throw CueAlbumError.invalid("The selected CUE album no longer exists")
        }
    }
}

public enum CueSheet {
    public static let maximumBytes = 1_048_576

    public static func validateText(_ value: String, label: String, allowEmpty: Bool, limit: Int = 300) throws {
        if !allowEmpty && value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw CueAlbumError.invalid("\(label) cannot be empty")
        }
        guard value.count <= limit else {
            throw CueAlbumError.invalid("\(label) must be \(limit) characters or fewer")
        }
        guard value.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw CueAlbumError.invalid("\(label) cannot contain line breaks or control characters")
        }
    }

    public static func parseTime(_ value: String) throws -> TimeInterval {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) }),
              parts[0].count <= 5,
              let minutes = Int(parts[0]),
              let seconds = Int(parts[1]),
              let frames = Int(parts[2]),
              parts[1].count == 2, parts[2].count == 2,
              seconds < 60, frames < 75 else {
            throw CueAlbumError.invalid("Use a CUE time in MM:SS:FF format, with frames from 00 to 74")
        }
        let time = Double(minutes * 60 + seconds) + Double(frames) / 75
        guard time <= 604_800 else {
            throw CueAlbumError.invalid("The CUE time is too large")
        }
        return time
    }

    public static func formatTime(_ time: TimeInterval) -> String {
        let safe = time.isFinite ? min(max(0, time), 604_800) : 0
        let total = Int((safe * 75).rounded())
        let minutes = total / (60 * 75)
        let seconds = (total / 75) % 60
        let frames = total % 75
        return String(format: "%02d:%02d:%02d", minutes, seconds, frames)
    }

    private static func splitCommand(_ line: String) -> (String, String) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let index = trimmed.firstIndex(where: { $0 == " " || $0 == "\t" }) else {
            return (trimmed.uppercased(), "")
        }
        return (
            String(trimmed[..<index]).uppercased(),
            String(trimmed[index...]).trimmingCharacters(in: .whitespaces)
        )
    }

    private static func textValue(_ value: String, line: Int) throws -> String {
        guard !value.isEmpty else { throw CueAlbumError.line(line, "A value is missing") }
        if value.hasPrefix("\"") {
            guard value.count >= 2, value.hasSuffix("\"") else {
                throw CueAlbumError.line(line, "The quoted value is not closed")
            }
            let inner = String(value.dropFirst().dropLast())
            guard !inner.contains("\"") else {
                throw CueAlbumError.line(line, "The quoted value contains an unexpected quote")
            }
            return inner
        }
        guard !value.contains("\"") else {
            throw CueAlbumError.line(line, "The value contains an unexpected quote")
        }
        return value
    }

    private static func fileValue(_ value: String, line: Int) throws -> String {
        let supported: Set<String> = ["WAVE", "MP3", "AIFF", "FLAC", "BINARY"]
        if value.hasPrefix("\"") {
            let rest = value.dropFirst()
            guard let close = rest.firstIndex(of: "\"") else {
                throw CueAlbumError.line(line, "The audio file name is not closed")
            }
            let name = String(rest[..<close])
            let type = String(rest[rest.index(after: close)...]).trimmingCharacters(in: .whitespaces).uppercased()
            guard !name.isEmpty, supported.contains(type) else {
                throw CueAlbumError.line(line, "Specify an audio file and a supported file type")
            }
            return name
        }
        let parts = value.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard parts.count == 2, supported.contains(String(parts[1]).uppercased()) else {
            throw CueAlbumError.line(line, "Specify an audio file and a supported file type")
        }
        return String(parts[0])
    }

    public static func parse(_ text: String, fallbackTitle: String = "Imported CUE Album") throws -> CueAlbum {
        guard text.utf8.count <= maximumBytes else {
            throw CueAlbumError.invalid("The CUE sheet is larger than 1 MB")
        }
        var content = text
        if content.hasPrefix("\u{FEFF}") { content.removeFirst() }
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var title: String?
        var performer = ""
        var sources: [CueAlbumSource] = []
        var entries: [CueAlbumEntry] = []
        var pending: CueAlbumEntry?
        var pendingLine = 0
        var hasStart = false
        var pregap: TimeInterval?

        func finishPending() throws {
            guard let current = pending else { return }
            guard hasStart else {
                throw CueAlbumError.line(pendingLine, "The track is missing INDEX 01")
            }
            entries.append(current)
        }

        for (offset, raw) in normalized.components(separatedBy: "\n").enumerated() {
            let number = offset + 1
            let (command, value) = splitCommand(raw)
            if command.isEmpty { continue }
            switch command {
            case "FILE":
                try finishPending()
                pending = nil
                hasStart = false
                pregap = nil
                let reference = try fileValue(value, line: number)
                sources.append(CueAlbumSource(reference: reference))
            case "TRACK":
                try finishPending()
                guard let source = sources.last else {
                    throw CueAlbumError.line(number, "TRACK must follow a FILE")
                }
                let parts = value.split(whereSeparator: { $0 == " " || $0 == "\t" })
                guard parts.count == 2, let trackNumber = Int(parts[0]),
                      trackNumber == entries.count + 1, trackNumber <= 99 else {
                    throw CueAlbumError.line(number, "Track numbers must be consecutive, starting at 01")
                }
                guard parts[1].uppercased() == "AUDIO" else {
                    throw CueAlbumError.line(number, "Only audio tracks can be imported")
                }
                pending = CueAlbumEntry(sourceID: source.id, title: "Track \(trackNumber)", start: 0)
                pendingLine = number
                hasStart = false
                pregap = nil
            case "TITLE":
                let parsed = try textValue(value, line: number).trimmingCharacters(in: .whitespaces)
                if pending != nil {
                    pending?.title = parsed
                } else if sources.isEmpty {
                    title = parsed
                } else {
                    throw CueAlbumError.line(number, "TITLE must belong to the album or a track")
                }
            case "PERFORMER":
                let parsed = try textValue(value, line: number).trimmingCharacters(in: .whitespaces)
                if pending != nil {
                    pending?.performer = parsed
                } else if sources.isEmpty {
                    performer = parsed
                } else {
                    throw CueAlbumError.line(number, "PERFORMER must belong to the album or a track")
                }
            case "INDEX":
                guard pending != nil else {
                    throw CueAlbumError.line(number, "INDEX must follow a TRACK")
                }
                let parts = value.split(whereSeparator: { $0 == " " || $0 == "\t" })
                guard parts.count == 2, let index = Int(parts[0]), (0...99).contains(index) else {
                    throw CueAlbumError.line(number, "INDEX needs a number and a time")
                }
                let time: TimeInterval
                do {
                    time = try parseTime(String(parts[1]))
                } catch {
                    throw CueAlbumError.line(number, error.localizedDescription)
                }
                if index == 0 {
                    guard pregap == nil, !hasStart else {
                        throw CueAlbumError.line(number, "INDEX 00 must appear once before INDEX 01")
                    }
                    pregap = time
                } else if index == 1 {
                    guard !hasStart else {
                        throw CueAlbumError.line(number, "The track has more than one INDEX 01")
                    }
                    if let pregap, pregap > time {
                        throw CueAlbumError.line(number, "INDEX 00 cannot be after INDEX 01")
                    }
                    pending?.start = time
                    hasStart = true
                } else {
                    guard hasStart, let start = pending?.start, time >= start else {
                        throw CueAlbumError.line(number, "Additional indexes must follow INDEX 01")
                    }
                }
            case "REM", "CATALOG", "ISRC", "FLAGS", "SONGWRITER", "CDTEXTFILE", "PREGAP", "POSTGAP":
                continue
            default:
                throw CueAlbumError.line(number, "Unsupported CUE command \(command)")
            }
        }
        try finishPending()
        let album = CueAlbum(
            title: (title?.isEmpty == false ? title : nil) ?? fallbackTitle,
            performer: performer,
            sources: sources,
            entries: entries
        )
        try album.validate()
        return album
    }

    public static func resolve(_ album: CueAlbum, library: [AudioTrack], baseDirectory: URL?) -> CueAlbum {
        var result = album
        for index in result.sources.indices {
            let reference = result.sources[index].reference
            let normalized = reference.replacingOccurrences(of: "\\", with: "/")
            var exact: [AudioTrack] = []
            if normalized.hasPrefix("/") {
                let path = URL(fileURLWithPath: normalized).standardizedFileURL.path
                exact = library.filter { $0.url.isFileURL && $0.url.standardizedFileURL.path == path }
            } else if let baseDirectory {
                let path = baseDirectory.appendingPathComponent(normalized).standardizedFileURL.path
                exact = library.filter { $0.url.isFileURL && $0.url.standardizedFileURL.path == path }
            }
            if exact.count == 1 {
                result.sources[index].trackID = exact[0].id
                continue
            }
            if exact.count > 1 {
                result.sources[index].trackID = nil
                continue
            }
            let filename = (normalized as NSString).lastPathComponent.lowercased()
            let matches = library.filter { $0.url.isFileURL && $0.url.lastPathComponent.lowercased() == filename }
            result.sources[index].trackID = matches.count == 1 ? matches[0].id : nil
        }
        return result
    }

    public static func problems(in album: CueAlbum, library: [AudioTrack]) -> [String] {
        var result: [String] = []
        for source in album.sources {
            guard let id = source.trackID, let track = library.first(where: { $0.id == id }) else {
                result.append("Choose an audio file for \(source.reference)")
                continue
            }
            for entry in album.entries where entry.sourceID == source.id {
                if track.duration <= 0 {
                    result.append("\(track.title) has no known duration")
                    break
                }
                if entry.start >= track.duration {
                    result.append("\(entry.title) starts at or after the end of \(track.title)")
                }
            }
        }
        return result
    }

    private static func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\"", with: "'") + "\""
    }

    private static func fileType(_ reference: String) -> String {
        switch (reference as NSString).pathExtension.lowercased() {
        case "mp3": return "MP3"
        case "aiff", "aif": return "AIFF"
        case "flac": return "FLAC"
        default: return "WAVE"
        }
    }

    public static func export(_ album: CueAlbum, library: [AudioTrack], relativeTo directory: URL? = nil) throws -> String {
        try album.validate()
        var lines = ["TITLE \(quoted(album.title))"]
        if !album.performer.isEmpty {
            lines.append("PERFORMER \(quoted(album.performer))")
        }
        var lastSource: UUID?
        for (index, entry) in album.entries.enumerated() {
            guard let source = album.source(for: entry) else {
                throw CueAlbumError.invalid("A CUE track refers to an unknown audio file")
            }
            if lastSource != source.id {
                var reference = source.reference
                if let id = source.trackID, let track = library.first(where: { $0.id == id }), track.url.isFileURL {
                    reference = track.url.standardizedFileURL.path
                    if let directory {
                        let base = directory.standardizedFileURL.path
                        let prefix = base == "/" ? "/" : base + "/"
                        if reference.hasPrefix(prefix) {
                            reference = String(reference.dropFirst(prefix.count))
                        }
                    }
                }
                try validateText(reference, label: "Audio file", allowEmpty: false, limit: 4096)
                guard !reference.contains("\"") else {
                    throw CueAlbumError.invalid("The audio file name contains a quote and cannot be exported as CUE")
                }
                lines.append("FILE \(quoted(reference)) \(fileType(reference))")
                lastSource = source.id
            }
            lines.append(String(format: "  TRACK %02d AUDIO", index + 1))
            lines.append("    TITLE \(quoted(entry.title))")
            if !entry.performer.isEmpty {
                lines.append("    PERFORMER \(quoted(entry.performer))")
            }
            lines.append("    INDEX 01 \(formatTime(entry.start))")
        }
        let result = lines.joined(separator: "\n") + "\n"
        _ = try parse(result)
        return result
    }

    public static func create(from track: AudioTrack, chapters: [Chapter]) throws -> CueAlbum {
        guard track.duration > 0 else {
            throw CueAlbumError.invalid("The selected audio has no known duration")
        }
        let source = CueAlbumSource(reference: track.url.isFileURL ? track.url.path : track.url.absoluteString, trackID: track.id)
        var entries: [CueAlbumEntry] = []
        let ordered = ChapterIndex.chapters(chapters, for: track.id)
        for chapter in ordered {
            guard chapter.startTime.isFinite, chapter.startTime >= 0, chapter.startTime < track.duration else {
                throw CueAlbumError.invalid("Chapter \(chapter.title) is outside the audio")
            }
            let time = try parseTime(formatTime(chapter.startTime))
            guard time < track.duration else {
                throw CueAlbumError.invalid("Chapter \(chapter.title) is too close to the end of the audio")
            }
            if let last = entries.last, time <= last.start {
                throw CueAlbumError.invalid("Two chapters are too close together to export as CUE tracks")
            }
            entries.append(CueAlbumEntry(sourceID: source.id, title: chapter.title, performer: track.artist ?? "", start: time))
        }
        if entries.isEmpty {
            entries.append(CueAlbumEntry(sourceID: source.id, title: track.title, performer: track.artist ?? "", start: 0))
        }
        let album = CueAlbum(title: track.title, performer: track.artist ?? "", sources: [source], entries: entries)
        try album.validate()
        return album
    }
}
