import Foundation

public enum ReviewNotesCoverageScope: Hashable, Sendable {
    case all
    case episode(UUID)
    case tag(String)
    case untagged
}

public enum ReviewNotesCoverageSort: String, CaseIterable, Identifiable, Sendable {
    case needsAttention = "Needs Attention"
    case dueFirst = "Most Due"
    case mostClips = "Most Clips"
    case name = "Name"

    public var id: String { rawValue }
}

public struct ReviewNotesCoverageSummary: Equatable, Sendable {
    public let totalClips: Int
    public let withNotesCount: Int
    public let withCueCount: Int
    public let taggedCount: Int
    public let untaggedCount: Int
    public let dueCount: Int
    public let needsAttentionCount: Int

    public var notesRate: Double {
        totalClips == 0 ? 0 : Double(withNotesCount) / Double(totalClips)
    }

    public var cueRate: Double {
        totalClips == 0 ? 0 : Double(withCueCount) / Double(totalClips)
    }

    public var tagRate: Double {
        totalClips == 0 ? 0 : Double(taggedCount) / Double(totalClips)
    }

    public var completionRate: Double {
        totalClips == 0 ? 0 : Double(totalClips - needsAttentionCount) / Double(totalClips)
    }

    static func summarize(_ entries: [ReviewNotesLibraryEntry], at date: Date) -> ReviewNotesCoverageSummary {
        var withNotes = 0
        var withCue = 0
        var tagged = 0
        var due = 0
        var needsAttention = 0
        for entry in entries {
            let hasNotes = entry.hasNotes
            let hasCue = !entry.cue.isEmpty
            if hasNotes { withNotes += 1 }
            if hasCue { withCue += 1 }
            if !entry.clip.clipTags.isEmpty { tagged += 1 }
            if entry.recallItem.isDue(at: date) { due += 1 }
            if !hasNotes || !hasCue { needsAttention += 1 }
        }
        return ReviewNotesCoverageSummary(
            totalClips: entries.count,
            withNotesCount: withNotes,
            withCueCount: withCue,
            taggedCount: tagged,
            untaggedCount: entries.count - tagged,
            dueCount: due,
            needsAttentionCount: needsAttention
        )
    }
}

public struct ReviewNotesEpisodeCoverage: Identifiable, Equatable, Sendable {
    public var id: UUID { trackID }
    public let trackID: UUID
    public let episodeTitle: String
    public let show: String
    public let summary: ReviewNotesCoverageSummary
}

public struct ReviewNotesTagCoverage: Identifiable, Equatable, Sendable {
    public var id: String { tag }
    public let tag: String
    public let summary: ReviewNotesCoverageSummary
}

public struct ReviewNotesCoverageReport: Equatable, Sendable {
    public let overall: ReviewNotesCoverageSummary
    public let episodes: [ReviewNotesEpisodeCoverage]
    public let tags: [ReviewNotesTagCoverage]
}

public extension ReviewReplayState {
    func notesCoverageReport(
        at date: Date,
        sort: ReviewNotesCoverageSort = .needsAttention
    ) -> ReviewNotesCoverageReport {
        let entries = notesLibraryEntries()
        let overall = ReviewNotesCoverageSummary.summarize(entries, at: date)

        var byEpisode: [UUID: [ReviewNotesLibraryEntry]] = [:]
        var episodeOrder: [UUID] = []
        var byTag: [String: [ReviewNotesLibraryEntry]] = [:]

        for entry in entries {
            let trackID = entry.clip.source.trackID
            if byEpisode[trackID] == nil {
                episodeOrder.append(trackID)
            }
            byEpisode[trackID, default: []].append(entry)
            for tag in entry.clip.clipTags {
                byTag[tag, default: []].append(entry)
            }
        }

        let episodes = episodeOrder.compactMap { trackID -> ReviewNotesEpisodeCoverage? in
            guard let group = byEpisode[trackID], let first = group.first else { return nil }
            return ReviewNotesEpisodeCoverage(
                trackID: trackID,
                episodeTitle: first.clip.source.episodeTitle,
                show: first.clip.source.show,
                summary: ReviewNotesCoverageSummary.summarize(group, at: date)
            )
        }.sorted { left, right in
            Self.compareCoverage(left.summary, left.episodeTitle, right.summary, right.episodeTitle, sort: sort)
        }

        let tags = byTag.map { tag, group in
            ReviewNotesTagCoverage(
                tag: tag,
                summary: ReviewNotesCoverageSummary.summarize(group, at: date)
            )
        }.sorted { left, right in
            Self.compareCoverage(left.summary, left.tag, right.summary, right.tag, sort: sort)
        }

        return ReviewNotesCoverageReport(overall: overall, episodes: episodes, tags: tags)
    }

