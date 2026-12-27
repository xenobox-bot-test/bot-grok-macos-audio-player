import Foundation

public struct PendingChapterAnchor: Codable, Equatable, Sendable {
    public var chapter: Int
    public var entryID: UUID

    public init(chapter: Int, entryID: UUID) {
        self.chapter = chapter
        self.entryID = entryID
    }
}

public struct PendingEpisodeLink: Codable, Equatable, Sendable {
    public var episode: Int
    public var trackID: UUID
    public var offset: TimeInterval

    public init(episode: Int, trackID: UUID, offset: TimeInterval) {
        self.episode = episode
        self.trackID = trackID
        self.offset = offset
    }
}

public enum PendingChapterPlacement: String, CaseIterable, Identifiable, Sendable {
    case originalOrder
    case end

    public var id: String { rawValue }
}

public struct PendingChapterPlaylistImport: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var playlistID: UUID
    public var originalPlaylistName: String
    public var shared: SharedChapterPlaylist
    public var pendingChapters: [Int]
    public var anchors: [PendingChapterAnchor]
    public var episodeLinks: [PendingEpisodeLink]
    public var skipDuplicates: Bool
    public var restorePosition: Bool
    public var initialCheckpoint: ChapterPlaylistCheckpoint?

    public init(
        playlistID: UUID,
        playlistName: String,
        shared: SharedChapterPlaylist,
        pendingChapters: [Int],
        anchors: [PendingChapterAnchor],
        episodeLinks: [PendingEpisodeLink],
        skipDuplicates: Bool,
        restorePosition: Bool,
        initialCheckpoint: ChapterPlaylistCheckpoint?
    ) {
        id = UUID()
        self.playlistID = playlistID
        originalPlaylistName = playlistName
        self.shared = shared
        self.pendingChapters = Array(Set(pendingChapters)).sorted()
        self.anchors = anchors
        self.episodeLinks = episodeLinks
        self.skipDuplicates = skipDuplicates
        self.restorePosition = restorePosition
        self.initialCheckpoint = initialCheckpoint
    }

    public var pendingEpisodes: [SharedChapterEpisode] {
        let pending = Set(pendingChapters)
        let used = Set(shared.chapters.filter { pending.contains($0.id) }.map { $0.episode })
        return shared.episodes.filter { used.contains($0.id) }
    }

    public var missingEpisodeList: String {
        var lines = [shared.name]
        for episode in pendingEpisodes {
            var line = episode.title
            if !episode.artist.isEmpty { line += " — " + episode.artist }
            if !episode.fileName.isEmpty { line += " (" + episode.fileName + ")" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    public func validate() throws {
        try shared.validate()
        guard !pendingChapters.isEmpty,
              Set(pendingChapters).count == pendingChapters.count,
              pendingChapters.allSatisfy({ shared.chapters.indices.contains($0) }),
              anchors.allSatisfy({ shared.chapters.indices.contains($0.chapter) }),
              episodeLinks.allSatisfy({
                  shared.episodes.indices.contains($0.episode)
                      && $0.offset.isFinite && abs($0.offset) <= 10_000_000
              }) else {
            throw ChapterPlaylistError.invalid("The saved pending chapter import is invalid")
        }
    }

    public func automaticMatches(in library: [ChapterPlaylistLocalEpisode]) -> [Int: SharedEpisodeMatch] {
        let available = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [Int: SharedEpisodeMatch] = [:]
        for episode in pendingEpisodes {
            if let link = episodeLinks.first(where: { $0.episode == episode.id }),
               available[link.trackID] != nil {
                var match = SharedEpisodeMatch(
                    kind: .manual,
                    trackID: link.trackID,
                    suggestions: [link.trackID],
                    reason: "Using the episode from the earlier import"
                )
                match.offset = link.offset
                result[episode.id] = match
            } else {
                result[episode.id] = SharedChapterPlaylistMatcher.match(episode, in: library)
            }
        }
        return result
    }

    public func plan(
        library: [ChapterPlaylistLocalEpisode],
        matches: [Int: SharedEpisodeMatch],
        choices: [Int: SharedChapterChoice] = [:]
    ) -> SharedChapterImportPlan {
        let pending = Set(pendingChapters)
        var filtered: [Int: SharedChapterChoice] = [:]
        for chapter in shared.chapters {
            var choice = choices[chapter.id] ?? SharedChapterChoice()
            choice.deferred = false
            choice.skipped = !pending.contains(chapter.id) || choice.skipped
            filtered[chapter.id] = choice
        }
        return SharedChapterPlaylistMatcher.plan(shared, library: library, matches: matches, choices: filtered)
    }

    public mutating func apply(
        plan: SharedChapterImportPlan,
        to playlist: inout ChapterPlaylist,
        placement: PendingChapterPlacement,
        skipDuplicates: Bool,
        preserveCheckpoint: Bool
    ) -> PendingChapterImportResult {
        let pending = Set(pendingChapters)
        var added: [ChapterPlaylistEntry] = []
        var duplicates = 0
        var completed: [Int] = []

        for resolution in plan.resolutions.sorted(by: { $0.id < $1.id }) {
            guard pending.contains(resolution.id), !resolution.skipped,
                  let entry = resolution.entry else { continue }
            let duplicate = playlist.entries.first {
                $0.trackID == entry.trackID
                    && abs($0.startTime - entry.startTime) < 0.01
                    && abs($0.endTime - entry.endTime) < 0.01
            }
            let stored: ChapterPlaylistEntry
            if skipDuplicates, let duplicate {
                stored = duplicate
                duplicates += 1
            } else {
                stored = entry
                let index = placement == .originalOrder
                    ? insertionIndex(for: resolution.id, in: playlist.entries)
                    : playlist.entries.count
                playlist.entries.insert(entry, at: index)
                added.append(entry)
            }
            anchors.removeAll { $0.chapter == resolution.id }
            anchors.append(PendingChapterAnchor(chapter: resolution.id, entryID: stored.id))
            completed.append(resolution.id)

            if restorePosition, let checkpoint = shared.checkpoint, checkpoint.chapter == resolution.id {
                if !preserveCheckpoint && playlist.checkpoint == initialCheckpoint {
                    let mapped = checkpoint.position + resolution.positionOffset
                    playlist.checkpoint = ChapterPlaylistCheckpoint(
                        entryID: stored.id,
                        position: stored.contains(mapped) ? mapped : stored.startTime
                    )
                }
                restorePosition = false
            }
        }
        let done = Set(completed)
        pendingChapters.removeAll { done.contains($0) }
        return PendingChapterImportResult(added: added, duplicates: duplicates, completed: completed.count)
    }

    public mutating func discard(_ chapters: Set<Int>) {
        pendingChapters.removeAll { chapters.contains($0) }
        if let checkpoint = shared.checkpoint, chapters.contains(checkpoint.chapter) {
            restorePosition = false
        }
    }

    private func insertionIndex(for chapter: Int, in entries: [ChapterPlaylistEntry]) -> Int {
        var positions: [UUID: Int] = [:]
        for (index, entry) in entries.enumerated() where positions[entry.id] == nil {
            positions[entry.id] = index
        }
        let following = anchors
            .filter { $0.chapter > chapter && positions[$0.entryID] != nil }
            .sorted { $0.chapter < $1.chapter }
        let preceding = anchors
            .filter { $0.chapter < chapter && positions[$0.entryID] != nil }
            .sorted { $0.chapter > $1.chapter }
        if let previous = preceding.first, let previousIndex = positions[previous.entryID] {
            if let next = following.first, let nextIndex = positions[next.entryID], nextIndex > previousIndex {
                return nextIndex
            }
            return previousIndex + 1
        }
        if let next = following.first, let nextIndex = positions[next.entryID] {
            return nextIndex
        }
        return entries.count
    }
}

public struct PendingChapterImportResult: Equatable, Sendable {
    public let added: [ChapterPlaylistEntry]
    public let duplicates: Int
    public let completed: Int
}
