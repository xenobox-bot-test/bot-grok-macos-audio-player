import Foundation

public enum PodcastJigsawPhase: String, Codable, CaseIterable, Identifiable, Sendable {
    case preparing
    case playing
    case solved

    public var id: String { rawValue }
}

public struct PodcastJigsawPiece: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var clue: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(id: UUID = UUID(), title: String = "", clue: String = "",
                start: TimeInterval = 0, end: TimeInterval = 5) {
        self.id = id
        self.title = title
        self.clue = clue
        self.start = start
        self.end = end
    }
}

public struct PodcastJigsawRound: Codable, Equatable, Sendable {
    public var order: [UUID] = []
    public var locked: [UUID] = []
    public var moves = 0
    public var failedChecks = 0
    public var hints = 0
    public var checked = false

    public init() {}

    public var score: Int {
        max(0, 100 - failedChecks * 10 - hints * 15)
    }
}

public struct PodcastJigsawResult: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var player: String
    public var pieceCount: Int
    public var moves: Int
    public var failedChecks: Int
    public var hints: Int
    public var score: Int
}

public struct PodcastJigsawDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var pieces: [PodcastJigsawPiece]
    public var phase: PodcastJigsawPhase
    public var round: PodcastJigsawRound
    public var playerName: String
    public var results: [PodcastJigsawResult]
}

public struct PodcastAudioJigsawProject: AudioProject {
    public static let kindName = "podcast audio jigsaw"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var pieces: [PodcastJigsawPiece] = []
    public var phase = PodcastJigsawPhase.preparing
    public var round = PodcastJigsawRound()
    public var playerName = "Listener"
    public var results: [PodcastJigsawResult] = []
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func piece(_ id: UUID) -> PodcastJigsawPiece? {
        pieces.first { $0.id == id }
    }

    public var displayedPieces: [PodcastJigsawPiece] {
        phase == .preparing ? pieces : round.order.compactMap { piece($0) }
    }

    public var correctCount: Int {
        guard phase != .preparing else { return 0 }
        return zip(round.order, pieces).filter { $0.0 == $0.1.id }.count
    }

    public var bestScore: Int? {
        results.map { $0.score }.max()
    }

    public var leaderboard: [PodcastJigsawResult] {
        results.enumerated().sorted {
            if $0.element.score != $1.element.score {
                return $0.element.score > $1.element.score
            }
            if $0.element.moves != $1.element.moves {
                return $0.element.moves < $1.element.moves
            }
            return $0.offset < $1.offset
        }.map { $0.element }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: pieces.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        try ListenerEntryValidation.text(playerName, label: "player name", limit: 100)
        guard pieces.count <= 100, Set(pieces.map { $0.id }).count == pieces.count else {
            throw AudioToolError.invalid("Save up to 100 puzzle pieces with unique identifiers")
        }
        var titles = Set<String>()
        for (index, value) in pieces.enumerated() {
            try ListenerEntryValidation.text(value.title, label: "piece title", limit: 200)
            try ListenerEntryValidation.note(value.clue)
            try ListenerEntryValidation.range(start: value.start, end: value.end, audio: audio)
            guard titles.insert(value.title.lowercased()).inserted else {
                throw AudioToolError.invalid("Each puzzle piece must have a different title")
            }
            if index > 0 && pieces[index - 1].end > value.start {
                throw AudioToolError.invalid("Puzzle pieces must be in time order and cannot overlap")
            }
        }
        if phase == .preparing {
            guard round == PodcastJigsawRound() else {
                throw AudioToolError.invalid("A puzzle that has not started cannot contain a round")
            }
        } else {
            let ids = Set(pieces.map { $0.id })
            guard pieces.count >= 2, round.order.count == pieces.count,
                  Set(round.order) == ids else {
                throw AudioToolError.invalid("A puzzle round must contain every piece exactly once")
            }
            guard Set(round.locked).count == round.locked.count,
                  Set(round.locked).isSubset(of: ids) else {
                throw AudioToolError.invalid("Locked puzzle pieces are invalid")
            }
            for (index, id) in round.order.enumerated() where round.locked.contains(id) {
                guard pieces[index].id == id else {
                    throw AudioToolError.invalid("A locked puzzle piece must be in its correct position")
                }
            }
            guard (0...100_000).contains(round.moves),
                  (0...100_000).contains(round.failedChecks),
                  (0...100).contains(round.hints) else {
                throw AudioToolError.invalid("The puzzle round contains invalid counters")
            }
            let solved = round.order == pieces.map { $0.id }
            if phase == .solved {
                guard solved else {
                    throw AudioToolError.invalid("A solved puzzle must have every piece in order")
                }
            }
        }
        guard results.count <= 100, Set(results.map { $0.id }).count == results.count else {
            throw AudioToolError.invalid("Save up to 100 puzzle results with unique identifiers")
        }
        for result in results {
            try ListenerEntryValidation.text(result.player, label: "player name", limit: 100)
            guard (2...100).contains(result.pieceCount),
                  (0...100_000).contains(result.moves),
                  (0...100_000).contains(result.failedChecks),
                  (0...100).contains(result.hints),
                  result.score == max(0, 100 - result.failedChecks * 10 - result.hints * 15) else {
                throw AudioToolError.invalid("A saved puzzle result is invalid")
            }
        }
    }

