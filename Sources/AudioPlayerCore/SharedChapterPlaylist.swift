import Foundation

public struct ChapterPlaylistShareOptions: Equatable, Sendable {
    public var excludedEntryIDs: Set<UUID> = []
    public var includePlaybackRates = true
    public var includeListeningPosition = false
    public var message = ""

    public init() {}
}

public struct SharedChapterEpisode: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var originalTitle: String
    public var artist: String
    public var album: String
    public var fileName: String
    public var duration: TimeInterval
}

public struct SharedChapter: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var episode: Int
    public var title: String
    public var originalChapterTitle: String
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var chapterStart: TimeInterval
    public var chapterEnd: TimeInterval
    public var playbackRate: Float?
}

public struct SharedChapterCheckpoint: Codable, Equatable, Sendable {
    public var chapter: Int
    public var position: TimeInterval

    public init(chapter: Int, position: TimeInterval) {
        self.chapter = chapter
        self.position = position
    }
}

public struct SharedChapterPlaylist: Codable, Equatable, Sendable {
    public static let formatName = "audio-player-chapter-playlist"
    public static let currentVersion = 1
    public static let maximumBytes = 2_000_000
    public static let beginMarker = "--- BEGIN SHARED CHAPTER PLAYLIST ---"
    public static let endMarker = "--- END SHARED CHAPTER PLAYLIST ---"

    public var format = SharedChapterPlaylist.formatName
    public var version = SharedChapterPlaylist.currentVersion
    public var name: String
    public var message: String
    public var repeats: Bool
    public var pausesBetweenChapters: Bool
    public var episodes: [SharedChapterEpisode] = []
    public var chapters: [SharedChapter] = []
    public var checkpoint: SharedChapterCheckpoint?

    public init(
        playlist: ChapterPlaylist,
        options: ChapterPlaylistShareOptions = ChapterPlaylistShareOptions(),
        tracks: [UUID: AudioTrack] = [:],
        originalChapterTitles: [UUID: String] = [:]
    ) throws {
        name = playlist.name.trimmingCharacters(in: .whitespacesAndNewlines)
        message = options.message.trimmingCharacters(in: .whitespacesAndNewlines)
        repeats = playlist.repeats
        pausesBetweenChapters = playlist.pausesBetweenChapters
        var episodeIndices: [UUID: Int] = [:]
        var chapterIndices: [UUID: Int] = [:]
        for entry in playlist.entries where !options.excludedEntryIDs.contains(entry.id) {
            let episodeIndex: Int
            if let existing = episodeIndices[entry.trackID] {
                episodeIndex = existing
            } else {
                episodeIndex = episodes.count
                episodeIndices[entry.trackID] = episodeIndex
                let track = tracks[entry.trackID]
                episodes.append(SharedChapterEpisode(
                    id: episodeIndex,
                    title: entry.episodeTitle,
                    originalTitle: track?.title ?? entry.episodeTitle,
                    artist: track?.artist ?? "",
                    album: track?.album ?? "",
                    fileName: track?.url.lastPathComponent ?? "",
                    duration: track?.duration ?? 0
                ))
            }
            chapterIndices[entry.id] = chapters.count
            chapters.append(SharedChapter(
                id: chapters.count,
                episode: episodeIndex,
                title: entry.title,
                originalChapterTitle: originalChapterTitles[entry.id] ?? entry.title,
                startTime: entry.startTime,
                endTime: entry.endTime,
                chapterStart: entry.chapterStart,
                chapterEnd: entry.chapterEnd,
                playbackRate: options.includePlaybackRates ? entry.playbackRate : nil
            ))
        }
        if options.includeListeningPosition, let saved = playlist.checkpoint,
           let start = playlist.entries.firstIndex(where: { $0.id == saved.entryID }) {
            for entry in playlist.entries[start...] {
                if let index = chapterIndices[entry.id] {
                    let position = entry.id == saved.entryID && entry.contains(saved.position)
                        ? saved.position : entry.startTime
                    checkpoint = SharedChapterCheckpoint(chapter: index, position: position)
                    break
                }
            }
        }
        try validate()
    }

