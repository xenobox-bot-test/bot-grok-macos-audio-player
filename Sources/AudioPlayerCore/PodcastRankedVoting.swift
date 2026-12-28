import Foundation

public struct PodcastRankedCandidate: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(id: UUID = UUID(), title: String = "", start: TimeInterval = 0, end: TimeInterval = 5) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
    }
}

public struct PodcastRankedBallot: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var voter: String
    public var choices: [UUID]

    public init(id: UUID = UUID(), voter: String, choices: [UUID]) {
        self.id = id
        self.voter = voter
        self.choices = choices
    }
}

public struct PodcastRankedTally: Equatable, Identifiable, Sendable {
    public var candidateID: UUID
    public var votes: Int
    public var id: UUID { candidateID }
}

public struct PodcastRankedRound: Equatable, Identifiable, Sendable {
    public var number: Int
    public var tallies: [PodcastRankedTally]
    public var exhausted: Int
    public var eliminated: UUID?
    public var winner: UUID?
    public var id: Int { number }

    public var activeVotes: Int {
        tallies.reduce(0) { $0 + $1.votes }
    }
}

public struct PodcastRankedVotingDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var candidates: [PodcastRankedCandidate]
    public var ballots: [PodcastRankedBallot]
    public var closed: Bool
    public var allowPartialBallots: Bool
}

public struct PodcastRankedVotingProject: AudioProject {
    public static let kindName = "podcast ranked voting"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var candidates: [PodcastRankedCandidate] = []
    public var ballots: [PodcastRankedBallot] = []
    public var closed = false
    public var allowPartialBallots = true
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var hasEntries: Bool {
        !candidates.isEmpty || !ballots.isEmpty
    }