    private func requirePreparing() throws {
        guard phase == .preparing else {
            throw AudioToolError.invalid("Return to editing before changing puzzle pieces")
        }
    }

    private func requirePlaying() throws {
        guard phase == .playing else {
            throw AudioToolError.invalid("Start a puzzle round first")
        }
    }

    private static func sorted(_ values: [PodcastJigsawPiece]) -> [PodcastJigsawPiece] {
        values.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
    }

    public mutating func save(_ value: PodcastJigsawPiece) throws {
        try requirePreparing()
        var cleaned = value
        cleaned.title = try AudioToolText.name(value.title, label: "piece title", limit: 200)
        cleaned.clue = AudioToolText.clean(value.clue)
        try ListenerEntryValidation.note(cleaned.clue)
        try ListenerEntryValidation.range(start: cleaned.start, end: cleaned.end, audio: audio)
        let saved = cleaned
        try change { next in
            if let index = next.pieces.firstIndex(where: { $0.id == saved.id }) {
                next.pieces[index] = saved
            } else {
                next.pieces.append(saved)
            }
            next.pieces = Self.sorted(next.pieces)
        }
    }

    public mutating func remove(_ id: UUID) throws {
        try requirePreparing()
        guard piece(id) != nil else {
            throw AudioToolError.invalid("This puzzle piece no longer exists")
        }
        try change { $0.pieces.removeAll { $0.id == id } }
    }

    public mutating func generatePieces(count: Int) throws {
        try requirePreparing()
        guard pieces.isEmpty else {
            throw AudioToolError.invalid("Generate pieces only for an empty puzzle")
        }
        guard (2...20).contains(count) else {
            throw AudioToolError.invalid("Generate between 2 and 20 puzzle pieces")
        }
        let length = audio.duration / Double(count)
        guard length >= 0.1 else {
            throw AudioToolError.invalid("The episode is too short for this many puzzle pieces")
        }
        var labels = Array("ABCDEFGHIJKLMNOPQRST".prefix(count)).map { String($0) }
        for index in stride(from: count - 1, through: 1, by: -1) {
            labels.swapAt(index, (index * 7 + 3) % (index + 1))
        }
        try change { next in
            for index in 0..<count {
                let start = next.audio.start + length * Double(index)
                let end = index == count - 1 ? next.audio.end : next.audio.start + length * Double(index + 1)
                next.pieces.append(PodcastJigsawPiece(title: "Piece \(labels[index])", start: start, end: end))
            }
        }
    }

    public mutating func startRound(player: String, seed: UInt64) throws {
        guard phase != .playing else {
            throw AudioToolError.invalid("Finish or leave the current round before starting another")
        }
        guard pieces.count >= 2 else {
            throw AudioToolError.invalid("Add at least two puzzle pieces before starting")
        }
        let cleaned = try AudioToolText.name(player, label: "player name", limit: 100)
        try change { next in
            var order = next.pieces.map { $0.id }
            var state = seed
            for offset in stride(from: order.count - 1, through: 1, by: -1) {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let other = Int((state >> 32) % UInt64(offset + 1))
                order.swapAt(offset, other)
            }
            if order == next.pieces.map({ $0.id }) {
                let first = order.removeFirst()
                order.append(first)
            }
            next.playerName = cleaned
            next.round = PodcastJigsawRound()
            next.round.order = order
            next.phase = .playing
        }
    }

    private mutating func finishIfSolved() {
        guard phase == .playing, round.order == pieces.map({ $0.id }) else { return }
        phase = .solved
        round.checked = true
        results.append(PodcastJigsawResult(
            id: UUID(), player: playerName, pieceCount: pieces.count,
            moves: round.moves, failedChecks: round.failedChecks,
            hints: round.hints, score: round.score
        ))
        if results.count > 100 {
            results.removeFirst(results.count - 100)
        }
    }

