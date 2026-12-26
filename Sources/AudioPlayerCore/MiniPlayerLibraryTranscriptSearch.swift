import Foundation

public enum MiniPlayerLibraryTranscriptScope: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case library
    case queue
    case currentShow

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .library: return "Entire Library"
        case .queue: return "Play Queue"
        case .currentShow: return "Current Show"
        }
    }
}

public enum MiniPlayerLibraryTranscriptMatchMode: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case allWords
    case exactPhrase

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allWords: return "All Words"
        case .exactPhrase: return "Exact Phrase"
        }
    }
}

public struct MiniPlayerLibraryTranscriptPreferences: Codable, Equatable, Sendable {
    public var scope: MiniPlayerLibraryTranscriptScope
    public var mode: MiniPlayerLibraryTranscriptMatchMode
    public var recentSearches: [String]

    public init(
        scope: MiniPlayerLibraryTranscriptScope = .library,
        mode: MiniPlayerLibraryTranscriptMatchMode = .allWords,
        recentSearches: [String] = []
    ) {
        self.scope = scope
        self.mode = mode
        self.recentSearches = recentSearches
    }

    public mutating func remember(_ query: String) {
        let cleaned = MiniPlayerTranscriptList.singleLine(query)
        guard !cleaned.isEmpty else { return }
        let key = TranscriptSearch.normalized(cleaned)
        recentSearches.removeAll { TranscriptSearch.normalized($0) == key }
        recentSearches.insert(cleaned, at: 0)
        recentSearches = Array(recentSearches.prefix(8))
    }
}

public enum MiniPlayerLibraryTranscriptError: Error, Equatable, LocalizedError {
    case queryTooShort
    case queryTooLong
    case noEpisodes

    public var errorDescription: String? {
        switch self {
        case .queryTooShort: return "Enter at least 2 characters to search transcripts"
        case .queryTooLong: return "Search text can have up to 200 characters"
        case .noEpisodes: return "There are no episodes to search in this selection"
        }
    }
}

public struct MiniPlayerLibraryTranscriptSource: Equatable, Sendable {
    public let trackID: UUID
    public let url: URL
    public let title: String

    public init(trackID: UUID, url: URL, title: String) {
        self.trackID = trackID
        self.url = url
        self.title = title
    }
}

public struct MiniPlayerLibraryTranscriptHit: Equatable, Sendable, Identifiable {
    public let trackID: UUID
    public let episodeTitle: String
    public let cue: TranscriptCue
    public let previousText: String?
    public let nextText: String?

    public var id: String { "\(trackID.uuidString)-\(cue.id)" }

    public init(trackID: UUID, episodeTitle: String, cue: TranscriptCue, previousText: String?, nextText: String?) {
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.cue = cue
        self.previousText = previousText
        self.nextText = nextText
    }
}

public struct MiniPlayerLibraryTranscriptResult: Equatable, Sendable {
    public let query: String
    public let hits: [MiniPlayerLibraryTranscriptHit]
    public let totalMatches: Int
    public let searchedEpisodes: Int
    public let transcribedEpisodes: Int
    public let unreadableEpisodes: [String]

    public init(
        query: String,
        hits: [MiniPlayerLibraryTranscriptHit],
        totalMatches: Int,
        searchedEpisodes: Int,
        transcribedEpisodes: Int,
        unreadableEpisodes: [String]
    ) {
        self.query = query
        self.hits = hits
        self.totalMatches = totalMatches
        self.searchedEpisodes = searchedEpisodes
        self.transcribedEpisodes = transcribedEpisodes
        self.unreadableEpisodes = unreadableEpisodes
    }

    public var summary: String {
        let matches = totalMatches == 1 ? "1 match" : "\(totalMatches) matches"
        let episodes = Set(hits.map(\.trackID)).count
        var text = "\(matches) in \(transcribedEpisodes) of \(searchedEpisodes) episodes with transcripts"
        if totalMatches > hits.count {
            text += ". Showing the first \(hits.count) matches from \(episodes) \(episodes == 1 ? "episode" : "episodes")"
        } else if totalMatches > 0 {
            text += ". Found in \(episodes) \(episodes == 1 ? "episode" : "episodes")"
        }
        return text
    }
}

