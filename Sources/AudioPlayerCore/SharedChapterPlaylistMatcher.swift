import Foundation

public struct ChapterPlaylistLocalEpisode: Identifiable, Equatable, Sendable {
    public let track: AudioTrack
    public let displayTitle: String
    public let chapters: [ChapterPlaylistCandidate]

    public var id: UUID { track.id }

    public init(track: AudioTrack, displayTitle: String, chapters: [ChapterPlaylistCandidate]) {
        self.track = track
        self.displayTitle = displayTitle
        self.chapters = chapters
    }

    public var duration: TimeInterval {
        if track.duration > 0 { return track.duration }
        return chapters.compactMap { $0.endTime }.max() ?? 0
    }

    public func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return words.allSatisfy { word in
            displayTitle.localizedCaseInsensitiveContains(word)
                || track.title.localizedCaseInsensitiveContains(word)
                || (track.artist ?? "").localizedCaseInsensitiveContains(word)
                || (track.album ?? "").localizedCaseInsensitiveContains(word)
                || track.url.lastPathComponent.localizedCaseInsensitiveContains(word)
        }
    }
}

public enum SharedEpisodeMatchKind: Equatable, Sendable {
    case automatic
    case manual
    case ambiguous
    case missing
    case skipped
}

public struct SharedEpisodeMatch: Equatable, Sendable {
    public var kind: SharedEpisodeMatchKind
    public var trackID: UUID?
    public var suggestions: [UUID]
    public var reason: String
    public var offset: TimeInterval = 0

    public init(kind: SharedEpisodeMatchKind, trackID: UUID? = nil, suggestions: [UUID] = [], reason: String = "") {
        self.kind = kind
        self.trackID = trackID
        self.suggestions = suggestions
        self.reason = reason
    }
}

public enum SharedChapterTiming: Equatable, Sendable {
    case alignWithChapter
    case originalTime
    case chosenChapter(UUID)
}

public struct SharedChapterChoice: Equatable, Sendable {
    public var skipped = false
    public var deferred = false
    public var timing: SharedChapterTiming = .alignWithChapter

    public init() {}
}

public struct SharedChapterResolution: Identifiable, Equatable, Sendable {
    public let id: Int
    public let entry: ChapterPlaylistEntry?
    public let skipped: Bool
    public let message: String
    public let positionOffset: TimeInterval
}

public struct SharedChapterImportPlan: Equatable, Sendable {
    public let resolutions: [SharedChapterResolution]
    public let entries: [ChapterPlaylistEntry]
    public let checkpoint: ChapterPlaylistCheckpoint?

    public var unresolvedCount: Int {
        resolutions.filter { !$0.skipped && $0.entry == nil }.count
    }

    public var skippedCount: Int {
        resolutions.filter { $0.skipped }.count
    }

    public var canImport: Bool {
        unresolvedCount == 0 && !entries.isEmpty
    }

    public func hasSameContent(as other: SharedChapterImportPlan) -> Bool {
        guard resolutions.count == other.resolutions.count else { return false }
        for (left, right) in zip(resolutions, other.resolutions) {
            guard left.id == right.id, left.skipped == right.skipped else { return false }
            switch (left.entry, right.entry) {
            case (nil, nil):
                continue
            case (let a?, let b?):
                guard a.trackID == b.trackID, a.chapterID == b.chapterID,
                      a.title == b.title, a.episodeTitle == b.episodeTitle,
                      a.startTime == b.startTime, a.endTime == b.endTime,
                      a.chapterStart == b.chapterStart, a.chapterEnd == b.chapterEnd,
                      a.playbackRate == b.playbackRate else { return false }
            default:
                return false
            }
        }
        let leftIndex = checkpoint.flatMap { saved in entries.firstIndex { $0.id == saved.entryID } }
        let rightIndex = other.checkpoint.flatMap { saved in other.entries.firstIndex { $0.id == saved.entryID } }
        return leftIndex == rightIndex && checkpoint?.position == other.checkpoint?.position
    }
}

