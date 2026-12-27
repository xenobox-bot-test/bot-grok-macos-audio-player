import Foundation

public enum ChapterPlaylistError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public struct ChapterPlaylistCandidate: Identifiable, Equatable, Sendable {
    public let chapter: Chapter
    public let episodeTitle: String
    public let artist: String
    public let endTime: TimeInterval?

    public init(chapter: Chapter, episodeTitle: String, artist: String, endTime: TimeInterval?) {
        self.chapter = chapter
        self.episodeTitle = episodeTitle
        self.artist = artist
        self.endTime = endTime
    }

    public var id: ChapterPlaylistCandidateID {
        ChapterPlaylistCandidateID(trackID: chapter.trackID, chapterID: chapter.id)
    }

    public var isPlayable: Bool {
        guard let endTime else { return false }
        return endTime - chapter.startTime >= ChapterPlaylistEntry.minimumLength
    }

    public func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return words.allSatisfy { word in
            chapter.title.localizedCaseInsensitiveContains(word)
                || episodeTitle.localizedCaseInsensitiveContains(word)
                || artist.localizedCaseInsensitiveContains(word)
        }
    }

    public func makeEntry() -> ChapterPlaylistEntry? {
        guard isPlayable, let endTime else { return nil }
        return ChapterPlaylistEntry(
            trackID: chapter.trackID,
            chapterID: chapter.id,
            title: chapter.title,
            episodeTitle: episodeTitle,
            startTime: chapter.startTime,
            endTime: endTime
        )
    }
}

public struct ChapterPlaylistCandidateID: Hashable, Sendable {
    public let trackID: UUID
    public let chapterID: UUID

    public init(trackID: UUID, chapterID: UUID) {
        self.trackID = trackID
        self.chapterID = chapterID
    }
}

public struct ChapterPlaylistEntry: Identifiable, Codable, Equatable, Sendable {
    public static let minimumLength: TimeInterval = 0.5

    public let id: UUID
    public let trackID: UUID
    public var chapterID: UUID
    public var title: String
    public var episodeTitle: String
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var chapterStart: TimeInterval
    public var chapterEnd: TimeInterval
    public var playbackRate: Float?

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        chapterID: UUID,
        title: String,
        episodeTitle: String,
        startTime: TimeInterval,
        endTime: TimeInterval
    ) {
        self.id = id
        self.trackID = trackID
        self.chapterID = chapterID
        self.title = title
        self.episodeTitle = episodeTitle
        self.startTime = startTime
        self.endTime = endTime
        self.chapterStart = startTime
        self.chapterEnd = endTime
        self.playbackRate = nil
    }

    public var duration: TimeInterval { max(0, endTime - startTime) }
    public var isTrimmed: Bool { startTime != chapterStart || endTime != chapterEnd }

    public func listeningDuration(defaultRate: Float) -> TimeInterval {
        let rate = playbackRate ?? defaultRate
        return duration / Double(rate.isFinite && rate > 0 ? rate : 1)
    }

    public func contains(_ time: TimeInterval) -> Bool {
        time.isFinite && time >= startTime && time < endTime
    }

    public func duplicate() -> ChapterPlaylistEntry {
        var copy = ChapterPlaylistEntry(
            trackID: trackID,
            chapterID: chapterID,
            title: title,
            episodeTitle: episodeTitle,
            startTime: chapterStart,
            endTime: chapterEnd
        )
        copy.startTime = startTime
        copy.endTime = endTime
        copy.playbackRate = playbackRate
        return copy
    }

    public mutating func trim(start: TimeInterval, end: TimeInterval) throws {
        guard start.isFinite, end.isFinite,
              start >= chapterStart, end <= chapterEnd,
              end - start >= Self.minimumLength else {
            throw ChapterPlaylistError.invalid("Choose a range inside this chapter that is at least half a second long")
        }
        startTime = start
        endTime = end
    }

    public mutating func resetTrim() {
        startTime = chapterStart
        endTime = chapterEnd
    }

    public func unavailableReason(track: AudioTrack?) -> String? {
        guard let track, track.id == trackID else {
            return "Episode is no longer in the library or queue"
        }
        if track.duration > 0 && startTime >= track.duration {
            return "This chapter starts beyond the end of the episode"
        }
        return nil
    }

    public func differs(from candidate: ChapterPlaylistCandidate?) -> Bool {
        guard let candidate, let end = candidate.endTime else { return true }
        return candidate.chapter.id != chapterID
            || candidate.chapter.title != title
            || abs(candidate.chapter.startTime - chapterStart) > 0.01
            || abs(end - chapterEnd) > 0.01
    }

    public func updated(from candidate: ChapterPlaylistCandidate) -> ChapterPlaylistEntry? {
        guard candidate.chapter.trackID == trackID, var result = candidate.makeEntry() else { return nil }
        var replacement = ChapterPlaylistEntry(
            id: id,
            trackID: trackID,
            chapterID: result.chapterID,
            title: result.title,
            episodeTitle: result.episodeTitle,
            startTime: result.startTime,
            endTime: result.endTime
        )
        replacement.playbackRate = playbackRate
        result = replacement
        return result
    }
}

