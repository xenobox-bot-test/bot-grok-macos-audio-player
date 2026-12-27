import Foundation

public enum ListeningMood: String, Codable, CaseIterable, Identifiable, Sendable {
    case joyful
    case calm
    case inspired
    case curious
    case sad
    case tense
    case bored

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .joyful: return "Joyful"
        case .calm: return "Calm"
        case .inspired: return "Inspired"
        case .curious: return "Curious"
        case .sad: return "Sad"
        case .tense: return "Tense"
        case .bored: return "Bored"
        }
    }
}

public enum MoodPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case episode
    case selectedMoments

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .episode: return "Entire Episode"
        case .selectedMoments: return "Selected Moods Only"
        }
    }
}

public enum MoodPlaybackOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case chronological
    case strongest

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .chronological: return "Chronological"
        case .strongest: return "Strongest First"
        }
    }
}

public struct ListeningMoodMoment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var start: TimeInterval
    public var end: TimeInterval
    public var mood: ListeningMood
    public var intensity: Int
    public var note: String

    public init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval,
                mood: ListeningMood = .calm, intensity: Int = 3, note: String = "") {
        self.id = id
        self.start = start
        self.end = end
        self.mood = mood
        self.intensity = intensity
        self.note = note
    }
}

public struct ListeningMoodSummary: Equatable, Identifiable, Sendable {
    public var mood: ListeningMood
    public var count: Int
    public var duration: TimeInterval
    public var averageIntensity: Double

    public var id: ListeningMood { mood }
}

public struct ListeningMoodTransition: Equatable, Sendable {
    public var from: ListeningMood
    public var to: ListeningMood
    public var time: TimeInterval
}

public struct ListeningMoodDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var moments: [ListeningMoodMoment]

    public init(episodeTitle: String, moments: [ListeningMoodMoment]) {
        self.format = "audio-player-listening-moods"
        self.version = 1
        self.episodeTitle = episodeTitle
        self.moments = moments
    }
}

public struct ListeningMoodProject: AudioProject {
    public static let kindName = "listening mood map"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var moments: [ListeningMoodMoment] = []
    public var mode = MoodPlaybackMode.episode
    public var selectedMoods: [ListeningMood] = ListeningMood.allCases
    public var minimumIntensity = 1
    public var order = MoodPlaybackOrder.chronological
    public var position: TimeInterval = 0
    public var currentMomentID: UUID?
    public var finished = false
    public var checkInInterval: TimeInterval = 0
    public var pendingCheckIn = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var queue: [ListeningMoodMoment] {
        let matching = moments.filter {
            selectedMoods.contains($0.mood) && $0.intensity >= minimumIntensity
        }
        if order == .strongest {
            return matching.sorted {
                if $0.intensity != $1.intensity { return $0.intensity > $1.intensity }
                return $0.start < $1.start
            }
        }
        return matching
    }

    public var currentMoment: ListeningMoodMoment? {
        moments.first { $0.id == currentMomentID }
    }

    public var summaries: [ListeningMoodSummary] {
        ListeningMood.allCases.compactMap { mood in
            let matching = moments.filter { $0.mood == mood }.sorted { $0.start < $1.start }
            guard !matching.isEmpty else { return nil }
            var duration = 0.0
            var coveredEnd = audio.start
            for moment in matching {
                let start = max(coveredEnd, moment.start)
                if moment.end > start {
                    duration += moment.end - start
                }
                coveredEnd = max(coveredEnd, moment.end)
            }
            let average = Double(matching.reduce(0) { $0 + $1.intensity }) / Double(matching.count)
            return ListeningMoodSummary(mood: mood, count: matching.count,
                                        duration: duration, averageIntensity: average)
        }
    }

    public var dominantMood: ListeningMood? {
        summaries.sorted {
            if $0.duration != $1.duration { return $0.duration > $1.duration }
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.mood.rawValue < $1.mood.rawValue
        }.first?.mood
    }

    public var transitions: [ListeningMoodTransition] {
        guard moments.count > 1 else { return [] }
        var result: [ListeningMoodTransition] = []
        for index in 1..<moments.count where moments[index - 1].mood != moments[index].mood {
            result.append(ListeningMoodTransition(from: moments[index - 1].mood,
                                                  to: moments[index].mood,
                                                  time: moments[index].start))
        }
        return result
    }

