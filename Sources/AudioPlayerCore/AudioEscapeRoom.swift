import Foundation

public enum EscapeRoomPhase: String, Codable, CaseIterable, Sendable {
    case authoring
    case playing
    case escaped
    case lockedOut

    public var title: String {
        switch self {
        case .authoring: return "Authoring"
        case .playing: return "Playing"
        case .escaped: return "Escaped"
        case .lockedOut: return "Locked Out"
        }
    }
}

public enum EscapePuzzleOutcome: String, Codable, Sendable {
    case pending
    case solved
    case skipped
}

public struct EscapePuzzle: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var room: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var question: String
    public var answer: String
    public var alternatives: [String]
    public var hint: String
    public var prerequisites: [UUID]
    public var requiredKey: String
    public var grantsKey: String
    public var points: Int

    public init(id: UUID = UUID(), title: String = "", room: String = "Entrance",
                start: TimeInterval = 0, end: TimeInterval = 5, question: String = "",
                answer: String = "", alternatives: [String] = [], hint: String = "",
                prerequisites: [UUID] = [], requiredKey: String = "", grantsKey: String = "",
                points: Int = 100) {
        self.id = id
        self.title = title
        self.room = room
        self.start = start
        self.end = end
        self.question = question
        self.answer = answer
        self.alternatives = alternatives
        self.hint = hint
        self.prerequisites = prerequisites
        self.requiredKey = requiredKey
        self.grantsKey = grantsKey
        self.points = points
    }

    public static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive],
                      locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    public func cleaned() -> EscapePuzzle {
        var value = self
        value.title = AudioToolText.clean(title)
        value.room = AudioToolText.clean(room)
        value.question = AudioToolText.clean(question)
        value.answer = AudioToolText.clean(answer)
        value.alternatives = alternatives.map { AudioToolText.clean($0) }.filter { !$0.isEmpty }
        value.hint = AudioToolText.clean(hint)
        value.requiredKey = AudioToolText.clean(requiredKey)
        value.grantsKey = AudioToolText.clean(grantsKey)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "puzzle title", limit: 200)
        try ListenerEntryValidation.text(room, label: "room", limit: 100)
        try ListenerEntryValidation.text(question, label: "question", limit: 1000)
        try ListenerEntryValidation.text(answer, label: "answer", limit: 200)
        try ListenerEntryValidation.note(hint, limit: 1000)
        try ListenerEntryValidation.note(requiredKey, limit: 100)
        try ListenerEntryValidation.note(grantsKey, limit: 100)
        guard (10...1000).contains(points) else {
            throw AudioToolError.invalid("Puzzle points must be between 10 and 1000")
        }
        guard alternatives.count <= 10 else {
            throw AudioToolError.invalid("Add up to 10 alternative answers")
        }
        var seen = Set([Self.normalized(answer)])
        for alternative in alternatives {
            try ListenerEntryValidation.text(alternative, label: "alternative answer", limit: 200)
            guard seen.insert(Self.normalized(alternative)).inserted else {
                throw AudioToolError.invalid("Accepted answers must be different from each other")
            }
        }
        guard Set(prerequisites).count == prerequisites.count, !prerequisites.contains(id) else {
            throw AudioToolError.invalid("A puzzle cannot require itself or repeat a prerequisite")
        }
    }

    public func accepts(_ response: String) -> Bool {
        let value = Self.normalized(response)
        guard !value.isEmpty else { return false }
        return ([answer] + alternatives).contains { Self.normalized($0) == value }
    }
}

public struct EscapePuzzleProgress: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var wrongAttempts: Int
    public var hintUsed: Bool
    public var outcome: EscapePuzzleOutcome

    public init(id: UUID, wrongAttempts: Int = 0, hintUsed: Bool = false,
                outcome: EscapePuzzleOutcome = .pending) {
        self.id = id
        self.wrongAttempts = wrongAttempts
        self.hintUsed = hintUsed
        self.outcome = outcome
    }
}