    func notesEntriesNeedingAttention(
        in scope: ReviewNotesCoverageScope,
        at date: Date
    ) throws -> [ReviewNotesLibraryEntry] {
        let entries = notesLibraryEntries()
        let scoped: [ReviewNotesLibraryEntry]
        switch scope {
        case .all:
            scoped = entries
        case .episode(let trackID):
            scoped = entries.filter { $0.clip.source.trackID == trackID }
            guard !scoped.isEmpty else {
                throw ReviewReplayError.invalid("This episode has no clips in the review notes library")
            }
        case .tag(let rawTag):
            let normalized = try ReviewClipTags.normalize(rawTag)
            scoped = entries.filter { $0.clip.clipTags.contains(normalized) }
            guard !scoped.isEmpty else {
                throw ReviewReplayError.invalid("No clips are tagged with #\(normalized)")
            }
        case .untagged:
            scoped = entries.filter { $0.clip.clipTags.isEmpty }
        }
        return scoped.filter { !$0.hasNotes || $0.cue.isEmpty }
    }

    @discardableResult
    mutating func createNeedsAttentionPlaylist(
        scope: ReviewNotesCoverageScope,
        title: String? = nil,
        at date: Date
    ) throws -> UUID {
        let entries = try notesEntriesNeedingAttention(in: scope, at: date)
        guard !entries.isEmpty else {
            throw ReviewReplayError.invalid("All clips in this scope already have both notes and a memory cue")
        }
        let defaultTitle: String
        switch scope {
        case .all:
            defaultTitle = "Unfinished Review Notes"
        case .episode:
            let episodeTitle = entries[0].clip.source.episodeTitle
            defaultTitle = String("Unfinished Notes - \(episodeTitle)".prefix(200))
        case .tag(let rawTag):
            let normalized = try ReviewClipTags.normalize(rawTag)
            defaultTitle = String("Unfinished Notes - #\(normalized)".prefix(200))
        case .untagged:
            defaultTitle = "Unfinished Untagged Notes"
        }
        let requested = (title ?? defaultTitle).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requested.isEmpty, requested.count <= 200 else {
            throw ReviewReplayError.invalid("Enter a playlist name of 1 to 200 characters")
        }
        let existing = Set(playlists.map(\.title))
        var name = requested
        var number = 2
        while existing.contains(name) {
            let suffix = " (\(number))"
            name = String(requested.prefix(200 - suffix.count)) + suffix
            number += 1
        }
        let ordered = entries.map(\.id)
        return try createNotesPlaylist(title: name, locations: Set(ordered), at: date, ordered: ordered)
    }

    private static func compareCoverage(
        _ a: ReviewNotesCoverageSummary,
        _ aName: String,
        _ b: ReviewNotesCoverageSummary,
        _ bName: String,
        sort: ReviewNotesCoverageSort
    ) -> Bool {
        switch sort {
        case .needsAttention:
            if a.needsAttentionCount != b.needsAttentionCount {
                return a.needsAttentionCount > b.needsAttentionCount
            }
            if a.dueCount != b.dueCount { return a.dueCount > b.dueCount }
        case .dueFirst:
            if a.dueCount != b.dueCount { return a.dueCount > b.dueCount }
            if a.needsAttentionCount != b.needsAttentionCount {
                return a.needsAttentionCount > b.needsAttentionCount
            }
        case .mostClips:
            if a.totalClips != b.totalClips { return a.totalClips > b.totalClips }
            if a.needsAttentionCount != b.needsAttentionCount {
                return a.needsAttentionCount > b.needsAttentionCount
            }
        case .name:
            break
        }
        let comparison = aName.localizedCaseInsensitiveCompare(bName)
        if comparison != .orderedSame { return comparison == .orderedAscending }
        return a.totalClips > b.totalClips
    }
}