public enum SharedChapterPlaylistMatcher {
    public static func normalize(_ text: String) -> String {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        return folded.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private struct RankedEpisode {
        let episode: ChapterPlaylistLocalEpisode
        let score: Int
        let reason: String
        let reliable: Bool
    }

    public static func match(
        _ shared: SharedChapterEpisode,
        in library: [ChapterPlaylistLocalEpisode]
    ) -> SharedEpisodeMatch {
        let titles = Set([normalize(shared.title), normalize(shared.originalTitle)].filter { !$0.isEmpty })
        let file = normalizeFileName(shared.fileName)
        let stem = fileStem(shared.fileName)
        let artist = normalize(shared.artist)
        let album = normalize(shared.album)
        var ranked: [RankedEpisode] = []

        for local in library {
            let localTitles = Set([normalize(local.displayTitle), normalize(local.track.title)].filter { !$0.isEmpty })
            let localFile = normalizeFileName(local.track.url.lastPathComponent)
            let localArtist = normalize(local.track.artist ?? "")
            let localAlbum = normalize(local.track.album ?? "")
            var score = 0
            var reason = ""
            var reliable = false

            if !titles.isDisjoint(with: localTitles) {
                score = 100
                reason = "Matched by episode title"
                reliable = true
            } else if !file.isEmpty && file == localFile {
                score = 85
                reason = "Matched by file name"
                reliable = true
            } else if !stem.isEmpty && stem == fileStem(local.track.url.lastPathComponent) {
                score = 80
                reason = "Matched by file name in another audio format"
                reliable = true
            } else if !stem.isEmpty && localTitles.contains(stem) {
                score = 75
                reason = "Matched by file name and episode title"
                reliable = true
            } else {
                let localStem = fileStem(local.track.url.lastPathComponent)
                if !localStem.isEmpty && titles.contains(localStem) {
                    score = 75
                    reason = "Matched by episode title and file name"
                    reliable = true
                } else {
                    let similarity = titles.map { title in
                        localTitles.map { similarityBetween(title, $0) }.max() ?? 0
                    }.max() ?? 0
                    if similarity >= 0.4 {
                        score = Int(similarity * 50)
                        reason = "Similar episode title"
                    }
                }
            }
            guard score > 0 else { continue }

            if !artist.isEmpty && !localArtist.isEmpty {
                if artist == localArtist {
                    score += 12
                } else {
                    score -= 25
                    reliable = false
                }
            }
            if !album.isEmpty && album == localAlbum { score += 5 }
            if !file.isEmpty && file == localFile && reliable { score += 4 }
            if shared.duration > 0 && local.duration > 0 {
                let difference = abs(shared.duration - local.duration)
                if difference <= 2 {
                    score += 8
                } else if difference <= max(10, shared.duration * 0.05) {
                    score += 2
                } else {
                    score -= 8
                }
            }
            ranked.append(RankedEpisode(episode: local, score: score, reason: reason, reliable: reliable))
        }

        ranked.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            let left = normalize($0.episode.displayTitle)
            let right = normalize($1.episode.displayTitle)
            if left != right { return left < right }
            return $0.episode.id.uuidString < $1.episode.id.uuidString
        }
        let suggestions = ranked.prefix(5).map { $0.episode.id }
        guard let best = ranked.first else {
            return SharedEpisodeMatch(kind: .missing, reason: "No matching episode in your library")
        }
        if best.reliable {
            let tied = ranked.filter { $0.score == best.score }
            if tied.count == 1 {
                return SharedEpisodeMatch(
                    kind: .automatic,
                    trackID: best.episode.id,
                    suggestions: suggestions,
                    reason: best.reason
                )
            }
            return SharedEpisodeMatch(
                kind: .ambiguous,
                suggestions: suggestions,
                reason: "Several episodes match. Choose the one to use"
            )
        }
        return SharedEpisodeMatch(
            kind: .ambiguous,
            suggestions: suggestions,
            reason: "Check the suggested episodes and choose one"
        )
    }