public struct ChapterPlaylistCheckpoint: Codable, Equatable, Sendable {
    public var entryID: UUID
    public var position: TimeInterval

    public init(entryID: UUID, position: TimeInterval) {
        self.entryID = entryID
        self.position = position
    }
}

public struct ChapterPlaylist: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var entries: [ChapterPlaylistEntry] = []
    public var repeats = false
    public var pausesBetweenChapters = false
    public var timedBreakSeconds: TimeInterval? = nil
    public var checkpoint: ChapterPlaylistCheckpoint?

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }

    public var totalDuration: TimeInterval {
        entries.reduce(0) { $0 + $1.duration }
    }

    public var episodeCount: Int {
        Set(entries.map { $0.trackID }).count
    }

    public func listeningDuration(defaultRate: Float) -> TimeInterval {
        entries.reduce(0) { $0 + $1.listeningDuration(defaultRate: defaultRate) }
    }

    public func remainingListeningDuration(defaultRate: Float) -> TimeInterval {
        guard let checkpoint,
              let index = entries.firstIndex(where: { $0.id == checkpoint.entryID }) else {
            return listeningDuration(defaultRate: defaultRate)
        }
        let current = entries[index]
        let rate = current.playbackRate ?? defaultRate
        let divisor = Double(rate.isFinite && rate > 0 ? rate : 1)
        let left = max(0, current.endTime - max(current.startTime, checkpoint.position)) / divisor
        return entries.dropFirst(index + 1).reduce(left) {
            $0 + $1.listeningDuration(defaultRate: defaultRate)
        }
    }

    @discardableResult
    public mutating func add(_ candidates: [ChapterPlaylistCandidate]) -> Int {
        var added = 0
        for candidate in candidates {
            guard let entry = candidate.makeEntry() else { continue }
            let exists = entries.contains {
                $0.trackID == entry.trackID
                    && ($0.chapterID == entry.chapterID || abs($0.chapterStart - entry.chapterStart) < 0.01)
            }
            if !exists {
                entries.append(entry)
                added += 1
            }
        }
        return added
    }

    public mutating func move(entryID: UUID, to destination: Int) throws {
        guard let source = entries.firstIndex(where: { $0.id == entryID }),
              entries.indices.contains(destination) else {
            throw ChapterPlaylistError.invalid("This chapter cannot be moved there")
        }
        guard source != destination else { return }
        let entry = entries.remove(at: source)
        entries.insert(entry, at: destination)
    }

    public mutating func remove(entryID: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        entries.remove(at: index)
        if checkpoint?.entryID == entryID {
            if entries.indices.contains(index) {
                checkpoint = ChapterPlaylistCheckpoint(entryID: entries[index].id, position: entries[index].startTime)
            } else {
                checkpoint = nil
            }
        }
    }

    public mutating func normalizeCheckpoint() {
        guard let checkpoint else { return }
        guard let entry = entries.first(where: { $0.id == checkpoint.entryID }) else {
            self.checkpoint = nil
            return
        }
        if !entry.contains(checkpoint.position) {
            self.checkpoint = ChapterPlaylistCheckpoint(entryID: entry.id, position: entry.startTime)
        }
    }

    public func nextIndex(after index: Int, wrapping: Bool) -> Int? {
        guard !entries.isEmpty, index >= 0 else { return nil }
        if index + 1 < entries.count { return index + 1 }
        return wrapping ? 0 : nil
    }
}