    public func validate() throws {
        try audio.validate()
        guard moments.count <= 500, Set(moments.map(\.id)).count == moments.count else {
            throw AudioToolError.invalid("A mood map can contain up to 500 moments with unique identifiers")
        }
        for (index, moment) in moments.enumerated() {
            guard AudioToolText.validTime(moment.start), AudioToolText.validTime(moment.end),
                  moment.start >= audio.start, moment.end <= audio.end,
                  moment.end - moment.start >= 0.1 - 0.000000001 else {
                throw AudioToolError.invalid("Each mood moment must be inside the episode and last at least 0.1 seconds")
            }
            guard (1...5).contains(moment.intensity) else {
                throw AudioToolError.invalid("Mood intensity must be between 1 and 5")
            }
            guard moment.note.count <= 2000, moment.note == AudioToolText.clean(moment.note) else {
                throw AudioToolError.invalid("Notes can contain up to 2000 characters without surrounding whitespace")
            }
            if index > 0 && moments[index - 1].start > moment.start {
                throw AudioToolError.invalid("Mood moments must be in time order")
            }
        }
        guard Set(selectedMoods).count == selectedMoods.count, (1...5).contains(minimumIntensity) else {
            throw AudioToolError.invalid("The mood filter is invalid")
        }
        guard checkInInterval == 0 || (checkInInterval.isFinite && checkInInterval >= 10 && checkInInterval <= 3600) else {
            throw AudioToolError.invalid("Choose a check-in interval between 10 seconds and 60 minutes")
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if let currentMomentID {
            guard mode == .selectedMoments,
                  let moment = queue.first(where: { $0.id == currentMomentID }),
                  position >= moment.start, position <= moment.end else {
                throw AudioToolError.invalid("The current mood moment does not match the saved position")
            }
        }
        if pendingCheckIn && (mode != .episode || checkInInterval == 0 || finished) {
            throw AudioToolError.invalid("The saved mood check-in is invalid")
        }
    }

    private mutating func change(_ body: (inout ListeningMoodProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.moments = next.moments.enumerated().sorted {
            if $0.element.start == $1.element.start { return $0.offset < $1.offset }
            return $0.element.start < $1.element.start
        }.map(\.element)
        try next.validate()
        self = next
    }

    private mutating func reconcileQueue() {
        guard mode == .selectedMoments else {
            currentMomentID = nil
            return
        }
        if let current = queue.first(where: { $0.id == currentMomentID }) {
            position = min(current.end, max(current.start, position))
        } else if let first = queue.first {
            currentMomentID = first.id
            position = first.start
            finished = false
        } else {
            currentMomentID = nil
            finished = false
        }
    }

    public mutating func save(_ moment: ListeningMoodMoment) throws {
        var value = moment
        value.note = AudioToolText.clean(value.note)
        let saved = value
        try change { next in
            if let index = next.moments.firstIndex(where: { $0.id == saved.id }) {
                next.moments[index] = saved
            } else {
                next.moments.append(saved)
            }
            next.moments = next.sortedMoments()
            next.reconcileQueue()
        }
    }

    private func sortedMoments() -> [ListeningMoodMoment] {
        moments.enumerated().sorted {
            if $0.element.start == $1.element.start { return $0.offset < $1.offset }
            return $0.element.start < $1.element.start
        }.map(\.element)
    }

    public mutating func remove(_ id: UUID) throws {
        try change { next in
            guard next.moments.contains(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This mood moment no longer exists")
            }
            let previousQueue = next.queue
            let previousIndex = previousQueue.firstIndex { $0.id == id }
            next.moments.removeAll { $0.id == id }
            if next.currentMomentID == id {
                let remaining = next.queue
                if let previousIndex, previousIndex < remaining.count {
                    next.currentMomentID = remaining[previousIndex].id
                    next.position = remaining[previousIndex].start
                } else if let first = remaining.first {
                    next.currentMomentID = first.id
                    next.position = first.start
                } else {
                    next.currentMomentID = nil
                }
                next.finished = false
            }
            next.reconcileQueue()
        }
    }

    public mutating func configure(mode: MoodPlaybackMode, moods: [ListeningMood],
                                   minimumIntensity: Int, order: MoodPlaybackOrder) throws {
        try change { next in
            let previousPosition = next.position
            next.mode = mode
            next.selectedMoods = ListeningMood.allCases.filter { moods.contains($0) }
            next.minimumIntensity = minimumIntensity
            next.order = order
            next.finished = false
            next.pendingCheckIn = false
            next.currentMomentID = nil
            if mode == .selectedMoments {
                if let first = next.queue.first {
                    next.currentMomentID = first.id
                    next.position = first.start
                }
            } else {
                next.position = min(previousPosition, next.audio.end)
                if next.position >= next.audio.end {
                    next.position = next.audio.start
                }
            }
        }
    }

    public mutating func setCheckInInterval(_ interval: TimeInterval) throws {
        try change { next in
            next.checkInInterval = interval
            next.pendingCheckIn = false
        }
    }

    public mutating func dismissCheckIn() {
        pendingCheckIn = false
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            if removeOutOfRange {
                next.moments.removeAll { $0.end > track.duration }
            }
            next.restart()
        }
    }

    public mutating func restart() {
        finished = false
        pendingCheckIn = false
        currentMomentID = nil
        position = audio.start
        if mode == .selectedMoments, let first = queue.first {
            currentMomentID = first.id
            position = first.start
        }
    }

    public mutating func selectMoment(_ id: UUID) throws {
        guard let moment = moments.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This mood moment no longer exists")
        }
        finished = false
        pendingCheckIn = false
        position = moment.start
        if mode == .selectedMoments {
            if !selectedMoods.contains(moment.mood) {
                selectedMoods = ListeningMood.allCases.filter {
                    selectedMoods.contains($0) || $0 == moment.mood
                }
            }
            minimumIntensity = min(minimumIntensity, moment.intensity)
            currentMomentID = moment.id
        }
    }

