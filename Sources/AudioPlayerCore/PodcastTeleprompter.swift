import Foundation

public enum PodcastTeleprompterError: Error, Equatable, LocalizedError {
    case missingPage
    case invalidSplit
    case cannotMerge
    case emptyScript
    case invalidSetting(String)

    public var errorDescription: String? {
        switch self {
        case .missingPage: return "This teleprompter page no longer exists"
        case .invalidSplit: return "Choose a word inside the page and a time that leaves both pages at least 0.1 seconds"
        case .cannotMerge: return "Only consecutive pages by the same speaker can be merged"
        case .emptyScript: return "Enter a script with at least one paragraph"
        case .invalidSetting(let message): return message
        }
    }
}

public enum PodcastTeleprompterPace: String, Equatable, Sendable {
    case comfortable = "Comfortable"
    case fast = "Too fast"
    case slow = "Too slow"
}

public struct PodcastTeleprompterPage: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var speaker: String
    public var text: String
    public var direction: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var rehearsals: [TimeInterval]

    public init(id: UUID = UUID(), speaker: String = "Host", text: String = "", direction: String = "",
                start: TimeInterval = 0, end: TimeInterval = 5, rehearsals: [TimeInterval] = []) {
        self.id = id
        self.speaker = speaker
        self.text = text
        self.direction = direction
        self.start = start
        self.end = end
        self.rehearsals = rehearsals
    }

    public var words: [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    public var duration: TimeInterval { end - start }

    public var averageRehearsal: TimeInterval? {
        guard !rehearsals.isEmpty else { return nil }
        return rehearsals.reduce(0, +) / Double(rehearsals.count)
    }
}

public struct PodcastTeleprompterDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var pages: [PodcastTeleprompterPage]
    public var wordsPerMinute: Int
}

