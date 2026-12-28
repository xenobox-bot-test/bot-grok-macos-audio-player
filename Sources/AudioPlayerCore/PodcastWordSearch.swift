import Foundation

public enum PodcastWordDirection: String, Codable, CaseIterable, Sendable {
    case east
    case south
    case southeast
    case northeast
    case west
    case north
    case northwest
    case southwest

    public var rowStep: Int {
        switch self {
        case .east, .west: return 0
        case .south, .southeast, .southwest: return 1
        case .northeast, .north, .northwest: return -1
        }
    }

    public var columnStep: Int {
        switch self {
        case .south, .north: return 0
        case .east, .southeast, .northeast: return 1
        case .west, .northwest, .southwest: return -1
        }
    }

    public var isReversed: Bool {
        switch self {
        case .west, .north, .northwest, .southwest: return true
        case .east, .south, .southeast, .northeast: return false
        }
    }
}

public struct PodcastWordSearchEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var word: String
    public var clue: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(id: UUID = UUID(), word: String = "", clue: String = "",
                start: TimeInterval = 0, end: TimeInterval = 5) {
        self.id = id
        self.word = word
        self.clue = clue
        self.start = start
        self.end = end
    }
}

public struct PodcastWordPlacement: Codable, Equatable, Identifiable, Sendable {
    public var wordID: UUID
    public var row: Int
    public var column: Int
    public var direction: PodcastWordDirection
    public var id: UUID { wordID }

    public init(wordID: UUID, row: Int, column: Int, direction: PodcastWordDirection) {
        self.wordID = wordID
        self.row = row
        self.column = column
        self.direction = direction
    }

    public func cells(length: Int, size: Int) -> [Int]? {
        guard (6...16).contains(size), (1...16).contains(length),
              (0..<size).contains(row), (0..<size).contains(column) else { return nil }
        var result: [Int] = []
        for offset in 0..<length {
            let r = row + direction.rowStep * offset
            let c = column + direction.columnStep * offset
            guard (0..<size).contains(r), (0..<size).contains(c) else { return nil }
            result.append(r * size + c)
        }
        return result
    }
}

public struct PodcastWordSearchDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var entries: [PodcastWordSearchEntry]
    public var gridSize: Int
    public var allowReversed: Bool
    public var grid: [String]
    public var placements: [PodcastWordPlacement]
    public var found: [UUID]
    public var hints: [UUID]
    public var mistakes: Int
}

public struct PodcastWordSearchProject: AudioProject {
    public static let kindName = "podcast word search"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var entries: [PodcastWordSearchEntry] = []
    public var gridSize = 10
    public var allowReversed = false
    public var grid: [String] = []
    public var placements: [PodcastWordPlacement] = []
    public var found: [UUID] = []
    public var hints: [UUID] = []
    public var mistakes = 0
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var hasEntries: Bool { !entries.isEmpty }
    public var isPlaying: Bool { !grid.isEmpty }
    public var isComplete: Bool { isPlaying && !entries.isEmpty && found.count == entries.count }

