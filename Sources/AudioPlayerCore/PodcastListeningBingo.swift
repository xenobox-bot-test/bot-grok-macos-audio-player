import Foundation

public enum PodcastBingoPattern: String, Codable, CaseIterable, Identifiable, Sendable {
    case anyLine
    case fourCorners
    case blackout

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .anyLine: return "Any Line"
        case .fourCorners: return "Four Corners"
        case .blackout: return "Full Card"
        }
    }
}

public enum PodcastBingoFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case called
    case uncalled

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Clues"
        case .called: return "Called Clues"
        case .uncalled: return "Uncalled Clues"
        }
    }
}

public struct PodcastBingoClue: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var category: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(id: UUID = UUID(), title: String = "", category: String = "General",
                start: TimeInterval = 0, end: TimeInterval = 5) {
        self.id = id
        self.title = title
        self.category = category
        self.start = start
        self.end = end
    }
}

public struct PodcastBingoParticipant: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var cells: [UUID?]
    public var marked: [UUID]

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
        self.cells = []
        self.marked = []
    }
}

public struct PodcastBingoDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var size: Int
    public var freeCenter: Bool
    public var pattern: PodcastBingoPattern
    public var clues: [PodcastBingoClue]
    public var participants: [PodcastBingoParticipant]
    public var started: Bool
    public var called: [UUID]
}

public struct PodcastListeningBingoProject: AudioProject {
    public static let kindName = "podcast listening bingo"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var size = 3
    public var freeCenter = true
    public var pattern = PodcastBingoPattern.anyLine
    public var clues: [PodcastBingoClue] = []
    public var participants: [PodcastBingoParticipant] = []
    public var started = false
    public var called: [UUID] = []
    public var filter = PodcastBingoFilter.all
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func clue(_ id: UUID) -> PodcastBingoClue? {
        clues.first { $0.id == id }
    }

    public var centerIndex: Int? {
        guard freeCenter, size % 2 == 1 else { return nil }
        return (size * size) / 2
    }

    public var requiredClues: Int {
        size * size - (centerIndex == nil ? 0 : 1)
    }