public struct PodcastTeleprompterProject: AudioProject {
    public static let kindName = "podcast teleprompter"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var pages: [PodcastTeleprompterPage] = []
    public var wordsPerMinute = 150
    public var fontSize = 28
    public var mirrored = false
    public var followsPlayback = true
    public var currentPageID: UUID?
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(audio: audio, ranges: pages.map { ListenerTimeRange($0.start, $0.end) })
    }

    public var displayedPage: PodcastTeleprompterPage? {
        if followsPlayback {
            if let matching = pages.first(where: { timeline.position >= $0.start && timeline.position < $0.end }) {
                return matching
            }
            if timeline.finished { return pages.sorted { $0.start < $1.start }.last }
        }
        if let currentPageID, let page = pages.first(where: { $0.id == currentPageID }) {
            return page
        }
        return pages.first
    }

    public var totalWords: Int {
        pages.reduce(0) { $0 + $1.words.count }
    }

    public func estimatedDuration(_ page: PodcastTeleprompterPage) -> TimeInterval {
        Double(page.words.count) * 60 / Double(max(1, wordsPerMinute))
    }

    public func pace(_ page: PodcastTeleprompterPage) -> PodcastTeleprompterPace {
        let estimate = estimatedDuration(page)
        if estimate > page.duration * 1.2 { return .fast }
        if estimate < page.duration * 0.6 { return .slow }
        return .comfortable
    }

    public func highlightedWord(_ page: PodcastTeleprompterPage) -> Int? {
        let count = page.words.count
        guard count > 0, page.duration > 0,
              timeline.position >= page.start, timeline.position < page.end else { return nil }
        let fraction = (timeline.position - page.start) / page.duration
        return min(count - 1, max(0, Int(fraction * Double(count))))
    }

    public var speakerWords: [String: Int] {
        var result: [String: Int] = [:]
        for page in pages { result[page.speaker, default: 0] += page.words.count }
        return result
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard (60...300).contains(wordsPerMinute), (16...72).contains(fontSize) else {
            throw PodcastTeleprompterError.invalidSetting("Reading speed must be 60 to 300 words per minute and text size 16 to 72")
        }
        guard pages.count <= 200, Set(pages.map { $0.id }).count == pages.count else {
            throw PodcastTeleprompterError.invalidSetting("Save up to 200 teleprompter pages with unique identifiers")
        }
        for page in pages {
            try ListenerEntryValidation.text(page.speaker, label: "speaker", limit: 100)
            try ListenerEntryValidation.text(page.text, label: "script", limit: 4000)
            try ListenerEntryValidation.note(page.direction, limit: 500)
            try ListenerEntryValidation.range(start: page.start, end: page.end, audio: audio)
            guard page.rehearsals.count <= 50,
                  page.rehearsals.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 10_000_000 }) else {
                throw PodcastTeleprompterError.invalidSetting("Save up to 50 positive rehearsal durations for each page")
            }
        }
        let sorted = pages.sorted { $0.start < $1.start }
        for index in sorted.indices.dropFirst() {
            if sorted[index].start < sorted[index - 1].end {
                throw PodcastTeleprompterError.invalidSetting("Teleprompter pages cannot overlap in time")
            }
        }
        if let currentPageID, !pages.contains(where: { $0.id == currentPageID }) {
            throw PodcastTeleprompterError.missingPage
        }
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = pages.firstIndex(where: { $0.id == id }) else {
            throw PodcastTeleprompterError.missingPage
        }
        return index
    }

    private static func cleaned(_ page: PodcastTeleprompterPage) throws -> PodcastTeleprompterPage {
        var value = page
        value.speaker = try AudioToolText.name(page.speaker, label: "speaker", limit: 100)
        value.text = try AudioToolText.name(page.text, label: "script", limit: 4000)
        value.direction = AudioToolText.clean(page.direction)
        return value
    }

    public mutating func save(_ page: PodcastTeleprompterPage) throws {
        let value = try Self.cleaned(page)
        try change { next in
            if let index = next.pages.firstIndex(where: { $0.id == value.id }) {
                var updated = value
                let old = next.pages[index]
                if old.text != value.text || old.speaker != value.speaker {
                    updated.rehearsals = []
                } else {
                    updated.rehearsals = old.rehearsals
                }
                next.pages[index] = updated
            } else {
                var added = value
                added.rehearsals = []
                next.pages.append(added)
            }
            next.pages.sort { $0.start < $1.start }
            if next.currentPageID == nil { next.currentPageID = next.pages.first?.id }
        }
    }

    public mutating func remove(_ id: UUID) throws {
        let i = try index(of: id)
        try change { next in
            next.pages.remove(at: i)
            if next.currentPageID == id {
                next.currentPageID = next.pages.isEmpty ? nil : next.pages[min(i, next.pages.count - 1)].id
            }
        }
    }

    public mutating func importScript(_ script: String, speaker: String, from start: TimeInterval) throws {
        let reader = try AudioToolText.name(speaker, label: "speaker", limit: 100)
        guard script.count <= 100_000 else {
            throw PodcastTeleprompterError.invalidSetting("The script can contain up to 100,000 characters")
        }
        let normalized = script.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var paragraphs: [String] = []
        var current: [String] = []
        for line in normalized.components(separatedBy: "\n") {
            let trimmed = AudioToolText.clean(line)
            if trimmed.isEmpty {
                if !current.isEmpty {
                    paragraphs.append(current.joined(separator: " "))
                    current = []
                }
            } else {
                current.append(trimmed)
            }
        }
        if !current.isEmpty { paragraphs.append(current.joined(separator: " ")) }
        guard !paragraphs.isEmpty else { throw PodcastTeleprompterError.emptyScript }
        guard AudioToolText.validTime(start), start < audio.end else {
            throw PodcastTeleprompterError.invalidSetting("Choose a starting time inside the episode")
        }
        var cursor = start
        var added: [PodcastTeleprompterPage] = []
        for paragraph in paragraphs {
            let text = try AudioToolText.name(paragraph, label: "script paragraph", limit: 4000)
            let count = text.split(whereSeparator: { $0.isWhitespace }).count
            let length = max(0.1, Double(count) * 60 / Double(wordsPerMinute))
            let end = cursor + length
            guard end <= audio.end + 0.000001 else {
                throw PodcastTeleprompterError.invalidSetting("The script does not fit in the remaining episode time at this reading speed")
            }
            added.append(PodcastTeleprompterPage(speaker: reader, text: text, start: cursor, end: min(end, audio.end)))
            cursor = min(end, audio.end)
        }
        let values = added
        try change { next in
            next.pages.append(contentsOf: values)
            next.pages.sort { $0.start < $1.start }
            if next.currentPageID == nil { next.currentPageID = next.pages.first?.id }
        }
    }

    public mutating func split(_ id: UUID, atWord wordIndex: Int) throws {
        let i = try index(of: id)
        let page = pages[i]
        let words = page.words
        guard wordIndex > 0, wordIndex < words.count else { throw PodcastTeleprompterError.invalidSplit }
        let middle = page.start + page.duration * Double(wordIndex) / Double(words.count)
        guard middle - page.start >= 0.1, page.end - middle >= 0.1 else {
            throw PodcastTeleprompterError.invalidSplit
        }
        var first = page
        first.text = words[..<wordIndex].joined(separator: " ")
        first.end = middle
        first.rehearsals = []
        let second = PodcastTeleprompterPage(
            speaker: page.speaker, text: words[wordIndex...].joined(separator: " "),
            start: middle, end: page.end
        )
        let savedFirst = first
        try change { next in
            next.pages[i] = savedFirst
            next.pages.insert(second, at: i + 1)
        }
    }

    public mutating func mergeWithNext(_ id: UUID) throws {
        let i = try index(of: id)
        guard i + 1 < pages.count else { throw PodcastTeleprompterError.cannotMerge }
        let first = pages[i]
        let second = pages[i + 1]
        guard first.speaker.lowercased() == second.speaker.lowercased() else {
            throw PodcastTeleprompterError.cannotMerge
        }
        var merged = first
        merged.text = try AudioToolText.name(first.text + " " + second.text, label: "merged script", limit: 4000)
        merged.end = second.end
        let directions = [first.direction, second.direction].filter { !$0.isEmpty }
        merged.direction = directions.joined(separator: " ")
        merged.rehearsals = []
        let saved = merged
        try change { next in
            next.pages[i] = saved
            next.pages.remove(at: i + 1)
            if next.currentPageID == second.id { next.currentPageID = first.id }
        }
    }

    public mutating func swapWithNext(_ id: UUID) throws {
        let i = try index(of: id)
        guard i + 1 < pages.count else {
            throw PodcastTeleprompterError.invalidSetting("This is the last teleprompter page")
        }
        try change { next in
            let first = next.pages[i]
            let second = next.pages[i + 1]
            let gap = second.start - first.end
            var movedSecond = second
            var movedFirst = first
            movedSecond.start = first.start
            movedSecond.end = first.start + second.duration
            movedFirst.start = movedSecond.end + gap
            movedFirst.end = second.end
            next.pages[i] = movedSecond
            next.pages[i + 1] = movedFirst
        }
    }

    public mutating func retime() throws {
        guard !pages.isEmpty else { throw PodcastTeleprompterError.emptyScript }
        try change { next in
            var cursor = next.pages[0].start
            for i in next.pages.indices {
                let length = max(0.1, next.estimatedDuration(next.pages[i]))
                next.pages[i].start = cursor
                next.pages[i].end = cursor + length
                cursor += length
            }
            guard cursor <= next.audio.end + 0.000001 else {
                throw PodcastTeleprompterError.invalidSetting("The retimed script is longer than the episode")
            }
            if let last = next.pages.indices.last {
                next.pages[last].end = min(next.pages[last].end, next.audio.end)
            }
        }
    }

    public mutating func recordRehearsal(_ id: UUID, duration: TimeInterval) throws {
        let i = try index(of: id)
        guard duration.isFinite, duration > 0, duration <= 10_000_000 else {
            throw PodcastTeleprompterError.invalidSetting("Enter a rehearsal duration greater than zero")
        }
        try change { next in
            next.pages[i].rehearsals.append(duration)
            if next.pages[i].rehearsals.count > 50 {
                next.pages[i].rehearsals.removeFirst()
            }
        }
    }

    public mutating func clearRehearsals(_ id: UUID) throws {
        let i = try index(of: id)
        try change { $0.pages[i].rehearsals = [] }
    }

    public mutating func setReadingSpeed(_ speed: Int) throws {
        try change { $0.wordsPerMinute = speed }
    }

    public mutating func setDisplay(fontSize: Int, mirrored: Bool, followsPlayback: Bool) throws {
        try change { next in
            if !followsPlayback && next.followsPlayback {
                next.currentPageID = next.displayedPage?.id
            }
            next.fontSize = fontSize
            next.mirrored = mirrored
            next.followsPlayback = followsPlayback
        }
    }

    public mutating func select(_ id: UUID) throws {
        let i = try index(of: id)
        let start = pages[i].start
        try seekPlayback(to: start)
        currentPageID = id
    }

    public mutating func move(by offset: Int) throws {
        guard let current = displayedPage else { throw PodcastTeleprompterError.emptyScript }
        let i = try index(of: current.id)
        guard offset == -1 || offset == 1, pages.indices.contains(i + offset) else {
            throw PodcastTeleprompterError.invalidSetting("There is no teleprompter page in that direction")
        }
        try select(pages[i + offset].id)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let end = next.audio.end
                next.pages.removeAll { $0.end > end }
                if let id = next.currentPageID, !next.pages.contains(where: { $0.id == id }) {
                    next.currentPageID = next.pages.first?.id
                }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastTeleprompterDocument(
            format: "audio-player-podcast-teleprompter", version: 1,
            pages: pages, wordsPerMinute: wordsPerMinute
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastTeleprompterDocument.self, from: data)
        guard document.format == "audio-player-podcast-teleprompter", document.version == 1 else {
            throw PodcastTeleprompterError.invalidSetting("This teleprompter format or version is not supported")
        }
        var checked = self
        checked.pages = document.pages
        checked.wordsPerMinute = document.wordsPerMinute
        checked.currentPageID = nil
        try checked.validate()
        let imported = document.pages.map { original -> PodcastTeleprompterPage in
            var value = original
            value.id = UUID()
            return value
        }
        try change { next in
            if replacing {
                next.pages = imported
                next.wordsPerMinute = document.wordsPerMinute
                next.currentPageID = imported.first?.id
                next.restart()
            } else {
                next.pages.append(contentsOf: imported)
            }
            next.pages.sort { $0.start < $1.start }
            if next.currentPageID == nil { next.currentPageID = next.pages.first?.id }
        }
    }

    public func scriptText() -> String {
        pages.map { page in
            var lines = ["[\(AudioToolText.format(page.start)) - \(AudioToolText.format(page.end))] \(page.speaker)"]
            if !page.direction.isEmpty { lines.append("(" + page.direction + ")") }
            lines.append(page.text)
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    public func csvData() -> Data {
        var rows = ["speaker,start_seconds,end_seconds,words,pace,script,direction"]
        for page in pages {
            rows.append([
                page.speaker, String(page.start), String(page.end), String(page.words.count),
                pace(page).rawValue, page.text, page.direction
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastTeleprompterProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastTeleprompterProject) throws -> Void) throws {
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
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "Add teleprompter pages before playing")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the available segments")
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