public struct EscapeRound: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var score: Int
    public var maximum: Int
    public var mistakes: Int
    public var escaped: Bool

    public init(id: UUID = UUID(), score: Int, maximum: Int, mistakes: Int, escaped: Bool) {
        self.id = id
        self.score = score
        self.maximum = maximum
        self.mistakes = mistakes
        self.escaped = escaped
    }
}

public struct EscapeRoomDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var mistakeLimit: Int
    public var puzzles: [EscapePuzzle]
}

public struct AudioEscapeRoomProject: AudioProject {
    public static let kindName = "audio escape room"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var puzzles: [EscapePuzzle] = []
    public var progress: [EscapePuzzleProgress] = []
    public var phase = EscapeRoomPhase.authoring
    public var mistakeLimit = 5
    public var rounds: [EscapeRound] = []
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard (1...20).contains(mistakeLimit) else {
            throw AudioToolError.invalid("The mistake limit must be between 1 and 20")
        }
        guard puzzles.count <= 200, Set(puzzles.map { $0.id }).count == puzzles.count else {
            throw AudioToolError.invalid("Save up to 200 puzzles with unique identifiers")
        }
        let ids = Set(puzzles.map { $0.id })
        var granted = Set<String>()
        for puzzle in puzzles {
            try puzzle.validate(audio: audio)
            guard puzzle.prerequisites.allSatisfy({ ids.contains($0) }) else {
                throw AudioToolError.invalid("\(puzzle.title) refers to a puzzle that does not exist")
            }
            if !puzzle.grantsKey.isEmpty {
                guard granted.insert(EscapePuzzle.normalized(puzzle.grantsKey)).inserted else {
                    throw AudioToolError.invalid("Only one puzzle can award the key \(puzzle.grantsKey)")
                }
            }
        }
        for puzzle in puzzles where !puzzle.requiredKey.isEmpty {
            guard granted.contains(EscapePuzzle.normalized(puzzle.requiredKey)) else {
                throw AudioToolError.invalid("No puzzle awards the key \(puzzle.requiredKey)")
            }
        }
        var completed = Set<UUID>()
        var keys = Set<String>()
        var changed = true
        while changed {
            changed = false
            for puzzle in puzzles where !completed.contains(puzzle.id) {
                let ready = puzzle.prerequisites.allSatisfy { completed.contains($0) }
                let keyReady = puzzle.requiredKey.isEmpty || keys.contains(EscapePuzzle.normalized(puzzle.requiredKey))
                if ready && keyReady {
                    completed.insert(puzzle.id)
                    if !puzzle.grantsKey.isEmpty { keys.insert(EscapePuzzle.normalized(puzzle.grantsKey)) }
                    changed = true
                }
            }
        }
        if let blocked = puzzles.first(where: { !completed.contains($0.id) }) {
            throw AudioToolError.invalid("\(blocked.title) cannot be unlocked because its requirements form a cycle")
        }
        for index in puzzles.indices.dropFirst() {
            guard puzzles[index - 1].start <= puzzles[index].start else {
                throw AudioToolError.invalid("Puzzles must be in time order")
            }
        }
        if phase == .authoring {
            guard progress.isEmpty else {
                throw AudioToolError.invalid("An escape room being edited cannot contain active progress")
            }
        } else {
            guard !puzzles.isEmpty, progress.count == puzzles.count,
                  Set(progress.map { $0.id }) == ids else {
                throw AudioToolError.invalid("The saved game does not match the escape room puzzles")
            }
            for entry in progress {
                guard (0...20).contains(entry.wrongAttempts) else {
                    throw AudioToolError.invalid("The saved attempt count is invalid")
                }
                if entry.hintUsed {
                    guard let puzzle = puzzles.first(where: { $0.id == entry.id }), !puzzle.hint.isEmpty else {
                        throw AudioToolError.invalid("The saved game reveals a missing hint")
                    }
                }
                guard let puzzle = puzzles.first(where: { $0.id == entry.id }) else {
                    throw AudioToolError.invalid("The saved game refers to a missing puzzle")
                }
                if entry.outcome != .pending || entry.wrongAttempts > 0 || entry.hintUsed {
                    guard isUnlocked(puzzle) else {
                        throw AudioToolError.invalid("The saved game contains progress on a locked puzzle")
                    }
                }
            }
            guard mistakes <= mistakeLimit else {
                throw AudioToolError.invalid("The saved game exceeds its mistake limit")
            }
            let allDone = progress.allSatisfy { $0.outcome != .pending }
            switch phase {
            case .playing:
                guard !allDone, mistakes < mistakeLimit else {
                    throw AudioToolError.invalid("The saved game should already have ended")
                }
            case .escaped:
                guard allDone, mistakes < mistakeLimit else {
                    throw AudioToolError.invalid("The saved escape is inconsistent")
                }
            case .lockedOut:
                guard !allDone, mistakes == mistakeLimit else {
                    throw AudioToolError.invalid("The saved lockout is inconsistent")
                }
            case .authoring:
                break
            }
        }
        guard rounds.count <= 50, Set(rounds.map { $0.id }).count == rounds.count else {
            throw AudioToolError.invalid("Save up to 50 escape room rounds")
        }
        for round in rounds {
            guard round.maximum >= 0, round.maximum <= 200_000,
                  round.score >= 0, round.score <= round.maximum,
                  (0...20).contains(round.mistakes) else {
                throw AudioToolError.invalid("A saved escape room result is invalid")
            }
        }
    }

    public func state(of puzzleID: UUID) -> EscapePuzzleProgress {
        progress.first(where: { $0.id == puzzleID }) ?? EscapePuzzleProgress(id: puzzleID)
    }

    public var inventory: [String] {
        let done = Set(progress.filter { $0.outcome != .pending }.map { $0.id })
        return puzzles.filter { done.contains($0.id) && !$0.grantsKey.isEmpty }.map { $0.grantsKey }
    }

    public func isUnlocked(_ puzzle: EscapePuzzle) -> Bool {
        let done = Set(progress.filter { $0.outcome != .pending }.map { $0.id })
        guard puzzle.prerequisites.allSatisfy({ done.contains($0) }) else { return false }
        if puzzle.requiredKey.isEmpty { return true }
        let required = EscapePuzzle.normalized(puzzle.requiredKey)
        return inventory.contains { EscapePuzzle.normalized($0) == required }
    }

    public var availablePuzzles: [EscapePuzzle] {
        guard phase == .playing else { return [] }
        return puzzles.filter { isUnlocked($0) && state(of: $0.id).outcome == .pending }
    }

    public var mistakes: Int {
        progress.reduce(0) { $0 + $1.wrongAttempts }
    }

    public var maximumScore: Int {
        puzzles.reduce(0) { $0 + $1.points }
    }

    public func earnedPoints(_ puzzle: EscapePuzzle) -> Int {
        let entry = state(of: puzzle.id)
        guard entry.outcome == .solved else { return 0 }
        let penalty = entry.wrongAttempts * 10 + (entry.hintUsed ? puzzle.points / 4 : 0)
        return max(0, puzzle.points - penalty)
    }

    public var score: Int {
        puzzles.reduce(0) { $0 + earnedPoints($1) }
    }

    public var playbackSegments: [AudioToolSegment] {
        let selected: [EscapePuzzle]
        switch phase {
        case .authoring, .escaped:
            selected = puzzles
        case .playing:
            selected = availablePuzzles
        case .lockedOut:
            selected = []
        }
        return ListenerTimelinePlayback.merged(
            audio: audio, ranges: selected.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout AudioEscapeRoomProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.puzzles = next.puzzles.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of puzzleID: UUID) throws -> Int {
        guard let index = puzzles.firstIndex(where: { $0.id == puzzleID }) else {
            throw AudioToolError.invalid("This puzzle no longer exists")
        }
        return index
    }

    private func requireAuthoring() throws {
        guard phase == .authoring else {
            throw AudioToolError.invalid("Return to authoring before changing the escape room")
        }
    }

    public mutating func save(_ puzzle: EscapePuzzle) throws {
        try requireAuthoring()
        let value = puzzle.cleaned()
        try change { next in
            if let index = next.puzzles.firstIndex(where: { $0.id == value.id }) {
                next.puzzles[index] = value
            } else {
                next.puzzles.append(value)
            }
        }
    }

    public func dependents(of roots: Set<UUID>) -> Set<UUID> {
        var removed = roots
        var changed = true
        while changed {
            changed = false
            let lostKeys = Set(puzzles.filter { removed.contains($0.id) && !$0.grantsKey.isEmpty }
                .map { EscapePuzzle.normalized($0.grantsKey) })
            for puzzle in puzzles where !removed.contains(puzzle.id) {
                let needsRemoved = puzzle.prerequisites.contains { removed.contains($0) }
                let needsKey = !puzzle.requiredKey.isEmpty &&
                    lostKeys.contains(EscapePuzzle.normalized(puzzle.requiredKey))
                if needsRemoved || needsKey {
                    removed.insert(puzzle.id)
                    changed = true
                }
            }
        }
        return removed
    }

    public mutating func remove(_ puzzleID: UUID, includingDependents: Bool = false) throws {
        try requireAuthoring()
        let index = try index(of: puzzleID)
        let affected = dependents(of: [puzzleID])
        if affected.count > 1 && !includingDependents {
            throw AudioToolError.invalid("Other puzzles depend on \(puzzles[index].title). Remove its dependent puzzles as well")
        }
        try change { next in
            next.puzzles.removeAll { affected.contains($0.id) }
        }
    }

    public mutating func setMistakeLimit(_ limit: Int) throws {
        try requireAuthoring()
        try change { $0.mistakeLimit = limit }
    }

    public mutating func startGame() throws {
        try requireAuthoring()
        guard !puzzles.isEmpty else {
            throw AudioToolError.invalid("Add at least one puzzle before starting the game")
        }
        try change { next in
            next.phase = .playing
            next.progress = next.puzzles.map { EscapePuzzleProgress(id: $0.id) }
            next.restart()
        }
    }

    private func activeProgressIndex(_ puzzleID: UUID) throws -> Int {
        guard phase == .playing else {
            throw AudioToolError.invalid("Start a game before answering puzzles")
        }
        let puzzle = puzzles[try index(of: puzzleID)]
        guard isUnlocked(puzzle) else {
            throw AudioToolError.invalid("This puzzle is still locked")
        }
        guard let index = progress.firstIndex(where: { $0.id == puzzleID }) else {
            throw AudioToolError.invalid("The game progress for this puzzle is missing")
        }
        guard progress[index].outcome == .pending else {
            throw AudioToolError.invalid("This puzzle is already complete")
        }
        return index
    }

    private mutating func settle() {
        guard phase == .playing else { return }
        if mistakes >= mistakeLimit {
            phase = .lockedOut
        } else if progress.allSatisfy({ $0.outcome != .pending }) {
            phase = .escaped
        } else {
            return
        }
        rounds.append(EscapeRound(score: score, maximum: maximumScore,
                                  mistakes: mistakes, escaped: phase == .escaped))
        if rounds.count > 50 {
            rounds.removeFirst(rounds.count - 50)
        }
    }

    public mutating func submit(_ response: String, for puzzleID: UUID) throws {
        let progressIndex = try activeProgressIndex(puzzleID)
        let response = AudioToolText.clean(response)
        try ListenerEntryValidation.text(response, label: "answer", limit: 200)
        let puzzle = puzzles[try index(of: puzzleID)]
        try change { next in
            if puzzle.accepts(response) {
                next.progress[progressIndex].outcome = .solved
            } else {
                next.progress[progressIndex].wrongAttempts += 1
            }
            next.settle()
            if next.playbackSegments.isEmpty == false,
               !next.playbackSegments.contains(where: { next.position >= $0.start && next.position < $0.end }) {
                next.restart()
            }
        }
    }

    public mutating func revealHint(for puzzleID: UUID) throws {
        let progressIndex = try activeProgressIndex(puzzleID)
        let puzzle = puzzles[try index(of: puzzleID)]
        guard !puzzle.hint.isEmpty else {
            throw AudioToolError.invalid("This puzzle has no hint")
        }
        guard !progress[progressIndex].hintUsed else {
            throw AudioToolError.invalid("The hint is already visible")
        }
        try change { $0.progress[progressIndex].hintUsed = true }
    }

    public mutating func skip(_ puzzleID: UUID) throws {
        let progressIndex = try activeProgressIndex(puzzleID)
        try change { next in
            next.progress[progressIndex].outcome = .skipped
            next.settle()
            next.restart()
        }
    }

    public mutating func returnToAuthoring() throws {
        guard phase != .authoring else {
            throw AudioToolError.invalid("The escape room is already open for authoring")
        }
        try change { next in
            next.phase = .authoring
            next.progress = []
            next.restart()
        }
    }

    public mutating func clearHistory() throws {
        guard !rounds.isEmpty else {
            throw AudioToolError.invalid("There are no saved rounds to clear")
        }
        try change { $0.rounds = [] }
    }

    public mutating func select(_ puzzleID: UUID) throws {
        let puzzle = puzzles[try index(of: puzzleID)]
        switch phase {
        case .authoring, .escaped:
            break
        case .playing:
            guard availablePuzzles.contains(where: { $0.id == puzzleID }) else {
                throw AudioToolError.invalid("Only unlocked, unfinished puzzles can be played during a game")
            }
        case .lockedOut:
            throw AudioToolError.invalid("The escape room is locked. Return to authoring or start again")
        }
        try seekPlayback(to: puzzle.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try requireAuthoring()
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let outside = Set(next.puzzles.filter { $0.end > next.audio.end }.map { $0.id })
                let removed = next.dependents(of: outside)
                next.puzzles.removeAll { removed.contains($0.id) }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no escape room puzzles available to play")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the escape room")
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

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(EscapeRoomDocument(
            format: "audio-player-escape-room", version: 1,
            mistakeLimit: mistakeLimit, puzzles: puzzles
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        try requireAuthoring()
        let document = try ListenerEntryValidation.decode(EscapeRoomDocument.self, from: data)
        guard document.format == "audio-player-escape-room", document.version == 1 else {
            throw AudioToolError.invalid("This escape room format or version is not supported")
        }
        guard document.puzzles.count <= 200,
              Set(document.puzzles.map { $0.id }).count == document.puzzles.count else {
            throw AudioToolError.invalid("Save up to 200 puzzles with unique identifiers")
        }
        guard (1...20).contains(document.mistakeLimit) else {
            throw AudioToolError.invalid("The mistake limit must be between 1 and 20")
        }
        var mapping: [UUID: UUID] = [:]
        for puzzle in document.puzzles { mapping[puzzle.id] = UUID() }
        let imported = try document.puzzles.map { puzzle -> EscapePuzzle in
            var value = puzzle.cleaned()
            try value.validate(audio: audio)
            value.id = mapping[puzzle.id] ?? UUID()
            value.prerequisites = try puzzle.prerequisites.map { prerequisite in
                guard let mapped = mapping[prerequisite] else {
                    throw AudioToolError.invalid("An imported puzzle refers to a missing prerequisite")
                }
                return mapped
            }
            return value
        }
        let useSettings = replacing || puzzles.isEmpty
        try change { next in
            next.puzzles = (replacing ? [] : next.puzzles) + imported
            if useSettings { next.mistakeLimit = document.mistakeLimit }
        }
    }

    public func csvData() -> Data {
        let reveal = phase == .authoring || phase == .escaped
        var rows = ["title,room,start_seconds,end_seconds,question,answer,required_key,awarded_key,outcome,mistakes,earned_points"]
        for puzzle in puzzles {
            let entry = state(of: puzzle.id)
            let visible = reveal || isUnlocked(puzzle)
            if !visible { continue }
            rows.append([
                ListenerCSV.field(puzzle.title),
                ListenerCSV.field(puzzle.room),
                String(puzzle.start),
                String(puzzle.end),
                ListenerCSV.field(puzzle.question),
                ListenerCSV.field(reveal ? puzzle.answer : ""),
                ListenerCSV.field(puzzle.requiredKey),
                ListenerCSV.field(reveal || entry.outcome != .pending ? puzzle.grantsKey : ""),
                ListenerCSV.field(entry.outcome.rawValue),
                String(entry.wrongAttempts),
                String(earnedPoints(puzzle))
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
