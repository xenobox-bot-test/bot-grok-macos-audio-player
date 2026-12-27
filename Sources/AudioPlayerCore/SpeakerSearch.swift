import Foundation

public enum SpeakerToolText {
    public static func clean(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    public static func key(_ value: String) -> String {
        SpeakerMapTime.key(value)
    }

    public static func orderedTurns(_ map: SpeakerMapState, tracks: [AudioTrack]) -> [SpeakerTurn] {
        var order: [UUID: Int] = [:]
        for (index, track) in tracks.enumerated() where order[track.id] == nil {
            order[track.id] = index
        }
        return map.turns.sorted { lhs, rhs in
            let left = order[lhs.trackID] ?? Int.max
            let right = order[rhs.trackID] ?? Int.max
            if left != right { return left < right }
            if lhs.trackID != rhs.trackID { return lhs.trackID.uuidString < rhs.trackID.uuidString }
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public static func markdown(_ turns: [SpeakerTurn], title: String, tracks: [AudioTrack]) -> String {
        guard !turns.isEmpty else { return "" }
        var lines = ["# " + clean(title), ""]
        var previous: UUID?
        for turn in turns {
            if previous != turn.trackID {
                let name = tracks.first(where: { $0.id == turn.trackID })?.title ?? "Missing episode"
                lines.append(contentsOf: ["## " + clean(name), ""])
                previous = turn.trackID
            }
            let text = turn.text.isEmpty ? "" : ": " + clean(turn.text)
            lines.append("- \(SpeakerMapTime.format(turn.start))–\(SpeakerMapTime.format(turn.end)) **\(clean(turn.speaker))**\(text)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public struct SpeakerAliasGroup: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var aliases: [String]

    public init(id: UUID = UUID(), name: String, aliases: [String]) {
        self.id = id
        self.name = name
        self.aliases = aliases
    }
}

public enum SpeakerSearchOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case library
    case reverseLibrary
    case longest
    case shortest

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .library: return "Library order"
        case .reverseLibrary: return "Reverse library order"
        case .longest: return "Longest turns first"
        case .shortest: return "Shortest turns first"
        }
    }
}

public struct SpeakerSearchQuery: Codable, Equatable, Sendable {
    public var text = ""
    public var speakers: [String] = []
    public var episodeID: UUID?
    public var show = ""
    public var minimumDuration: TimeInterval = 0
    public var order: SpeakerSearchOrder = .library
    public var includeContext = false

    public init() {}

    public struct Term: Equatable, Sendable {
        public let text: String
        public let excluded: Bool
    }

    public func terms() throws -> [Term] {
        guard text.count <= 500 else {
            throw SpeakerMapError.invalid("Search text can contain up to 500 characters")
        }
        var result: [Term] = []
        var current = ""
        var quoted = false
        var started = false
        var excluded = false

        func finish() throws {
            let value = SpeakerToolText.clean(current)
            if started {
                guard !value.isEmpty else {
                    throw SpeakerMapError.invalid("Add a word after each exclusion or between quotation marks")
                }
                result.append(Term(text: SpeakerToolText.key(value), excluded: excluded))
            }
            current = ""
            started = false
            excluded = false
        }

        for character in text {
            if character == "\"" {
                quoted.toggle()
                started = true
            } else if character.isWhitespace && !quoted {
                try finish()
            } else if character == "-" && !started {
                excluded = true
                started = true
            } else {
                current.append(character)
                started = true
            }
        }
        guard !quoted else {
            throw SpeakerMapError.invalid("Close the quotation mark to search for a phrase")
        }
        try finish()
        return result
    }

    public func validate() throws {
        _ = try terms()
        guard minimumDuration.isFinite, minimumDuration >= 0, minimumDuration <= 3600 else {
            throw SpeakerMapError.invalid("Minimum duration must be between 0 and 3,600 seconds")
        }
        guard speakers.count <= 200, speakers.allSatisfy({ !$0.isEmpty && $0.count <= 80 }), show.count <= 500 else {
            throw SpeakerMapError.invalid("The speaker or show filter is invalid")
        }
    }
}

public struct SavedSpeakerSearch: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var query: SpeakerSearchQuery

    public init(id: UUID = UUID(), name: String, query: SpeakerSearchQuery) {
        self.id = id
        self.name = name
        self.query = query
    }
}

public struct SpeakerSearchCheckpoint: Codable, Equatable, Sendable {
    public var queue: [SpeakerTurn]
    public var index: Int
    public var position: TimeInterval

    public init(queue: [SpeakerTurn], index: Int, position: TimeInterval) {
        self.queue = queue
        self.index = index
        self.position = position
    }
}

public struct SpeakerSearchResult: Identifiable, Equatable, Sendable {
    public var id: UUID { turn.id }
    public let turn: SpeakerTurn
    public let speaker: String
    public let episodeTitle: String
    public let unavailableReason: String?
}

public struct SpeakerSearchSummary: Identifiable, Equatable, Sendable {
    public var id: String { SpeakerToolText.key(name) }
    public let name: String
    public let turnCount: Int
    public let episodeCount: Int
    public let duration: TimeInterval
}

public struct SpeakerSearchState: StudyPersistedState {
    public var aliases: [SpeakerAliasGroup] = []
    public var searches: [SavedSpeakerSearch] = []
    public var lastQuery = SpeakerSearchQuery()
    public var checkpoint: SpeakerSearchCheckpoint?

    public init() {}

    public func validate() throws {
        guard aliases.count <= 200, searches.count <= 100 else {
            throw SpeakerMapError.invalid("You can save up to 200 speaker groups and 100 searches")
        }
        var used = Set<String>()
        var aliasIDs = Set<UUID>()
        for group in aliases {
            guard aliasIDs.insert(group.id).inserted else {
                throw SpeakerMapError.invalid("The saved speaker groups contain duplicates")
            }
            guard !group.aliases.isEmpty, group.aliases.count <= 30 else {
                throw SpeakerMapError.invalid("Enter between 1 and 30 alternative names")
            }
            for name in [group.name] + group.aliases {
                guard !name.isEmpty, name == SpeakerToolText.clean(name), name.count <= 80 else {
                    throw SpeakerMapError.invalid("Enter speaker names of 1 to 80 characters")
                }
                guard used.insert(SpeakerToolText.key(name)).inserted else {
                    throw SpeakerMapError.invalid("\(name) already belongs to a speaker group")
                }
            }
        }
        var searchIDs = Set<UUID>()
        var searchNames = Set<String>()
        for search in searches {
            guard searchIDs.insert(search.id).inserted,
                  !search.name.isEmpty, search.name == SpeakerToolText.clean(search.name),
                  search.name.count <= 100 else {
                throw SpeakerMapError.invalid("Enter a saved search name of 1 to 100 characters")
            }
            guard searchNames.insert(SpeakerToolText.key(search.name)).inserted else {
                throw SpeakerMapError.invalid("A saved search already uses this name")
            }
            try search.query.validate()
        }
        try lastQuery.validate()
        if let checkpoint {
            guard !checkpoint.queue.isEmpty, checkpoint.queue.count <= 20_000,
                  checkpoint.queue.indices.contains(checkpoint.index) else {
                throw SpeakerMapError.invalid("The saved listening position is invalid")
            }
            for turn in checkpoint.queue { try turn.validate() }
            let current = checkpoint.queue[checkpoint.index]
            guard checkpoint.position.isFinite, checkpoint.position >= current.start,
                  checkpoint.position <= current.end else {
                throw SpeakerMapError.invalid("The saved listening position is outside its speaker turn")
            }
        }
    }

    public func canonical(_ speaker: String) -> String {
        let key = SpeakerToolText.key(speaker)
        for group in aliases {
            if SpeakerToolText.key(group.name) == key || group.aliases.contains(where: { SpeakerToolText.key($0) == key }) {
                return group.name
            }
        }
        return speaker
    }

    public mutating func putAlias(_ input: SpeakerAliasGroup) throws {
        var group = input
        group.name = SpeakerToolText.clean(group.name)
        group.aliases = group.aliases.map(SpeakerToolText.clean)
        var next = self
        if let index = next.aliases.firstIndex(where: { $0.id == group.id }) {
            next.aliases[index] = group
        } else {
            next.aliases.append(group)
        }
        try next.validate()
        self = next
    }

    public mutating func saveSearch(name: String, query: SpeakerSearchQuery, replacing: Bool = false) throws {
        let cleaned = SpeakerToolText.clean(name)
        guard !cleaned.isEmpty, cleaned.count <= 100 else {
            throw SpeakerMapError.invalid("Enter a saved search name of 1 to 100 characters")
        }
        try query.validate()
        if let index = searches.firstIndex(where: { SpeakerToolText.key($0.name) == SpeakerToolText.key(cleaned) }) {
            guard replacing else {
                throw SpeakerMapError.invalid("A saved search already uses this name")
            }
            searches[index].query = query
        } else {
            searches.append(SavedSpeakerSearch(name: cleaned, query: query))
        }
    }

    public func summaries(map: SpeakerMapState) -> [SpeakerSearchSummary] {
        var names: [String: String] = [:]
        var groups: [String: [SpeakerTurn]] = [:]
        for turn in map.turns {
            let name = canonical(turn.speaker)
            let key = SpeakerToolText.key(name)
            if names[key] == nil { names[key] = name }
            groups[key, default: []].append(turn)
        }
        return groups.compactMap { key, turns -> SpeakerSearchSummary? in
            guard let name = names[key] else { return nil }
            return SpeakerSearchSummary(
                name: name,
                turnCount: turns.count,
                episodeCount: Set(turns.map { $0.trackID }).count,
                duration: turns.reduce(0) { $0 + $1.duration }
            )
        }.sorted {
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            if comparison == .orderedSame { return $0.id < $1.id }
            return comparison == .orderedAscending
        }
    }

    public func search(query: SpeakerSearchQuery, map: SpeakerMapState, tracks: [AudioTrack]) throws -> [SpeakerSearchResult] {
        try query.validate()
        let terms = try query.terms()
        let selected = Set(query.speakers.map { SpeakerToolText.key(canonical($0)) })
        var trackMap: [UUID: AudioTrack] = [:]
        var trackOrder: [UUID: Int] = [:]
        for (index, track) in tracks.enumerated() where trackMap[track.id] == nil {
            trackMap[track.id] = track
            trackOrder[track.id] = index
        }
        let show = SpeakerToolText.key(query.show)
        var results: [SpeakerSearchResult] = []
        for turn in SpeakerToolText.orderedTurns(map, tracks: tracks) {
            let speaker = canonical(turn.speaker)
            if !selected.isEmpty && !selected.contains(SpeakerToolText.key(speaker)) { continue }
            if let episode = query.episodeID, turn.trackID != episode { continue }
            let track = trackMap[turn.trackID]
            if !show.isEmpty {
                guard let track else { continue }
                let showText = SpeakerToolText.key([track.album ?? "", track.artist ?? ""].joined(separator: " "))
                if !showText.contains(show) { continue }
            }
            if turn.duration < query.minimumDuration { continue }
            let haystack = SpeakerToolText.key([speaker, turn.speaker, turn.text, track?.title ?? ""].joined(separator: " "))
            let matches = terms.allSatisfy { term in
                let found = haystack.contains(term.text)
                return term.excluded ? !found : found
            }
            if !matches { continue }
            var unavailable: String?
            if let track {
                if track.duration > 0, turn.end > track.duration {
                    unavailable = "This turn is beyond the end of the episode"
                }
            } else {
                unavailable = "Episode is no longer in the library"
            }
            results.append(SpeakerSearchResult(
                turn: turn,
                speaker: speaker,
                episodeTitle: track?.title ?? "Missing episode",
                unavailableReason: unavailable
            ))
        }
        if query.order == .library { return results }
        return results.enumerated().sorted { lhs, rhs in
            switch query.order {
            case .library:
                return lhs.offset < rhs.offset
            case .reverseLibrary:
                let left = trackOrder[lhs.element.turn.trackID] ?? Int.max
                let right = trackOrder[rhs.element.turn.trackID] ?? Int.max
                if left != right {
                    if left == Int.max { return false }
                    if right == Int.max { return true }
                    return left > right
                }
                return lhs.offset < rhs.offset
            case .longest:
                if lhs.element.turn.duration != rhs.element.turn.duration {
                    return lhs.element.turn.duration > rhs.element.turn.duration
                }
                return lhs.offset < rhs.offset
            case .shortest:
                if lhs.element.turn.duration != rhs.element.turn.duration {
                    return lhs.element.turn.duration < rhs.element.turn.duration
                }
                return lhs.offset < rhs.offset
            }
        }.map { $0.element }
    }

    public func playbackTurns(results: [SpeakerSearchResult], map: SpeakerMapState, includeContext: Bool) -> [SpeakerTurn] {
        var output: [SpeakerTurn] = []
        var seen = Set<UUID>()
        let grouped = Dictionary(grouping: map.turns, by: { $0.trackID }).mapValues { $0.sorted { $0.start < $1.start } }
        for result in results {
            var additions = [result.turn]
            if includeContext, let episode = grouped[result.turn.trackID],
               let index = episode.firstIndex(where: { $0.id == result.turn.id }), index > 0 {
                let previous = episode[index - 1]
                if previous.speakerKey != result.turn.speakerKey,
                   result.turn.start - previous.end <= 10 {
                    additions.insert(previous, at: 0)
                }
            }
            for turn in additions where seen.insert(turn.id).inserted {
                output.append(turn)
            }
        }
        return output
    }
}
