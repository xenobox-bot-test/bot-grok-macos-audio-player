import Foundation

public enum ListeningTournamentSide: String, Codable, CaseIterable, Identifiable, Sendable {
    case first
    case second

    public var id: String { rawValue }
    public var title: String { self == .first ? "A" : "B" }
}

public enum ListeningExcerptPlacement: String, Codable, CaseIterable, Identifiable, Sendable {
    case beginning
    case middle
    case end

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .beginning: return "Beginning"
        case .middle: return "Middle"
        case .end: return "End"
        }
    }
}

public struct ListeningTournamentEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var trackID: UUID
    public var title: String
    public var artist: String
    public var alias: String

    public init(track: AudioTrack, number: Int) {
        self.id = UUID()
        self.trackID = track.id
        self.title = track.title
        self.artist = track.displayArtist
        self.alias = "Recording \(number)"
    }
}

public struct ListeningTournamentMatch: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var first: UUID?
    public var second: UUID?
    public var winner: UUID?
    public var isBye: Bool
    public var listened: [UUID]
    public var note: String

    public init() {
        self.id = UUID()
        self.first = nil
        self.second = nil
        self.winner = nil
        self.isBye = false
        self.listened = []
        self.note = ""
    }

    public var isReady: Bool {
        first != nil && second != nil && winner == nil
    }

    public func entryID(_ side: ListeningTournamentSide) -> UUID? {
        side == .first ? first : second
    }

    public var heardBoth: Bool {
        guard let first, let second else { return false }
        return listened.contains(first) && listened.contains(second)
    }
}