    public mutating func moveToNextMoment() throws {
        guard mode == .selectedMoments else {
            throw AudioToolError.invalid("Switch to selected moods to move through mood moments")
        }
        let items = queue
        guard let index = items.firstIndex(where: { $0.id == currentMomentID }) else {
            throw AudioToolError.invalid("There is no current mood moment")
        }
        if index + 1 < items.count {
            currentMomentID = items[index + 1].id
            position = items[index + 1].start
            finished = false
        } else {
            finished = true
            position = items[index].end
        }
    }

    public mutating func preparePlayback() throws {
        if finished { restart() }
        pendingCheckIn = false
        if mode == .selectedMoments {
            reconcileQueue()
            guard let moment = currentMoment else {
                throw AudioToolError.invalid("No mood moments match the selected moods and intensity")
            }
            if position >= moment.end - 0.001 {
                position = moment.start
            }
        } else if position >= audio.end - 0.001 {
            position = audio.start
        }
    }

    private var nextCheckIn: TimeInterval? {
        guard mode == .episode, checkInInterval > 0 else { return nil }
        let elapsed = position - audio.start
        let count = floor((elapsed + 0.001) / checkInInterval) + 1
        let next = audio.start + count * checkInInterval
        guard next < audio.end - 0.1 else { return nil }
        return next
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        if mode == .selectedMoments, let moment = currentMoment {
            var segment = audio
            segment.start = moment.start
            segment.end = moment.end
            return AudioProjectCursor(segment: segment, position: position)
        }
        var segment = audio
        if let nextCheckIn {
            segment.end = nextCheckIn
        }
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        guard position.isFinite else { return }
        if mode == .selectedMoments, let moment = currentMoment {
            self.position = min(moment.end, max(moment.start, position))
        } else {
            self.position = min(audio.end, max(audio.start, position))
        }
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if mode == .selectedMoments {
            try moveToNextMoment()
            return finished ? .stop("Finished the selected mood moments") : .continuePlaying
        }
        if position >= audio.end - 0.001 {
            position = audio.end
            finished = true
            pendingCheckIn = false
            return .stop("Finished the episode")
        }
        if checkInInterval > 0 {
            pendingCheckIn = true
            return .stop("How does this part of the episode make you feel?")
        }
        return .continuePlaying
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        guard position.isFinite, position >= audio.start, position < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        if mode == .selectedMoments {
            if let current = currentMoment, position >= current.start, position < current.end {
                self.position = position
            } else if let match = queue.first(where: { position >= $0.start && position < $0.end }) {
                currentMomentID = match.id
                self.position = position
            } else {
                throw AudioToolError.invalid("Choose a time inside one of the selected mood moments")
            }
        } else {
            self.position = position
        }
        finished = false
        pendingCheckIn = false
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        guard let cursor = try? playbackCursor() else { return .stop }
        if cursor.segment != segment || position < segment.start || position >= segment.end {
            return .restart
        }
        return .keep
    }