    public var playbackSegments: [AudioToolSegment] {
        if closed, let winner = winner, let value = candidate(winner) {
            return ListenerTimelinePlayback.merged(audio: audio, ranges: [ListenerTimeRange(value.start, value.end)])
        }
        return ListenerTimelinePlayback.merged(
            audio: audio, ranges: candidates.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public func candidate(_ id: UUID) -> PodcastRankedCandidate? {
        candidates.first { $0.id == id }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard candidates.count <= 20, Set(candidates.map { $0.id }).count == candidates.count else {
            throw AudioToolError.invalid("Save up to 20 candidates with unique identifiers")
        }
        var titles = Set<String>()
        for value in candidates {
            try ListenerEntryValidation.text(value.title, label: "candidate title")
            try ListenerEntryValidation.range(start: value.start, end: value.end, audio: audio)
            guard titles.insert(value.title.lowercased()).inserted else {
                throw AudioToolError.invalid("Each candidate must have a different title")
            }
        }
        guard ballots.count <= 500, Set(ballots.map { $0.id }).count == ballots.count else {
            throw AudioToolError.invalid("Save up to 500 ballots with unique identifiers")
        }
        let ids = Set(candidates.map { $0.id })
        var voters = Set<String>()
        for ballot in ballots {
            try ListenerEntryValidation.text(ballot.voter, label: "listener name", limit: 100)
            guard voters.insert(ballot.voter.lowercased()).inserted else {
                throw AudioToolError.invalid("Each listener can submit only one ballot")
            }
            guard !ballot.choices.isEmpty, Set(ballot.choices).count == ballot.choices.count,
                  Set(ballot.choices).isSubset(of: ids) else {
                throw AudioToolError.invalid("Each ballot must rank existing candidates without repeating them")
            }
            guard allowPartialBallots || ballot.choices.count == candidates.count else {
                throw AudioToolError.invalid("This vote requires every ballot to rank all candidates")
            }
        }
        if closed {
            guard candidates.count >= 2, !ballots.isEmpty else {
                throw AudioToolError.invalid("A closed vote needs at least two candidates and one ballot")
            }
        }
    }

    public var rounds: [PodcastRankedRound] {
        guard !candidates.isEmpty, !ballots.isEmpty else { return [] }
        var remaining = candidates.map { $0.id }
        var result: [PodcastRankedRound] = []
        while !remaining.isEmpty {
            var counts: [UUID: Int] = [:]
            for id in remaining { counts[id] = 0 }
            let active = Set(remaining)
            var exhausted = 0
            for ballot in ballots {
                if let choice = ballot.choices.first(where: { active.contains($0) }) {
                    counts[choice, default: 0] += 1
                } else {
                    exhausted += 1
                }
            }
            let tallies = remaining.enumerated().sorted {
                let a = counts[$0.element, default: 0]
                let b = counts[$1.element, default: 0]
                return a == b ? $0.offset < $1.offset : a > b
            }.map { PodcastRankedTally(candidateID: $0.element, votes: counts[$0.element, default: 0]) }
            let activeVotes = ballots.count - exhausted
            var round = PodcastRankedRound(
                number: result.count + 1, tallies: tallies, exhausted: exhausted,
                eliminated: nil, winner: nil
            )
            guard activeVotes > 0, let leader = tallies.first, let last = tallies.last else {
                result.append(round)
                break
            }
            if leader.votes * 2 > activeVotes {
                round.winner = leader.candidateID
                result.append(round)
                break
            }
            round.eliminated = last.candidateID
            result.append(round)
            remaining.removeAll { $0 == last.candidateID }
        }
        return result
    }

    public var winner: UUID? {
        rounds.last?.winner
    }

    private func requireOpen() throws {
        guard !closed else {
            throw AudioToolError.invalid("Reopen voting before changing candidates or ballots")
        }
    }

    public mutating func saveCandidate(_ value: PodcastRankedCandidate) throws {
        try requireOpen()
        var cleaned = value
        cleaned.title = try AudioToolText.name(value.title, label: "candidate title")
        let saved = cleaned
        try change { next in
            if let index = next.candidates.firstIndex(where: { $0.id == saved.id }) {
                let previous = next.candidates[index]
                if previous.start != saved.start || previous.end != saved.end {
                    guard !next.ballots.contains(where: { $0.choices.contains(saved.id) }) else {
                        throw AudioToolError.invalid("Remove ballots for this candidate before changing its audio range")
                    }
                }
                next.candidates[index] = saved
            } else {
                guard next.allowPartialBallots || next.ballots.isEmpty else {
                    throw AudioToolError.invalid("Allow partial ballots or clear ballots before adding a candidate")
                }
                next.candidates.append(saved)
            }
        }
    }

    public mutating func removeCandidate(_ id: UUID, removeBallots: Bool = false) throws {
        try requireOpen()
        guard candidate(id) != nil else {
            throw AudioToolError.invalid("This candidate no longer exists")
        }
        try change { next in
            if removeBallots {
                next.ballots.removeAll { $0.choices.contains(id) }
            } else {
                guard !next.ballots.contains(where: { $0.choices.contains(id) }) else {
                    throw AudioToolError.invalid("This candidate appears on saved ballots")
                }
            }
            next.candidates.removeAll { $0.id == id }
        }
    }

    public mutating func saveBallot(voter: String, choices: [UUID]) throws {
        try requireOpen()
        guard candidates.count >= 2 else {
            throw AudioToolError.invalid("Add at least two candidates before voting")
        }
        let cleaned = try AudioToolText.name(voter, label: "listener name", limit: 100)
        try change { next in
            if let index = next.ballots.firstIndex(where: { $0.voter.lowercased() == cleaned.lowercased() }) {
                next.ballots[index].voter = cleaned
                next.ballots[index].choices = choices
            } else {
                next.ballots.append(PodcastRankedBallot(voter: cleaned, choices: choices))
            }
        }
    }

    public mutating func removeBallot(_ id: UUID) throws {
        try requireOpen()
        guard ballots.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This ballot no longer exists")
        }
        try change { $0.ballots.removeAll { $0.id == id } }
    }

    public mutating func clearBallots() throws {
        try requireOpen()
        try change { $0.ballots = [] }
    }

    public mutating func setPartialBallots(_ allowed: Bool) throws {
        try requireOpen()
        try change { $0.allowPartialBallots = allowed }
    }

    public mutating func closeVoting() throws {
        try requireOpen()
        guard candidates.count >= 2, !ballots.isEmpty else {
            throw AudioToolError.invalid("Add at least two candidates and one ballot before closing the vote")
        }
        try change { $0.closed = true }
    }

    public mutating func reopenVoting() throws {
        guard closed else {
            throw AudioToolError.invalid("Voting is already open")
        }
        try change { $0.closed = false }
    }

    public mutating func select(_ id: UUID) throws {
        guard let value = candidate(id) else {
            throw AudioToolError.invalid("This candidate no longer exists")
        }
        if closed, let winner = winner, winner != id {
            throw AudioToolError.invalid("Reopen voting to listen to other candidates")
        }
        try seekPlayback(to: value.start)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try requireOpen()
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = Set(next.candidates.filter { $0.end > next.audio.end }.map { $0.id })
                next.candidates.removeAll { removed.contains($0.id) }
                next.ballots.removeAll { ballot in ballot.choices.contains(where: { removed.contains($0) }) }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastRankedVotingDocument(
            format: "audio-player-podcast-ranked-voting", version: 1,
            candidates: candidates, ballots: ballots, closed: closed,
            allowPartialBallots: allowPartialBallots
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastRankedVotingDocument.self, from: data)
        guard document.format == "audio-player-podcast-ranked-voting", document.version == 1 else {
            throw AudioToolError.invalid("This ranked voting format or version is not supported")
        }
        var checked = self
        checked.candidates = document.candidates
        checked.ballots = document.ballots
        checked.closed = document.closed
        checked.allowPartialBallots = document.allowPartialBallots
        try checked.validate()

        try change { next in
            if replacing {
                var mapping: [UUID: UUID] = [:]
                next.candidates = document.candidates.map { original in
                    var value = original
                    value.id = UUID()
                    mapping[original.id] = value.id
                    return value
                }
                next.ballots = try document.ballots.map { original in
                    PodcastRankedBallot(voter: original.voter, choices: try original.choices.map { id in
                        guard let mapped = mapping[id] else {
                            throw AudioToolError.invalid("An imported ballot refers to a missing candidate")
                        }
                        return mapped
                    })
                }
                next.closed = document.closed
                next.allowPartialBallots = document.allowPartialBallots
                next.restart()
            } else {
                try next.requireOpen()
                var mapping: [UUID: UUID] = [:]
                for original in document.candidates {
                    if let existing = next.candidates.first(where: {
                        $0.title.lowercased() == original.title.lowercased()
                    }) {
                        guard existing.start == original.start && existing.end == original.end else {
                            throw AudioToolError.invalid("An imported candidate has the same title but a different audio range")
                        }
                        mapping[original.id] = existing.id
                    } else {
                        var value = original
                        value.id = UUID()
                        next.candidates.append(value)
                        mapping[original.id] = value.id
                    }
                }
                for original in document.ballots {
                    let choices = try original.choices.map { id -> UUID in
                        guard let mapped = mapping[id] else {
                            throw AudioToolError.invalid("An imported ballot refers to a missing candidate")
                        }
                        return mapped
                    }
                    next.ballots.append(PodcastRankedBallot(voter: original.voter, choices: choices))
                }
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["listener,rank,candidate,start_seconds,end_seconds"]
        for ballot in ballots {
            for (index, id) in ballot.choices.enumerated() {
                guard let value = candidate(id) else { continue }
                rows.append([
                    ballot.voter, String(index + 1), value.title,
                    String(value.start), String(value.end)
                ].map { ListenerCSV.field($0) }.joined(separator: ","))
            }
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastRankedVotingProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastRankedVotingProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        try body(&next)
        try next.validate()
        let segments = next.playbackSegments
        if previous != segments {
            if segments.isEmpty {
                next.timeline = ListenerTimelinePlayback()
            } else if previous.isEmpty || next.timeline.finished || next.timeline.position == previous.first?.start {
                next.timeline.restart(segments, audio: next.audio)
            } else {
                next.timeline.reconcile(segments, audio: next.audio)
            }
        }
        try next.validate()
        self = next
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "There are no candidate segments available")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the candidate segments")
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        try timeline.seek(to: position, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }
}