public struct ListeningTournament: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var entries: [ListeningTournamentEntry]
    public var rounds: [[ListeningTournamentMatch]]
    public var blind: Bool
    public var revealed: Bool
    public var requireListening: Bool
    public var excerptLength: TimeInterval
    public var placement: ListeningExcerptPlacement

    public init(name: String, tracks: [AudioTrack], blind: Bool = true, requireListening: Bool = true,
                excerptLength: TimeInterval = 30, placement: ListeningExcerptPlacement = .beginning) throws {
        let title = try AudioToolText.name(name, label: "tournament name")
        guard (2...32).contains(tracks.count) else {
            throw AudioToolError.invalid("Choose between 2 and 32 recordings")
        }
        guard Set(tracks.map(\.id)).count == tracks.count else {
            throw AudioToolError.invalid("Each recording can enter a tournament only once")
        }
        for track in tracks {
            try AudioToolSegment(track: track).validate()
        }
        guard excerptLength.isFinite, excerptLength >= 1, excerptLength <= 600 else {
            throw AudioToolError.invalid("Choose an excerpt length between 1 and 600 seconds")
        }
        self.id = UUID()
        self.name = title
        self.entries = tracks.enumerated().map { ListeningTournamentEntry(track: $0.element, number: $0.offset + 1) }
        self.rounds = []
        self.blind = blind
        self.revealed = false
        self.requireListening = requireListening
        self.excerptLength = excerptLength
        self.placement = placement
        buildBracket()
    }

    public var hidesIdentities: Bool { blind && !revealed }

    public var champion: ListeningTournamentEntry? {
        guard let winner = rounds.last?.first?.winner else { return nil }
        return entry(winner)
    }

    public var nextMatch: ListeningTournamentMatch? {
        for round in rounds {
            if let match = round.first(where: \.isReady) { return match }
        }
        return nil
    }

    public var decidedCount: Int {
        rounds.flatMap { $0 }.filter { $0.winner != nil && !$0.isBye }.count
    }

    public var requiredDecisionCount: Int { max(0, entries.count - 1) }

    public func entry(_ id: UUID?) -> ListeningTournamentEntry? {
        guard let id else { return nil }
        return entries.first { $0.id == id }
    }

    public func match(_ id: UUID) -> ListeningTournamentMatch? {
        for round in rounds {
            if let match = round.first(where: { $0.id == id }) { return match }
        }
        return nil
    }

    public func location(of matchID: UUID) -> (round: Int, index: Int)? {
        for (round, matches) in rounds.enumerated() {
            if let index = matches.firstIndex(where: { $0.id == matchID }) {
                return (round, index)
            }
        }
        return nil
    }

    public func roundTitle(_ index: Int) -> String {
        guard rounds.indices.contains(index) else { return "Round" }
        switch rounds[index].count {
        case 1: return "Final"
        case 2: return "Semifinals"
        case 4: return "Quarterfinals"
        default: return "Round \(index + 1)"
        }
    }

    public func displayName(_ entryID: UUID?) -> String {
        guard let entry = entry(entryID) else { return "Waiting for a winner" }
        return hidesIdentities ? entry.alias : entry.title
    }

    public mutating func buildBracket() {
        var size = 2
        while size < entries.count { size *= 2 }
        let byes = size - entries.count
        var firstRound: [ListeningTournamentMatch] = []
        var cursor = 0

        for slot in 0..<(size / 2) {
            var match = ListeningTournamentMatch()
            let isByeSlot = slot < byes
            if cursor < entries.count {
                match.first = entries[cursor].id
                cursor += 1
            }
            if isByeSlot {
                match.isBye = true
                match.winner = match.first
            } else if cursor < entries.count {
                match.second = entries[cursor].id
                cursor += 1
            }
            firstRound.append(match)
        }

        rounds = [firstRound]
        var count = firstRound.count / 2
        while count >= 1 {
            rounds.append((0..<count).map { _ in ListeningTournamentMatch() })
            count /= 2
        }
        for (index, match) in firstRound.enumerated() where match.isBye {
            if let winner = match.winner {
                advance(winner, round: 0, index: index)
            }
        }
    }

    private mutating func advance(_ winner: UUID, round: Int, index: Int) {
        guard round + 1 < rounds.count else { return }
        if index % 2 == 0 {
            rounds[round + 1][index / 2].first = winner
        } else {
            rounds[round + 1][index / 2].second = winner
        }
    }

    public mutating func markListened(matchID: UUID, entryID: UUID) throws {
        guard let location = location(of: matchID) else {
            throw AudioToolError.invalid("This match no longer exists")
        }
        let match = rounds[location.round][location.index]
        guard match.first == entryID || match.second == entryID else {
            throw AudioToolError.invalid("This recording is not part of the match")
        }
        if !match.listened.contains(entryID) {
            rounds[location.round][location.index].listened.append(entryID)
        }
    }

    public mutating func vote(matchID: UUID, winner: UUID, note: String = "") throws {
        guard let location = location(of: matchID) else {
            throw AudioToolError.invalid("This match no longer exists")
        }
        let match = rounds[location.round][location.index]
        guard match.isReady else {
            throw AudioToolError.invalid("This match is not waiting for a decision")
        }
        guard winner == match.first || winner == match.second else {
            throw AudioToolError.invalid("Choose one of the two recordings in this match")
        }
        if requireListening && !match.heardBoth {
            throw AudioToolError.invalid("Listen to both recordings before choosing a winner")
        }
        let cleaned = AudioToolText.clean(note)
        guard cleaned.count <= 2000 else {
            throw AudioToolError.invalid("A decision note can contain up to 2000 characters")
        }
        rounds[location.round][location.index].winner = winner
        rounds[location.round][location.index].note = cleaned
        advance(winner, round: location.round, index: location.index)
    }

    public mutating func reset(shuffle: Bool) {
        if shuffle { entries.shuffle() }
        for index in entries.indices {
            entries[index].alias = "Recording \(index + 1)"
        }
        revealed = false
        buildBracket()
    }

    public mutating func replaceAudio(entryID: UUID, with track: AudioTrack) throws {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else {
            throw AudioToolError.invalid("This tournament entry no longer exists")
        }
        guard !entries.contains(where: { $0.id != entryID && $0.trackID == track.id }) else {
            throw AudioToolError.invalid("This recording is already in the tournament")
        }
        try AudioToolSegment(track: track).validate()
        entries[index].trackID = track.id
        entries[index].title = track.title
        entries[index].artist = track.displayArtist
        for round in rounds.indices {
            for match in rounds[round].indices {
                rounds[round][match].listened.removeAll { $0 == entryID }
            }
        }
    }

    public func excerpt(for track: AudioTrack) throws -> AudioToolSegment {
        guard track.duration.isFinite, track.duration >= 0.1 else {
            throw AudioToolError.invalid("\(track.title) has no known duration")
        }
        let length = min(excerptLength, track.duration)
        let start: TimeInterval
        switch placement {
        case .beginning: start = 0
        case .middle: start = max(0, (track.duration - length) / 2)
        case .end: start = max(0, track.duration - length)
        }
        let segment = AudioToolSegment(track: track, start: start, end: min(track.duration, start + length))
        try segment.validate()
        return segment
    }

    public func validate() throws {
        _ = try AudioToolText.name(name, label: "tournament name")
        guard (2...32).contains(entries.count),
              Set(entries.map(\.id)).count == entries.count,
              Set(entries.map(\.trackID)).count == entries.count else {
            throw AudioToolError.invalid("The tournament entries are invalid")
        }
        guard excerptLength.isFinite, excerptLength >= 1, excerptLength <= 600 else {
            throw AudioToolError.invalid("Choose an excerpt length between 1 and 600 seconds")
        }
        var size = 2
        while size < entries.count { size *= 2 }
        var expected = size / 2
        var roundIndex = 0
        let entryIDs = Set(entries.map(\.id))
        var matchIDs = Set<UUID>()

        while expected >= 1 {
            guard rounds.indices.contains(roundIndex), rounds[roundIndex].count == expected else {
                throw AudioToolError.invalid("The tournament bracket is incomplete")
            }
            for (index, match) in rounds[roundIndex].enumerated() {
                guard matchIDs.insert(match.id).inserted, match.note.count <= 2000 else {
                    throw AudioToolError.invalid("The tournament contains an invalid match")
                }
                for value in [match.first, match.second, match.winner].compactMap({ $0 }) {
                    guard entryIDs.contains(value) else {
                        throw AudioToolError.invalid("A match refers to a missing recording")
                    }
                }
                if let first = match.first, first == match.second {
                    throw AudioToolError.invalid("A recording cannot compete against itself")
                }
                if let winner = match.winner {
                    guard winner == match.first || winner == match.second else {
                        throw AudioToolError.invalid("A match winner is not one of its recordings")
                    }
                }
                guard match.listened.allSatisfy({ $0 == match.first || $0 == match.second }) else {
                    throw AudioToolError.invalid("A match contains invalid listening progress")
                }
                if roundIndex > 0 {
                    let previous = rounds[roundIndex - 1]
                    guard match.first == previous[index * 2].winner,
                          match.second == previous[index * 2 + 1].winner else {
                        throw AudioToolError.invalid("The tournament bracket does not match its previous round")
                    }
                }
            }
            expected /= 2
            roundIndex += 1
        }
        guard rounds.count == roundIndex else {
            throw AudioToolError.invalid("The tournament has unexpected rounds")
        }
        let initial = rounds[0].flatMap { [$0.first, $0.second].compactMap { $0 } }
        guard initial.count == entries.count, Set(initial) == entryIDs else {
            throw AudioToolError.invalid("The first round does not contain every recording")
        }
    }

    public func report() -> String {
        var lines = ["# \(name)", ""]
        if let champion {
            lines.append("Winner: \(displayName(champion.id))")
        } else {
            lines.append("Progress: \(decidedCount) of \(requiredDecisionCount) decisions")
        }
        for (index, round) in rounds.enumerated() {
            lines.append(contentsOf: ["", "## \(roundTitle(index))", ""])
            for match in round {
                if match.isBye {
                    lines.append("- \(displayName(match.first)) advanced without a match")
                } else {
                    var line = "- \(displayName(match.first)) versus \(displayName(match.second))"
                    if let winner = match.winner {
                        line += ". Winner: \(displayName(winner))"
                    } else {
                        line += ". Not decided"
                    }
                    lines.append(line)
                    if !match.note.isEmpty {
                        for noteLine in match.note.components(separatedBy: .newlines) {
                            lines.append("  \(noteLine)")
                        }
                    }
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public struct ListeningTournamentState: StudyPersistedState {
    public var tournaments: [ListeningTournament] = []
    public var selectedID: UUID? = nil

    public init() {}

    public var selected: ListeningTournament? {
        tournaments.first { $0.id == selectedID }
    }

    public func validate() throws {
        guard tournaments.count <= 100, Set(tournaments.map(\.id)).count == tournaments.count else {
            throw AudioToolError.invalid("You can save up to 100 tournaments with unique identifiers")
        }
        for tournament in tournaments { try tournament.validate() }
        if let selectedID, !tournaments.contains(where: { $0.id == selectedID }) {
            throw AudioToolError.invalid("The selected tournament no longer exists")
        }
    }
}