    public func documentData() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(ListeningMoodDocument(episodeTitle: audio.sourceTitle, moments: moments))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document: ListeningMoodDocument
        do {
            document = try JSONDecoder().decode(ListeningMoodDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid listening mood document")
        }
        guard document.format == "audio-player-listening-moods", document.version == 1 else {
            throw AudioToolError.invalid("This listening mood format or version is not supported")
        }
        try importMoments(document.moments, replacing: replacing)
    }

    private mutating func importMoments(_ imported: [ListeningMoodMoment], replacing: Bool) throws {
        guard !imported.isEmpty else {
            throw AudioToolError.invalid("There are no mood moments to import")
        }
        try change { next in
            let values = imported.map { moment -> ListeningMoodMoment in
                var value = moment
                value.id = UUID()
                value.note = AudioToolText.clean(value.note)
                return value
            }
            next.moments = (replacing ? [] : next.moments) + values
            next.moments = next.sortedMoments()
            if replacing {
                next.restart()
            } else {
                next.reconcileQueue()
            }
        }
    }

    public static func parseText(_ text: String) throws -> [ListeningMoodMoment] {
        let lines = text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var result: [ListeningMoodMoment] = []
        for (index, raw) in lines.enumerated() {
            let line = AudioToolText.clean(raw)
            if line.isEmpty { continue }
            do {
                let fields = line.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false)
                    .map { AudioToolText.clean(String($0)) }
                guard fields.count == 3 || fields.count == 4 else {
                    throw AudioToolError.invalid("Use start - end | mood | intensity | note")
                }
                let range = fields[0].components(separatedBy: "-").map { AudioToolText.clean($0) }
                guard range.count == 2 else {
                    throw AudioToolError.invalid("Enter a start and end time separated by -")
                }
                let start = try AudioToolText.parse(range[0])
                let end = try AudioToolText.parse(range[1])
                guard end - start >= 0.1 else {
                    throw AudioToolError.invalid("The end must be at least 0.1 seconds after the start")
                }
                guard let mood = ListeningMood(rawValue: fields[1].lowercased()) else {
                    throw AudioToolError.invalid("Unknown mood \(fields[1])")
                }
                guard let intensity = Int(fields[2]), (1...5).contains(intensity) else {
                    throw AudioToolError.invalid("Mood intensity must be between 1 and 5")
                }
                let note = fields.count == 4 ? fields[3] : ""
                guard note.count <= 2000 else {
                    throw AudioToolError.invalid("Notes can contain up to 2000 characters")
                }
                result.append(ListeningMoodMoment(start: start, end: end, mood: mood,
                                                  intensity: intensity, note: note))
            } catch {
                throw AudioToolError.invalid("Line \(index + 1): \(error.localizedDescription)")
            }
        }
        guard !result.isEmpty else {
            throw AudioToolError.invalid("The text does not contain any mood moments")
        }
        return result
    }

    public mutating func importText(_ data: Data, replacing: Bool) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("The text file must use UTF-8")
        }
        try importMoments(Self.parseText(text), replacing: replacing)
    }

    public func textData() -> Data {
        let lines = moments.map { moment in
            let note = moment.note.components(separatedBy: .newlines).joined(separator: " ")
            return "\(String(moment.start)) - \(String(moment.end)) | \(moment.mood.rawValue) | \(moment.intensity) | \(note)"
        }
        return Data((lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")).utf8)
    }

    public func csvData() -> Data {
        var rows = ["start_seconds,end_seconds,mood,intensity,note"]
        for moment in moments {
            rows.append([
                String(moment.start),
                String(moment.end),
                moment.mood.rawValue,
                String(moment.intensity),
                ListenerCSV.field(moment.note)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