    public var score: Int {
        max(0, found.count * 100 - hints.count * 30 - mistakes * 10)
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: entries.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public static func normalized(_ text: String) throws -> String {
        let folded = AudioToolText.clean(text)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .uppercased()
        guard (2...16).contains(folded.count),
              folded.utf8.allSatisfy({ $0 >= 65 && $0 <= 90 }) else {
            throw AudioToolError.invalid("Enter a single word of 2 to 16 letters from A to Z")
        }
        return folded
    }

    public func entry(_ id: UUID) -> PodcastWordSearchEntry? {
        entries.first { $0.id == id }
    }

    public func cells(for id: UUID) -> [Int] {
        guard let value = entry(id), let placement = placements.first(where: { $0.wordID == id }) else {
            return []
        }
        return placement.cells(length: value.word.count, size: gridSize) ?? []
    }

    public var foundCells: Set<Int> {
        Set(found.flatMap { cells(for: $0) })
    }

    public var hintedCells: Set<Int> {
        Set(hints.filter { !found.contains($0) }.compactMap { cells(for: $0).first })
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard (6...16).contains(gridSize) else {
            throw AudioToolError.invalid("Choose a grid size between 6 and 16")
        }
        guard entries.count <= 30, Set(entries.map { $0.id }).count == entries.count else {
            throw AudioToolError.invalid("Save up to 30 words with unique identifiers")
        }
        var words = Set<String>()
        for value in entries {
            guard try Self.normalized(value.word) == value.word else {
                throw AudioToolError.invalid("Saved words must use uppercase letters from A to Z")
            }
            guard words.insert(value.word).inserted else {
                throw AudioToolError.invalid("Each word must be different")
            }
            try ListenerEntryValidation.note(value.clue)
            try ListenerEntryValidation.range(start: value.start, end: value.end, audio: audio)
        }
        guard (0...100_000).contains(mistakes) else {
            throw AudioToolError.invalid("The word search contains an invalid number of mistakes")
        }
        if grid.isEmpty {
            guard placements.isEmpty, found.isEmpty, hints.isEmpty, mistakes == 0 else {
                throw AudioToolError.invalid("A word search without a grid cannot contain progress")
            }
            return
        }
        guard !entries.isEmpty, grid.count == gridSize * gridSize,
              grid.allSatisfy({ $0.utf8.count == 1 && $0.utf8.allSatisfy({ $0 >= 65 && $0 <= 90 }) }) else {
            throw AudioToolError.invalid("The word search grid is damaged")
        }
        let ids = Set(entries.map { $0.id })
        guard placements.count == entries.count, Set(placements.map { $0.wordID }) == ids else {
            throw AudioToolError.invalid("Every word must appear once in the grid")
        }
        for placement in placements {
            guard let value = entry(placement.wordID),
                  let positions = placement.cells(length: value.word.count, size: gridSize) else {
                throw AudioToolError.invalid("A word extends outside the grid")
            }
            guard allowReversed || !placement.direction.isReversed else {
                throw AudioToolError.invalid("The grid contains a reversed word that is not allowed")
            }
            guard positions.map({ grid[$0] }).joined() == value.word else {
                throw AudioToolError.invalid("The grid does not match its saved words")
            }
        }
        guard Set(found).count == found.count, Set(found).isSubset(of: ids),
              Set(hints).count == hints.count, Set(hints).isSubset(of: ids) else {
            throw AudioToolError.invalid("The saved word search progress is invalid")
        }
    }

    private func requireEditing() throws {
        guard !isPlaying else {
            throw AudioToolError.invalid("Return to editing before changing words or grid settings")
        }
    }

    private func requirePlaying() throws {
        guard isPlaying else {
            throw AudioToolError.invalid("Generate the word search grid first")
        }
    }

    public mutating func save(_ value: PodcastWordSearchEntry) throws {
        try requireEditing()
        var cleaned = value
        cleaned.word = try Self.normalized(value.word)
        cleaned.clue = AudioToolText.clean(value.clue)
        let saved = cleaned
        try change { next in
            if let index = next.entries.firstIndex(where: { $0.id == saved.id }) {
                next.entries[index] = saved
            } else {
                next.entries.append(saved)
            }
        }
    }

    public mutating func remove(_ id: UUID) throws {
        try requireEditing()
        guard entry(id) != nil else {
            throw AudioToolError.invalid("This word no longer exists")
        }
        try change { $0.entries.removeAll { $0.id == id } }
    }

    @discardableResult
    public mutating func extractWords(from text: String, limit: Int = 10) throws -> Int {
        try requireEditing()
        guard (1...30).contains(limit), text.count <= 20_000 else {
            throw AudioToolError.invalid("Extract between 1 and 30 words from up to 20,000 characters")
        }
        let ignored: Set<String> = [
            "THAT", "THIS", "WITH", "FROM", "HAVE", "THEY", "WERE", "WHAT", "WHEN",
            "THERE", "THEIR", "ABOUT", "WOULD", "COULD", "SHOULD", "WHICH", "THESE",
            "THOSE", "YOUR", "WILL", "INTO", "THEN", "THAN", "BEEN", "JUST"
        ]
        var existing = Set(entries.map { $0.word })
        var selected: [String] = []
        let capacity = min(limit, 30 - entries.count)
        guard capacity > 0 else {
            throw AudioToolError.invalid("This word search already contains 30 words")
        }
        let tokens = text.components(separatedBy: CharacterSet.letters.inverted)
        for token in tokens {
            guard let word = try? Self.normalized(token), word.count >= 4,
                  !ignored.contains(word), existing.insert(word).inserted else { continue }
            selected.append(word)
            if selected.count == capacity { break }
        }
        guard !selected.isEmpty else {
            throw AudioToolError.invalid("No new words of at least four letters were found")
        }
        let words = selected
        try change { next in
            let length = next.audio.duration / Double(words.count)
            for (index, word) in words.enumerated() {
                let start = next.audio.start + length * Double(index)
                let end = index == words.count - 1 ? next.audio.end : next.audio.start + length * Double(index + 1)
                next.entries.append(PodcastWordSearchEntry(word: word, start: start, end: end))
            }
        }
        return words.count
    }

    public mutating func configure(size: Int, reversed: Bool) throws {
        try requireEditing()
        try change { next in
            next.gridSize = size
            next.allowReversed = reversed
        }
    }

    public mutating func generate(seed: UInt64) throws {
        try requireEditing()
        guard !entries.isEmpty else {
            throw AudioToolError.invalid("Add at least one word before generating the grid")
        }
        if let long = entries.first(where: { $0.word.count > gridSize }) {
            throw AudioToolError.invalid("\(long.word) is too long for a \(gridSize) by \(gridSize) grid")
        }
        let size = gridSize
        let directions = PodcastWordDirection.allCases.filter { allowReversed || !$0.isReversed }
        let ordered = entries.enumerated().sorted {
            $0.element.word.count == $1.element.word.count ? $0.offset < $1.offset :
                $0.element.word.count > $1.element.word.count
        }.map { $0.element }
        var state = seed
        func random(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 32) % UInt64(upper))
        }
        for _ in 0..<30 {
            var letters = Array(repeating: "", count: size * size)
            var placed: [PodcastWordPlacement] = []
            for value in ordered {
                let characters = value.word.map { String($0) }
                var success = false
                for _ in 0..<300 {
                    let placement = PodcastWordPlacement(
                        wordID: value.id, row: random(size), column: random(size),
                        direction: directions[random(directions.count)]
                    )
                    guard let positions = placement.cells(length: characters.count, size: size) else { continue }
                    var compatible = true
                    for (offset, position) in positions.enumerated() {
                        if !letters[position].isEmpty && letters[position] != characters[offset] {
                            compatible = false
                            break
                        }
                    }
                    if compatible {
                        for (offset, position) in positions.enumerated() {
                            letters[position] = characters[offset]
                        }
                        placed.append(placement)
                        success = true
                        break
                    }
                }
                if !success { break }
            }
            if placed.count == entries.count {
                let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map { String($0) }
                for index in letters.indices where letters[index].isEmpty {
                    letters[index] = alphabet[random(alphabet.count)]
                }
                let savedGrid = letters
                let savedPlacements = placed
                try change { next in
                    next.grid = savedGrid
                    next.placements = savedPlacements
                    next.found = []
                    next.hints = []
                    next.mistakes = 0
                }
                return
            }
        }
        throw AudioToolError.invalid("Could not fit all words into the grid. Increase the grid size or remove some words")
    }

    @discardableResult
    public mutating func choose(from first: Int, to last: Int) throws -> UUID? {
        try requirePlaying()
        guard !isComplete else {
            throw AudioToolError.invalid("This word search is already complete")
        }
        guard grid.indices.contains(first), grid.indices.contains(last), first != last else {
            throw AudioToolError.invalid("Choose two different cells in the grid")
        }
        let match = entries.first { value in
            guard !found.contains(value.id) else { return false }
            let positions = cells(for: value.id)
            return (positions.first == first && positions.last == last) ||
                (positions.first == last && positions.last == first)
        }
        let matchedID = match?.id
        try change { next in
            if let matchedID {
                next.found.append(matchedID)
            } else {
                next.mistakes = min(100_000, next.mistakes + 1)
            }
        }
        return matchedID
    }

    public mutating func useHint() throws {
        try requirePlaying()
        guard let value = entries.first(where: { !found.contains($0.id) && !hints.contains($0.id) }) else {
            throw AudioToolError.invalid("There are no remaining words without a hint")
        }
        try change { $0.hints.append(value.id) }
    }

    public mutating func restartGame() throws {
        try requirePlaying()
        try change { next in
            next.found = []
            next.hints = []
            next.mistakes = 0
        }
    }

    public mutating func returnToEditing() throws {
        try change { next in
            next.grid = []
            next.placements = []
            next.found = []
            next.hints = []
            next.mistakes = 0
        }
    }

    public mutating func select(_ id: UUID) throws {
        guard let value = entry(id) else {
            throw AudioToolError.invalid("This word no longer exists")
        }
        try seekPlayback(to: value.start)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = Set(next.entries.filter { $0.end > next.audio.end }.map { $0.id })
                if !removed.isEmpty && next.isPlaying {
                    throw AudioToolError.invalid("Return to editing before removing words beyond the end")
                }
                next.entries.removeAll { removed.contains($0.id) }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastWordSearchDocument(
            format: "audio-player-podcast-word-search", version: 1,
            entries: entries, gridSize: gridSize, allowReversed: allowReversed,
            grid: grid, placements: placements, found: found, hints: hints, mistakes: mistakes
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastWordSearchDocument.self, from: data)
        guard document.format == "audio-player-podcast-word-search", document.version == 1 else {
            throw AudioToolError.invalid("This word search format or version is not supported")
        }
        var checked = self
        checked.entries = document.entries
        checked.gridSize = document.gridSize
        checked.allowReversed = document.allowReversed
        checked.grid = document.grid
        checked.placements = document.placements
        checked.found = document.found
        checked.hints = document.hints
        checked.mistakes = document.mistakes
        try checked.validate()

        var mapping: [UUID: UUID] = [:]
        for value in document.entries { mapping[value.id] = UUID() }
        let ids = mapping
        func mapped(_ id: UUID) throws -> UUID {
            guard let result = ids[id] else {
                throw AudioToolError.invalid("The imported word search refers to a missing word")
            }
            return result
        }
        let newEntries = try document.entries.map { original -> PodcastWordSearchEntry in
            var value = original
            value.id = try mapped(original.id)
            return value
        }
        let newPlacements = try document.placements.map { original -> PodcastWordPlacement in
            var value = original
            value.wordID = try mapped(original.wordID)
            return value
        }
        let newFound = try document.found.map { try mapped($0) }
        let newHints = try document.hints.map { try mapped($0) }
        try change { next in
            if replacing {
                next.entries = newEntries
                next.gridSize = document.gridSize
                next.allowReversed = document.allowReversed
                next.grid = document.grid
                next.placements = newPlacements
                next.found = newFound
                next.hints = newHints
                next.mistakes = document.mistakes
                next.restart()
            } else {
                try next.requireEditing()
                next.entries += newEntries
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["word,clue,start_seconds,end_seconds,found"]
        for value in entries {
            let isFound = found.contains(value.id)
            rows.append([
                isPlaying && !isFound ? String(repeating: "_", count: value.word.count) : value.word,
                value.clue, String(value.start), String(value.end), isFound ? "yes" : "no"
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastWordSearchProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastWordSearchProject) throws -> Void) throws {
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
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "There are no word search entries available")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the word search segments")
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