public struct ChapterPlaylistState: StudyPersistedState {
    public var playlists: [ChapterPlaylist] = []
    public var selectedID: UUID?
    public var pendingImports: [PendingChapterPlaylistImport]? = nil

    public init() {}

    public var selected: ChapterPlaylist? {
        if let selectedID, let match = playlists.first(where: { $0.id == selectedID }) {
            return match
        }
        return playlists.first
    }

    public func validate() throws {
        var pendingIDs = Set<UUID>()
        for pending in pendingImports ?? [] {
            guard pendingIDs.insert(pending.id).inserted else {
                throw ChapterPlaylistError.invalid("The saved pending chapter imports contain duplicates")
            }
            try pending.validate()
        }
        var playlistIDs = Set<UUID>()
        var names = Set<String>()
        for playlist in playlists {
            let name = playlist.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard playlistIDs.insert(playlist.id).inserted,
                  !name.isEmpty,
                  names.insert(name.lowercased()).inserted else {
                throw ChapterPlaylistError.invalid("Each chapter playlist needs a unique name")
            }
            var entryIDs = Set<UUID>()
            for entry in playlist.entries {
                guard entryIDs.insert(entry.id).inserted,
                      entry.chapterStart.isFinite, entry.chapterEnd.isFinite,
                      entry.startTime.isFinite, entry.endTime.isFinite,
                      entry.chapterStart >= 0,
                      entry.startTime >= entry.chapterStart,
                      entry.endTime <= entry.chapterEnd,
                      entry.endTime - entry.startTime >= ChapterPlaylistEntry.minimumLength,
                      !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw ChapterPlaylistError.invalid("A chapter in this playlist has an invalid time range or title")
                }
                if let rate = entry.playbackRate {
                    guard rate.isFinite, rate >= PlaybackRate.minimum, rate <= PlaybackRate.maximum else {
                        throw ChapterPlaylistError.invalid("Choose a playback speed between 0.5x and 2x")
                    }
                }
            }
            if let pause = playlist.timedBreakSeconds {
                guard pause.isFinite, pause >= 0, pause <= 300 else {
                    throw ChapterPlaylistError.invalid("Choose a break between 0 and 300 seconds")
                }
            }
            if let checkpoint = playlist.checkpoint {
                guard let entry = playlist.entries.first(where: { $0.id == checkpoint.entryID }),
                      entry.contains(checkpoint.position) else {
                    throw ChapterPlaylistError.invalid("The saved listening position is outside this chapter playlist")
                }
            }
        }
    }

    public static func candidates(track: AudioTrack, episodeTitle: String, chapters: [Chapter]) -> [ChapterPlaylistCandidate] {
        let ordered = ChapterIndex.chapters(chapters, for: track.id)
        var result: [ChapterPlaylistCandidate] = []
        var seen = Set<UUID>()
        for (index, chapter) in ordered.enumerated() {
            guard seen.insert(chapter.id).inserted else { continue }
            var end: TimeInterval?
            if let next = ordered.dropFirst(index + 1).first(where: { $0.startTime > chapter.startTime }) {
                end = next.startTime
            } else if track.duration > 0 {
                end = track.duration
            }
            if track.duration > 0, let value = end {
                end = min(value, track.duration)
            }
            result.append(ChapterPlaylistCandidate(
                chapter: chapter,
                episodeTitle: episodeTitle,
                artist: track.artist ?? "",
                endTime: end
            ))
        }
        return result
    }

    public static func parseTime(_ text: String) -> TimeInterval? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total: TimeInterval = 0
        for (index, part) in parts.enumerated() {
            let valueText = String(part)
            guard !valueText.isEmpty,
                  valueText.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
                  let value = Double(valueText), value.isFinite, value >= 0 else { return nil }
            if index > 0 && value >= 60 { return nil }
            if index < parts.count - 1 && valueText.contains(".") { return nil }
            total = total * 60 + value
        }
        return total.isFinite ? total : nil
    }
}