    public var visibleClues: [PodcastBingoClue] {
        clues.filter { value in
            switch filter {
            case .all: return true
            case .called: return called.contains(value.id)
            case .uncalled: return !called.contains(value.id)
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: visibleClues.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public func isFilled(_ index: Int, participant: PodcastBingoParticipant) -> Bool {
        guard participant.cells.indices.contains(index) else { return false }
        guard let id = participant.cells[index] else { return index == centerIndex }
        return participant.marked.contains(id)
    }

    public func completedLines(for participant: PodcastBingoParticipant) -> [String] {
        guard started, participant.cells.count == size * size else { return [] }
        var result: [String] = []
        for row in 0..<size {
            if (0..<size).allSatisfy({ isFilled(row * size + $0, participant: participant) }) {
                result.append("Row \(row + 1)")
            }
        }
        for column in 0..<size {
            if (0..<size).allSatisfy({ isFilled($0 * size + column, participant: participant) }) {
                result.append("Column \(column + 1)")
            }
        }
        if (0..<size).allSatisfy({ isFilled($0 * size + $0, participant: participant) }) {
            result.append("Main diagonal")
        }
        if (0..<size).allSatisfy({ isFilled($0 * size + (size - 1 - $0), participant: participant) }) {
            result.append("Other diagonal")
        }
        return result
    }

    public func hasWon(_ participant: PodcastBingoParticipant) -> Bool {
        guard started, participant.cells.count == size * size else { return false }
        switch pattern {
        case .anyLine:
            return !completedLines(for: participant).isEmpty
        case .fourCorners:
            let corners = [0, size - 1, size * (size - 1), size * size - 1]
            return corners.allSatisfy { isFilled($0, participant: participant) }
        case .blackout:
            return participant.cells.indices.allSatisfy { isFilled($0, participant: participant) }
        }
    }

    public var winners: [PodcastBingoParticipant] {
        participants.filter { hasWon($0) }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard (3...5).contains(size) else {
            throw AudioToolError.invalid("Bingo cards must be 3 by 3, 4 by 4, or 5 by 5")
        }
        guard !freeCenter || size % 2 == 1 else {
            throw AudioToolError.invalid("A free center is available only on odd-sized cards")
        }
        guard clues.count <= 300, Set(clues.map { $0.id }).count == clues.count else {
            throw AudioToolError.invalid("Save up to 300 bingo clues with unique identifiers")
        }
        guard participants.count <= 20, Set(participants.map { $0.id }).count == participants.count else {
            throw AudioToolError.invalid("Save up to 20 participants with unique identifiers")
        }
        var titles = Set<String>()
        for (index, value) in clues.enumerated() {
            try ListenerEntryValidation.text(value.title, label: "clue", limit: 200)
            try ListenerEntryValidation.text(value.category, label: "category", limit: 100)
            try ListenerEntryValidation.range(start: value.start, end: value.end, audio: audio)
            guard titles.insert(value.title.lowercased()).inserted else {
                throw AudioToolError.invalid("Each bingo clue must have a different title")
            }
            if index > 0 && clues[index - 1].start > value.start {
                throw AudioToolError.invalid("Bingo clues must be in time order")
            }
        }
        let clueIDs = Set(clues.map { $0.id })
        let calledIDs = Set(called)
        guard calledIDs.count == called.count, calledIDs.isSubset(of: clueIDs) else {
            throw AudioToolError.invalid("Called clues must refer to different existing clues")
        }
        if started {
            guard !participants.isEmpty, clues.count >= requiredClues else {
                throw AudioToolError.invalid("A started game needs participants and enough clues to fill the cards")
            }
        } else if !called.isEmpty {
            throw AudioToolError.invalid("Clues can be called only after the game starts")
        }
        var names = Set<String>()
        for participant in participants {
            try ListenerEntryValidation.text(participant.name, label: "participant name", limit: 100)
            guard names.insert(participant.name.lowercased()).inserted else {
                throw AudioToolError.invalid("Each participant must have a different name")
            }
            if !started {
                guard participant.cells.isEmpty, participant.marked.isEmpty else {
                    throw AudioToolError.invalid("Cards can be dealt only when the game starts")
                }
                continue
            }
            guard participant.cells.count == size * size else {
                throw AudioToolError.invalid("A bingo card has the wrong number of squares")
            }
            var used = Set<UUID>()
            for (index, cell) in participant.cells.enumerated() {
                if index == centerIndex {
                    guard cell == nil else {
                        throw AudioToolError.invalid("The center square must be free")
                    }
                } else {
                    guard let cell, clueIDs.contains(cell), used.insert(cell).inserted else {
                        throw AudioToolError.invalid("Each square must contain a different existing clue")
                    }
                }
            }
            let marks = Set(participant.marked)
            guard marks.count == participant.marked.count,
                  marks.isSubset(of: used), marks.isSubset(of: calledIDs) else {
                throw AudioToolError.invalid("Marked squares must be called clues on that participant's card")
            }
        }
    }

    private func requirePreparation() throws {
        guard !started else {
            throw AudioToolError.invalid("Reset the current game before changing its clues, participants, or rules")
        }
    }

    private static func sorted(_ values: [PodcastBingoClue]) -> [PodcastBingoClue] {
        values.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
    }

    public mutating func save(_ value: PodcastBingoClue) throws {
        try requirePreparation()
        var cleaned = value
        cleaned.title = try AudioToolText.name(value.title, label: "clue", limit: 200)
        cleaned.category = try AudioToolText.name(value.category, label: "category", limit: 100)
        try ListenerEntryValidation.range(start: cleaned.start, end: cleaned.end, audio: audio)
        let saved = cleaned
        try change { next in
            if let index = next.clues.firstIndex(where: { $0.id == saved.id }) {
                next.clues[index] = saved
            } else {
                next.clues.append(saved)
            }
            next.clues = Self.sorted(next.clues)
        }
    }

    public mutating func remove(_ id: UUID) throws {
        try requirePreparation()
        guard clue(id) != nil else {
            throw AudioToolError.invalid("This bingo clue no longer exists")
        }
        try change { $0.clues.removeAll { $0.id == id } }
    }

    public mutating func configure(size: Int, freeCenter: Bool, pattern: PodcastBingoPattern) throws {
        try requirePreparation()
        try change {
            $0.size = size
            $0.freeCenter = freeCenter
            $0.pattern = pattern
        }
    }

    public mutating func addParticipant(_ name: String) throws {
        try requirePreparation()
        let cleaned = try AudioToolText.name(name, label: "participant name", limit: 100)
        try change { $0.participants.append(PodcastBingoParticipant(name: cleaned)) }
    }

    public mutating func removeParticipant(_ id: UUID) throws {
        try requirePreparation()
        guard participants.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This participant no longer exists")
        }
        try change { $0.participants.removeAll { $0.id == id } }
    }

    public mutating func startGame(seed: UInt64) throws {
        try requirePreparation()
        guard !participants.isEmpty else {
            throw AudioToolError.invalid("Add at least one participant before starting")
        }
        guard clues.count >= requiredClues else {
            throw AudioToolError.invalid("This card needs at least \(requiredClues) clues")
        }
        let needed = requiredClues
        let center = centerIndex
        let total = size * size
        try change { next in
            var state = seed
            for index in next.participants.indices {
                var pool = next.clues.map { $0.id }
                if pool.count > 1 {
                    for offset in stride(from: pool.count - 1, through: 1, by: -1) {
                        state = state &* 6364136223846793005 &+ 1442695040888963407
                        let other = Int((state >> 32) % UInt64(offset + 1))
                        pool.swapAt(offset, other)
                    }
                }
                var cursor = 0
                var cells: [UUID?] = []
                for cell in 0..<total {
                    if cell == center {
                        cells.append(nil)
                    } else if cursor < needed {
                        cells.append(pool[cursor])
                        cursor += 1
                    }
                }
                next.participants[index].cells = cells
                next.participants[index].marked = []
            }
            next.started = true
            next.called = []
        }
    }

    public mutating func call(_ id: UUID) throws {
        guard started else {
            throw AudioToolError.invalid("Start the game before calling clues")
        }
        guard clue(id) != nil else {
            throw AudioToolError.invalid("This bingo clue no longer exists")
        }
        guard !called.contains(id) else {
            throw AudioToolError.invalid("This clue has already been called")
        }
        try change { $0.called.append(id) }
    }

    @discardableResult
    public mutating func callNext() throws -> UUID {
        guard started else {
            throw AudioToolError.invalid("Start the game before calling clues")
        }
        guard let next = clues.first(where: { !called.contains($0.id) }) else {
            throw AudioToolError.invalid("Every clue has already been called")
        }
        try call(next.id)
        return next.id
    }

    @discardableResult
    public mutating func callThrough(_ position: TimeInterval) throws -> Int {
        guard started else {
            throw AudioToolError.invalid("Start the game before calling clues")
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        let additions = clues.filter { $0.end <= position && !called.contains($0.id) }.map { $0.id }
        try change { $0.called.append(contentsOf: additions) }
        return additions.count
    }

    public mutating func toggleMark(_ clueID: UUID, participant participantID: UUID) throws {
        guard started else {
            throw AudioToolError.invalid("Start the game before marking squares")
        }
        guard let index = participants.firstIndex(where: { $0.id == participantID }) else {
            throw AudioToolError.invalid("This participant no longer exists")
        }
        guard participants[index].cells.contains(where: { $0 == clueID }) else {
            throw AudioToolError.invalid("This clue is not on the participant's card")
        }
        guard called.contains(clueID) else {
            throw AudioToolError.invalid("This clue has not been called yet")
        }
        try change { next in
            if next.participants[index].marked.contains(clueID) {
                next.participants[index].marked.removeAll { $0 == clueID }
            } else {
                next.participants[index].marked.append(clueID)
            }
        }
    }

    public mutating func markAllCalled(for participantID: UUID) throws {
        guard started else {
            throw AudioToolError.invalid("Start the game before marking squares")
        }
        guard let index = participants.firstIndex(where: { $0.id == participantID }) else {
            throw AudioToolError.invalid("This participant no longer exists")
        }
        try change { next in
            let calledIDs = Set(next.called)
            next.participants[index].marked = next.participants[index].cells.compactMap { $0 }
                .filter { calledIDs.contains($0) }
        }
    }

    public mutating func undoLastCall() throws {
        guard started, let last = called.last else {
            throw AudioToolError.invalid("There is no called clue to undo")
        }
        try change { next in
            next.called.removeLast()
            for index in next.participants.indices {
                next.participants[index].marked.removeAll { $0 == last }
            }
        }
    }

    public mutating func resetGame() throws {
        try change { next in
            next.started = false
            next.called = []
            for index in next.participants.indices {
                next.participants[index].cells = []
                next.participants[index].marked = []
            }
        }
    }

    public mutating func setFilter(_ value: PodcastBingoFilter) throws {
        try change { $0.filter = value }
    }

    public mutating func select(_ id: UUID) throws {
        guard let value = visibleClues.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This clue is hidden by the current filter or no longer exists")
        }
        try seekPlayback(to: value.start)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = next.clues.contains { $0.end > next.audio.end }
                if removed && next.started {
                    throw AudioToolError.invalid("Reset the game before removing clues beyond the end")
                }
                next.clues.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastBingoDocument(
            format: "audio-player-podcast-listening-bingo", version: 1,
            size: size, freeCenter: freeCenter, pattern: pattern,
            clues: clues, participants: participants, started: started, called: called
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastBingoDocument.self, from: data)
        guard document.format == "audio-player-podcast-listening-bingo", document.version == 1 else {
            throw AudioToolError.invalid("This listening bingo format or version is not supported")
        }
        var imported = self
        imported.size = document.size
        imported.freeCenter = document.freeCenter
        imported.pattern = document.pattern
        imported.clues = document.clues
        imported.participants = document.participants
        imported.started = document.started
        imported.called = document.called
        try imported.validate()

        var mapping: [UUID: UUID] = [:]
        for value in document.clues { mapping[value.id] = UUID() }
        let ids = mapping
        let newClues = document.clues.map { original -> PodcastBingoClue in
            var value = original
            value.id = ids[original.id] ?? UUID()
            return value
        }
        let newParticipants = try document.participants.map { original -> PodcastBingoParticipant in
            var value = original
            value.id = UUID()
            if replacing {
                value.cells = try original.cells.map { cell -> UUID? in
                    guard let cell else { return nil }
                    guard let mapped = ids[cell] else {
                        throw AudioToolError.invalid("An imported card refers to a missing clue")
                    }
                    return mapped
                }
                value.marked = try original.marked.map { id in
                    guard let mapped = ids[id] else {
                        throw AudioToolError.invalid("An imported mark refers to a missing clue")
                    }
                    return mapped
                }
            } else {
                value.cells = []
                value.marked = []
            }
            return value
        }
        let newCalled = try document.called.map { id -> UUID in
            guard let mapped = ids[id] else {
                throw AudioToolError.invalid("An imported call refers to a missing clue")
            }
            return mapped
        }
        try change { next in
            if replacing {
                next.clues = newClues
                next.participants = newParticipants
                next.size = document.size
                next.freeCenter = document.freeCenter
                next.pattern = document.pattern
                next.started = document.started
                next.called = newCalled
                next.restart()
            } else {
                try next.requirePreparation()
                let empty = next.clues.isEmpty && next.participants.isEmpty
                if !empty {
                    guard next.size == document.size, next.freeCenter == document.freeCenter,
                          next.pattern == document.pattern else {
                        throw AudioToolError.invalid("The imported bingo uses different rules. Match the rules or replace existing entries")
                    }
                }
                next.size = document.size
                next.freeCenter = document.freeCenter
                next.pattern = document.pattern
                next.clues = Self.sorted(next.clues + newClues)
                next.participants += newParticipants
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["clue,category,start_seconds,end_seconds,call_order,marked_by"]
        for value in visibleClues {
            let order = called.firstIndex(of: value.id).map { String($0 + 1) } ?? ""
            let markedBy = participants.filter { $0.marked.contains(value.id) }
                .map { $0.name }.joined(separator: "; ")
            rows.append([
                value.title, value.category, String(value.start), String(value.end), order, markedBy
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastListeningBingoProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastListeningBingoProject) throws -> Void) throws {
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
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "There are no bingo clues available with this filter")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the bingo clues")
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