    public static func durationWarning(_ shared: SharedChapterEpisode, local: ChapterPlaylistLocalEpisode) -> String? {
        guard shared.duration > 0, local.duration > 0 else { return nil }
        let difference = local.duration - shared.duration
        guard abs(difference) > max(5, shared.duration * 0.02) else { return nil }
        return "Your episode is \(SharedChapterPlaylist.timestamp(local.duration)) long; the shared episode is \(SharedChapterPlaylist.timestamp(shared.duration)). Check the chapter times before importing"
    }

    public static func plan(
        _ shared: SharedChapterPlaylist,
        library: [ChapterPlaylistLocalEpisode],
        matches: [Int: SharedEpisodeMatch],
        choices: [Int: SharedChapterChoice] = [:]
    ) -> SharedChapterImportPlan {
        var localByID: [UUID: ChapterPlaylistLocalEpisode] = [:]
        for local in library where localByID[local.id] == nil {
            localByID[local.id] = local
        }
        var resolutions: [SharedChapterResolution] = []
        for chapter in shared.chapters {
            let choice = choices[chapter.id] ?? SharedChapterChoice()
            let match = matches[chapter.episode]
            if choice.skipped || match?.kind == .skipped {
                resolutions.append(SharedChapterResolution(
                    id: chapter.id, entry: nil, skipped: true,
                    message: choice.deferred ? "Saved for later" : "Skipped", positionOffset: 0
                ))
                continue
            }
            guard let trackID = match?.trackID, let local = localByID[trackID] else {
                let message = match?.trackID == nil
                    ? "Choose an episode or skip this chapter"
                    : "The matched episode is no longer in your library"
                resolutions.append(unresolved(chapter, message))
                continue
            }
            resolutions.append(resolve(chapter, local: local, offset: match?.offset ?? 0, timing: choice.timing))
        }

        let entries = resolutions.compactMap { $0.entry }
        var checkpoint: ChapterPlaylistCheckpoint?
        if let saved = shared.checkpoint {
            for resolution in resolutions where resolution.id >= saved.chapter {
                guard let entry = resolution.entry else { continue }
                var position = entry.startTime
                if resolution.id == saved.chapter {
                    let mapped = saved.position + resolution.positionOffset
                    if entry.contains(mapped) { position = mapped }
                }
                checkpoint = ChapterPlaylistCheckpoint(entryID: entry.id, position: position)
                break
            }
        }
        return SharedChapterImportPlan(resolutions: resolutions, entries: entries, checkpoint: checkpoint)
    }