public enum MiniPlayerLibraryTranscriptSearch {
    public static let resultLimit = 200

    public static func validatedQuery(_ query: String) throws -> String {
        let cleaned = MiniPlayerTranscriptList.singleLine(query)
        guard TranscriptSearch.normalized(cleaned).count >= 2 else {
            throw MiniPlayerLibraryTranscriptError.queryTooShort
        }
        guard cleaned.count <= 200 else {
            throw MiniPlayerLibraryTranscriptError.queryTooLong
        }
        return cleaned
    }

    public static func matches(_ text: String, query: String, mode: MiniPlayerLibraryTranscriptMatchMode) -> Bool {
        let haystack = TranscriptSearch.normalized(MiniPlayerTranscriptList.singleLine(text))
        let needle = TranscriptSearch.normalized(MiniPlayerTranscriptList.singleLine(query))
        guard !needle.isEmpty else { return false }
        switch mode {
        case .exactPhrase:
            return haystack.contains(needle)
        case .allWords:
            return needle.split(whereSeparator: { $0.isWhitespace }).allSatisfy { haystack.contains(String($0)) }
        }
    }

    public static func run(
        query: String,
        mode: MiniPlayerLibraryTranscriptMatchMode,
        sources: [MiniPlayerLibraryTranscriptSource],
        limit: Int = resultLimit,
        load: (URL) -> TranscriptDocument = { TranscriptSidecarLoader.load(beside: $0) },
        isCancelled: () -> Bool = { false }
    ) throws -> MiniPlayerLibraryTranscriptResult {
        let cleaned = try validatedQuery(query)
        guard !sources.isEmpty else { throw MiniPlayerLibraryTranscriptError.noEpisodes }
        var hits: [MiniPlayerLibraryTranscriptHit] = []
        var total = 0
        var searched = 0
        var transcribed = 0
        var unreadable: [String] = []
        var seen: Set<UUID> = []
        let maximum = max(0, limit)
        for source in sources {
            if isCancelled() { throw CancellationError() }
            guard seen.insert(source.trackID).inserted else { continue }
            searched += 1
            let document = load(source.url)
            switch document.status {
            case .missing, .empty:
                continue
            case .unreadable:
                unreadable.append(source.title)
                continue
            case .loaded:
                break
            }
            if !document.cues.isEmpty {
                transcribed += 1
            }
            for (index, cue) in document.cues.enumerated() {
                guard matches(cue.text, query: cleaned, mode: mode) else { continue }
                total += 1
                if hits.count < maximum {
                    let previous = index > 0 ? MiniPlayerTranscriptList.singleLine(document.cues[index - 1].text) : nil
                    let next = index + 1 < document.cues.count ? MiniPlayerTranscriptList.singleLine(document.cues[index + 1].text) : nil
                    hits.append(MiniPlayerLibraryTranscriptHit(
                        trackID: source.trackID,
                        episodeTitle: source.title,
                        cue: cue,
                        previousText: previous,
                        nextText: next
                    ))
                }
            }
        }
        if isCancelled() { throw CancellationError() }
        return MiniPlayerLibraryTranscriptResult(
            query: cleaned,
            hits: hits,
            totalMatches: total,
            searchedEpisodes: searched,
            transcribedEpisodes: transcribed,
            unreadableEpisodes: unreadable
        )
    }

    public static func copyText(_ hits: [MiniPlayerLibraryTranscriptHit]) -> String {
        var blocks: [String] = []
        var lastTrack: UUID?
        for hit in hits {
            let line = "[\(MiniPlayerTimeText.clock(hit.cue.startTime))] \(MiniPlayerTranscriptList.singleLine(hit.cue.text))"
            if lastTrack == hit.trackID, !blocks.isEmpty {
                blocks[blocks.count - 1] += "\n" + line
            } else {
                blocks.append(hit.episodeTitle + "\n" + line)
                lastTrack = hit.trackID
            }
        }
        return blocks.joined(separator: "\n\n")
    }
}