    public mutating func swap(_ first: UUID, with second: UUID) throws {
        try requirePlaying()
        guard first != second else {
            throw AudioToolError.invalid("Choose two different puzzle pieces")
        }
        guard let a = round.order.firstIndex(of: first),
              let b = round.order.firstIndex(of: second) else {
            throw AudioToolError.invalid("This puzzle piece no longer exists")
        }
        guard !round.locked.contains(first), !round.locked.contains(second) else {
            throw AudioToolError.invalid("Pieces placed by a hint cannot be moved")
        }
        try change { next in
            next.round.order.swapAt(a, b)
            next.round.moves += 1
            next.round.checked = false
        }
    }

    public mutating func move(_ id: UUID, by offset: Int) throws {
        try requirePlaying()
        guard offset == -1 || offset == 1 else {
            throw AudioToolError.invalid("Move a puzzle piece one position at a time")
        }
        guard let index = round.order.firstIndex(of: id) else {
            throw AudioToolError.invalid("This puzzle piece no longer exists")
        }
        let destination = index + offset
        guard round.order.indices.contains(destination) else {
            throw AudioToolError.invalid("This puzzle piece cannot move further in that direction")
        }
        try swap(id, with: round.order[destination])
    }

    @discardableResult
    public mutating func checkOrder() throws -> Int {
        try requirePlaying()
        let correct = correctCount
        try change { next in
            next.round.checked = true
            if correct == next.pieces.count {
                next.finishIfSolved()
            } else {
                next.round.failedChecks += 1
            }
        }
        return correct
    }

    public mutating func useHint() throws {
        try requirePlaying()
        guard let index = pieces.indices.first(where: { round.order[$0] != pieces[$0].id }) else {
            throw AudioToolError.invalid("Every puzzle piece is already in the correct position")
        }
        let target = pieces[index].id
        guard let source = round.order.firstIndex(of: target) else {
            throw AudioToolError.invalid("This puzzle piece no longer exists")
        }
        try change { next in
            next.round.order.swapAt(index, source)
            next.round.locked.append(target)
            next.round.hints += 1
            next.round.checked = false
            next.finishIfSolved()
        }
    }

    public mutating func returnToEditing() throws {
        try change { next in
            next.phase = .preparing
            next.round = PodcastJigsawRound()
        }
    }

    public mutating func clearResults() throws {
        try change { $0.results = [] }
    }

    public mutating func select(_ id: UUID) throws {
        guard let value = piece(id) else {
            throw AudioToolError.invalid("This puzzle piece no longer exists")
        }
        try seekPlayback(to: value.start)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = next.pieces.contains { $0.end > next.audio.end }
                if removed && next.phase != .preparing {
                    throw AudioToolError.invalid("Return to editing before removing puzzle pieces beyond the end")
                }
                next.pieces.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastJigsawDocument(
            format: "audio-player-podcast-audio-jigsaw", version: 1,
            pieces: pieces, phase: phase, round: round,
            playerName: playerName, results: results
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastJigsawDocument.self, from: data)
        guard document.format == "audio-player-podcast-audio-jigsaw", document.version == 1 else {
            throw AudioToolError.invalid("This audio jigsaw format or version is not supported")
        }
        var imported = self
        imported.pieces = document.pieces
        imported.phase = document.phase
        imported.round = document.round
        imported.playerName = document.playerName
        imported.results = document.results
        try imported.validate()

        var mapping: [UUID: UUID] = [:]
        for value in document.pieces { mapping[value.id] = UUID() }
        let ids = mapping
        func mapped(_ id: UUID) throws -> UUID {
            guard let value = ids[id] else {
                throw AudioToolError.invalid("An imported puzzle round refers to a missing piece")
            }
            return value
        }
        let newPieces = try document.pieces.map { original -> PodcastJigsawPiece in
            var value = original
            value.id = try mapped(original.id)
            return value
        }
        var newRound = document.round
        newRound.order = try document.round.order.map { try mapped($0) }
        newRound.locked = try document.round.locked.map { try mapped($0) }
        let importedRound = newRound
        let newResults = document.results.map { original -> PodcastJigsawResult in
            var value = original
            value.id = UUID()
            return value
        }
        try change { next in
            if replacing {
                next.pieces = newPieces
                next.phase = document.phase
                next.round = importedRound
                next.playerName = document.playerName
                next.results = newResults
                next.restart()
            } else {
                try next.requirePreparing()
                next.pieces = Self.sorted(next.pieces + newPieces)
                next.results += newResults
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["display_position,piece,start_seconds,end_seconds,clue,locked"]
        for (index, value) in displayedPieces.enumerated() {
            let reveal = phase != .playing
            rows.append([
                String(index + 1), value.title,
                reveal ? String(value.start) : "",
                reveal ? String(value.end) : "",
                value.clue,
                round.locked.contains(value.id) ? "yes" : "no"
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastAudioJigsawProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastAudioJigsawProject) throws -> Void) throws {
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
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "There are no puzzle pieces available")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the puzzle pieces")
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