    private static func resolve(
        _ chapter: SharedChapter,
        local: ChapterPlaylistLocalEpisode,
        offset: TimeInterval,
        timing: SharedChapterTiming
    ) -> SharedChapterResolution {
        guard offset.isFinite, abs(offset) <= 10_000_000 else {
            return unresolved(chapter, "Enter a valid time adjustment")
        }
        let duration = local.duration
        guard duration.isFinite, duration > 0 else {
            return unresolved(chapter, "The length of your episode is unknown")
        }

        var selected: ChapterPlaylistCandidate?
        switch timing {
        case .chosenChapter(let id):
            guard let chosen = local.chapters.first(where: { $0.chapter.id == id }) else {
                return unresolved(chapter, "The chosen chapter is no longer available")
            }
            selected = chosen
        case .originalTime:
            break
        case .alignWithChapter:
            if offset == 0 {
                selected = findChapter(chapter, in: local.chapters)
                if selected == nil && !local.chapters.isEmpty {
                    return unresolved(chapter, "No matching chapter. Choose a chapter or use the original times")
                }
            }
        }

        var start: TimeInterval
        var end: TimeInterval
        var chapterStart: TimeInterval
        var chapterEnd: TimeInterval
        var chapterID = UUID()
        var positionOffset = offset
        var message: String

        if let selected {
            guard selected.isPlayable, let selectedEnd = selected.endTime else {
                return unresolved(chapter, "The matching chapter cannot be played")
            }
            chapterStart = selected.chapter.startTime
            chapterEnd = min(selectedEnd, duration)
            chapterID = selected.chapter.id
            positionOffset = chapterStart - chapter.chapterStart
            start = chapterStart + (chapter.startTime - chapter.chapterStart)
            if chapter.endTime == chapter.chapterEnd {
                end = chapterEnd
            } else {
                end = chapterStart + (chapter.endTime - chapter.chapterStart)
            }
            if abs(positionOffset) >= 0.01 {
                message = "Aligned with \(selected.chapter.title), shifted by \(signed(positionOffset)) seconds"
            } else {
                message = "Matched chapter \(selected.chapter.title)"
            }
        } else {
            start = chapter.startTime + offset
            end = chapter.endTime + offset
            chapterStart = max(0, chapter.chapterStart + offset)
            chapterEnd = min(duration, chapter.chapterEnd + offset)
            if let containing = local.chapters.last(where: { $0.chapter.startTime <= start }) {
                chapterID = containing.chapter.id
            } else {
                var bytes = local.id.uuid
                bytes.14 ^= UInt8(truncatingIfNeeded: chapter.id >> 8)
                bytes.15 ^= UInt8(truncatingIfNeeded: chapter.id)
                bytes.0 ^= 0xA5
                chapterID = UUID(uuid: bytes)
            }
            message = offset == 0 ? "Using the shared time range" : "Using the shared time range shifted by \(signed(offset)) seconds"
        }

        guard start.isFinite, end.isFinite, start >= 0,
              start >= chapterStart, end <= chapterEnd, end <= duration,
              end - start >= ChapterPlaylistEntry.minimumLength else {
            return unresolved(chapter, "This time range does not fit in your episode or chosen chapter")
        }
        var entry = ChapterPlaylistEntry(
            trackID: local.id,
            chapterID: chapterID,
            title: chapter.title,
            episodeTitle: local.displayTitle,
            startTime: chapterStart,
            endTime: chapterEnd
        )
        entry.startTime = start
        entry.endTime = end
        entry.playbackRate = chapter.playbackRate
        return SharedChapterResolution(
            id: chapter.id, entry: entry, skipped: false, message: message, positionOffset: positionOffset
        )
    }

    private static func findChapter(
        _ chapter: SharedChapter,
        in candidates: [ChapterPlaylistCandidate]
    ) -> ChapterPlaylistCandidate? {
        let names = [normalize(chapter.originalChapterTitle), normalize(chapter.title)]
        for name in names where !name.isEmpty {
            let matches = candidates.filter { normalize($0.chapter.title) == name }
            if matches.count == 1 { return matches[0] }
            if matches.count > 1 {
                let nearby = matches.filter { abs($0.chapter.startTime - chapter.chapterStart) <= 2 }
                if nearby.count == 1 { return nearby[0] }
                return nil
            }
        }
        let sameRange = candidates.filter {
            guard let end = $0.endTime else { return false }
            return abs($0.chapter.startTime - chapter.chapterStart) < 0.5
                && abs(end - chapter.chapterEnd) < 0.5
        }
        return sameRange.count == 1 ? sameRange[0] : nil
    }

    private static func unresolved(_ chapter: SharedChapter, _ message: String) -> SharedChapterResolution {
        SharedChapterResolution(id: chapter.id, entry: nil, skipped: false, message: message, positionOffset: 0)
    }

    private static func normalizeFileName(_ name: String) -> String {
        name.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func fileStem(_ name: String) -> String {
        guard !name.isEmpty else { return "" }
        return normalize((name as NSString).deletingPathExtension)
    }

    private static func similarityBetween(_ left: String, _ right: String) -> Double {
        let a = Set(left.split(separator: " ").map(String.init))
        let b = Set(right.split(separator: " ").map(String.init))
        let union = a.union(b)
        guard !union.isEmpty else { return 0 }
        return Double(a.intersection(b).count) / Double(union.count)
    }

    private static func signed(_ value: TimeInterval) -> String {
        String(format: "%+.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