    public func validate() throws {
        guard format == Self.formatName else {
            throw ChapterPlaylistError.invalid("This is not a shared chapter playlist")
        }
        guard version == Self.currentVersion else {
            throw ChapterPlaylistError.invalid("This shared chapter playlist uses an unsupported version")
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120 else {
            throw ChapterPlaylistError.invalid("The shared playlist needs a name of 1 to 120 characters")
        }
        guard message.count <= 2000 else {
            throw ChapterPlaylistError.invalid("Use a message of 2000 characters or fewer")
        }
        guard !chapters.isEmpty else {
            throw ChapterPlaylistError.invalid("Choose at least one chapter to share or import")
        }
        guard chapters.count <= 1000, episodes.count <= 1000 else {
            throw ChapterPlaylistError.invalid("A shared chapter playlist can contain up to 1000 chapters")
        }
        for (index, episode) in episodes.enumerated() {
            guard episode.id == index,
                  episode.duration.isFinite, episode.duration >= 0, episode.duration <= 10_000_000,
                  [episode.title, episode.originalTitle, episode.artist, episode.album, episode.fileName]
                    .allSatisfy({ $0.count <= 2000 }),
                  !episode.fileName.contains("/"), !episode.fileName.contains("\\") else {
                throw ChapterPlaylistError.invalid("The shared playlist contains invalid episode information")
            }
        }
        for (index, chapter) in chapters.enumerated() {
            let times = [chapter.startTime, chapter.endTime, chapter.chapterStart, chapter.chapterEnd]
            guard chapter.id == index, episodes.indices.contains(chapter.episode),
                  times.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 10_000_000 }),
                  chapter.startTime >= chapter.chapterStart,
                  chapter.endTime <= chapter.chapterEnd,
                  chapter.endTime - chapter.startTime >= ChapterPlaylistEntry.minimumLength,
                  !chapter.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  chapter.title.count <= 2000, chapter.originalChapterTitle.count <= 2000 else {
                throw ChapterPlaylistError.invalid("The shared playlist contains an invalid chapter")
            }
            if let rate = chapter.playbackRate {
                guard rate.isFinite, rate >= PlaybackRate.minimum, rate <= PlaybackRate.maximum else {
                    throw ChapterPlaylistError.invalid("The shared playlist contains an invalid playback speed")
                }
            }
        }
        if let checkpoint {
            guard chapters.indices.contains(checkpoint.chapter), checkpoint.position.isFinite else {
                throw ChapterPlaylistError.invalid("The shared listening position is invalid")
            }
            let chapter = chapters[checkpoint.chapter]
            guard checkpoint.position >= chapter.startTime, checkpoint.position < chapter.endTime else {
                throw ChapterPlaylistError.invalid("The shared listening position is outside its chapter")
            }
        }
    }

    public func encodedText() throws -> String {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        var lines = [Self.singleLine(name)]
        if !message.isEmpty {
            lines.append(Self.singleLine(message))
        }
        lines.append("")
        for chapter in chapters {
            let episode = episodes[chapter.episode]
            lines.append("\(chapter.id + 1). \(Self.singleLine(chapter.title)) (\(Self.singleLine(episode.title)), \(Self.timestamp(chapter.startTime)) to \(Self.timestamp(chapter.endTime)))")
        }
        lines.append("")
        lines.append(Self.beginMarker)
        lines.append(String(decoding: data, as: UTF8.self))
        lines.append(Self.endMarker)
        let text = lines.joined(separator: "\n") + "\n"
        guard text.utf8.count <= Self.maximumBytes else {
            throw ChapterPlaylistError.invalid("This shared chapter playlist is too large")
        }
        return text
    }

    public static func decode(_ text: String) throws -> SharedChapterPlaylist {
        guard text.utf8.count <= maximumBytes else {
            throw ChapterPlaylistError.invalid("This shared chapter playlist is too large")
        }
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("\u{FEFF}") {
            cleaned.removeFirst()
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !cleaned.isEmpty else {
            throw ChapterPlaylistError.invalid("Open a shared playlist file or paste a shared playlist")
        }
        let payload: String
        if cleaned.hasPrefix("{") {
            payload = cleaned
        } else {
            let lines = cleaned.replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: "\n")
            let begins = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespaces) == beginMarker }
            let ends = lines.indices.filter { lines[$0].trimmingCharacters(in: .whitespaces) == endMarker }
            guard begins.count == 1, ends.count == 1,
                  let begin = begins.first, let end = ends.first, begin < end else {
                throw ChapterPlaylistError.invalid("Paste one complete shared chapter playlist")
            }
            payload = lines[(begin + 1)..<end].joined(separator: "\n")
        }
        let result: SharedChapterPlaylist
        do {
            result = try JSONDecoder().decode(SharedChapterPlaylist.self, from: Data(payload.utf8))
        } catch {
            throw ChapterPlaylistError.invalid("The shared chapter playlist is damaged or incomplete")
        }
        try result.validate()
        return result
    }

    public func write(to url: URL) throws {
        let text = try encodedText()
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    public static func read(from url: URL) throws -> SharedChapterPlaylist {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else {
            throw ChapterPlaylistError.invalid("Choose a shared chapter playlist file")
        }
        if let size = values.fileSize, size > maximumBytes {
            throw ChapterPlaylistError.invalid("This shared chapter playlist is too large")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count <= maximumBytes else {
            throw ChapterPlaylistError.invalid("This shared chapter playlist is too large")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ChapterPlaylistError.invalid("The shared chapter playlist file is not readable text")
        }
        return try decode(text)
    }

    public static func timestamp(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0, time <= 20_000_000 else { return "0:00" }
        let seconds = Int(time)
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let rest = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }

    private static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
    }
}
