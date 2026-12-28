import Foundation

public enum ListeningHuntCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case sound
    case phrase
    case music
    case person

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sound: return "Sound"
        case .phrase: return "Phrase"
        case .music: return "Music"
        case .person: return "Person"
        }
    }
}

public enum ListeningHuntMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case entireEpisode
    case discoveries

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .entireEpisode: return "Listen and Search"
        case .discoveries: return "Replay Discoveries"
        }
    }
}

public struct ListeningHuntDiscovery: Codable, Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public var note: String

    public init(start: TimeInterval, end: TimeInterval, note: String = "") {
        self.start = start
        self.end = end
        self.note = note
    }
}

public struct ListeningHuntTarget: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var category: ListeningHuntCategory
    public var hint: String
    public var points: Int
    public var hintUsed: Bool
    public var discovery: ListeningHuntDiscovery?

    public init(id: UUID = UUID(), title: String = "", category: ListeningHuntCategory = .sound,
                hint: String = "", points: Int = 10, hintUsed: Bool = false,
                discovery: ListeningHuntDiscovery? = nil) {
        self.id = id
        self.title = title
        self.category = category
        self.hint = hint
        self.points = points
        self.hintUsed = hintUsed
        self.discovery = discovery
    }

    public var earnedPoints: Int {
        guard discovery != nil else { return 0 }
        return hintUsed ? max(1, points / 2) : points
    }

    public func cleaned() -> ListeningHuntTarget {
        var value = self
        value.title = AudioToolText.clean(title)
        value.hint = AudioToolText.clean(hint)
        if var found = value.discovery {
            found.note = AudioToolText.clean(found.note)
            value.discovery = found
        }
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.text(title, label: "target")
        try ListenerEntryValidation.note(hint, limit: 500)
        guard (1...100).contains(points) else {
            throw AudioToolError.invalid("Target points must be between 1 and 100")
        }
        if hintUsed && hint.isEmpty {
            throw AudioToolError.invalid("A target without a hint cannot use a hint")
        }
        if let discovery {
            try ListenerEntryValidation.range(start: discovery.start, end: discovery.end, audio: audio)
            try ListenerEntryValidation.note(discovery.note, limit: 1000)
        }
    }
}

public struct ListeningHuntRound: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var score: Int
    public var maximumScore: Int
    public var targetCount: Int
    public var hintsUsed: Int

    public init(id: UUID = UUID(), score: Int, maximumScore: Int, targetCount: Int, hintsUsed: Int) {
        self.id = id
        self.score = score
        self.maximumScore = maximumScore
        self.targetCount = targetCount
        self.hintsUsed = hintsUsed
    }
}

public struct ListeningHuntDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var targets: [ListeningHuntTarget]
}

public struct ListeningScavengerHuntProject: AudioProject {
    public static let kindName = "listening scavenger hunt"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var targets: [ListeningHuntTarget] = []
    public var sequential = false
    public var mode = ListeningHuntMode.entireEpisode
    public var rounds: [ListeningHuntRound] = []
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
        guard targets.count <= 100, Set(targets.map(\.id)).count == targets.count else {
            throw AudioToolError.invalid("Save up to 100 hunt targets with unique identifiers")
        }
        var titles = Set<String>()
        for target in targets {
            try target.validate(audio: audio)
            let key = Self.key(target.title)
            guard titles.insert(key).inserted else {
                throw AudioToolError.invalid("Each hunt target must have a different name")
            }
        }
        guard rounds.count <= 50, Set(rounds.map(\.id)).count == rounds.count else {
            throw AudioToolError.invalid("Saved hunt rounds are invalid")
        }
        for round in rounds {
            guard (1...100).contains(round.targetCount),
                  round.maximumScore >= round.targetCount,
                  round.maximumScore <= round.targetCount * 100,
                  round.score >= 0, round.score <= round.maximumScore,
                  (0...round.targetCount).contains(round.hintsUsed) else {
                throw AudioToolError.invalid("A saved hunt round has an invalid score")
            }
        }
    }

    private static func key(_ title: String) -> String {
        AudioToolText.clean(title).folding(options: [.caseInsensitive, .diacriticInsensitive],
                                           locale: Locale(identifier: "en_US_POSIX"))
    }

    public var score: Int { targets.reduce(0) { $0 + $1.earnedPoints } }
    public var maximumScore: Int { targets.reduce(0) { $0 + $1.points } }
    public var foundCount: Int { targets.filter { $0.discovery != nil }.count }
    public var progress: Double { targets.isEmpty ? 0 : Double(foundCount) / Double(targets.count) }
    public var isComplete: Bool { !targets.isEmpty && foundCount == targets.count }
    public var bestScore: Int { rounds.map(\.score).max() ?? 0 }

    public var playbackSegments: [AudioToolSegment] {
        switch mode {
        case .entireEpisode:
            return [audio]
        case .discoveries:
            let ranges = targets.compactMap { target -> ListenerTimeRange? in
                guard let found = target.discovery else { return nil }
                return ListenerTimeRange(found.start, found.end)
            }
            return ListenerTimelinePlayback.merged(audio: audio, ranges: ranges)
        }
    }

    private mutating func change(_ body: (inout ListeningScavengerHuntProject) throws -> Void) throws {
        var next = self
        try body(&next)
        if next.sequential {
            var missing = false
            for target in next.targets {
                if target.discovery == nil {
                    missing = true
                } else if missing {
                    throw AudioToolError.invalid("This change would put discoveries out of order. Turn off Find targets in order or reset the round first")
                }
            }
        }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of targetID: UUID) throws -> Int {
        guard let index = targets.firstIndex(where: { $0.id == targetID }) else {
            throw AudioToolError.invalid("This hunt target no longer exists")
        }
        return index
    }

    public func isUnlocked(_ targetID: UUID) -> Bool {
        guard let index = targets.firstIndex(where: { $0.id == targetID }) else { return false }
        guard sequential else { return true }
        return targets[..<index].allSatisfy { $0.discovery != nil }
    }

    public mutating func save(_ target: ListeningHuntTarget) throws {
        let value = target.cleaned()
        try change { next in
            if let index = next.targets.firstIndex(where: { $0.id == value.id }) {
                var updated = next.targets[index]
                let previous = updated
                updated.title = value.title
                updated.category = value.category
                updated.hint = value.hint
                updated.points = value.points
                if previous.title != updated.title || previous.category != updated.category ||
                    previous.hint != updated.hint || previous.points != updated.points {
                    updated.discovery = nil
                    updated.hintUsed = false
                }
                next.targets[index] = updated
            } else {
                var added = value
                added.discovery = nil
                added.hintUsed = false
                next.targets.append(added)
            }
        }
    }

    public mutating func remove(_ targetID: UUID) throws {
        let index = try index(of: targetID)
        try change { $0.targets.remove(at: index) }
    }

    public mutating func move(_ targetID: UUID, by offset: Int) throws {
        let index = try index(of: targetID)
        guard offset == -1 || offset == 1, targets.indices.contains(index + offset) else {
            throw AudioToolError.invalid("This target cannot move further in that direction")
        }
        try change { $0.targets.swapAt(index, index + offset) }
    }

    @discardableResult
    public mutating func addStarterTargets() throws -> Int {
        let starters = [
            ListeningHuntTarget(title: "Laughter", category: .sound, hint: "Listen for a reaction to a joke", points: 10),
            ListeningHuntTarget(title: "Background music", category: .music, hint: "Listen near the introduction or a transition", points: 10),
            ListeningHuntTarget(title: "A spoken number", category: .phrase, hint: "Dates, times, and quantities count", points: 20),
            ListeningHuntTarget(title: "Someone introduced by name", category: .person, hint: "Listen for a host introducing a guest", points: 20),
            ListeningHuntTarget(title: "A sound recorded outdoors", category: .sound, hint: "Wind, birds, or traffic may be audible", points: 30)
        ]
        var added = 0
        try change { next in
            var existing = Set(next.targets.map { Self.key($0.title) })
            for starter in starters where existing.insert(Self.key(starter.title)).inserted {
                next.targets.append(starter)
                added += 1
            }
        }
        return added
    }

    public mutating func revealHint(_ targetID: UUID) throws {
        let index = try index(of: targetID)
        guard targets[index].discovery == nil else {
            throw AudioToolError.invalid("This target has already been found")
        }
        guard isUnlocked(targetID) else {
            throw AudioToolError.invalid("Find the earlier targets before using this hint")
        }
        guard !targets[index].hint.isEmpty else {
            throw AudioToolError.invalid("This target does not have a hint")
        }
        try change { $0.targets[index].hintUsed = true }
    }

    public mutating func discover(_ targetID: UUID, discovery: ListeningHuntDiscovery) throws {
        let index = try index(of: targetID)
        guard isUnlocked(targetID) else {
            throw AudioToolError.invalid("Find the earlier targets first")
        }
        var value = discovery
        value.note = AudioToolText.clean(value.note)
        try change { $0.targets[index].discovery = value }
    }

    public func discoveryAroundCurrentPosition() -> ListeningHuntDiscovery {
        let current = min(max(position, audio.start), audio.end)
        var start = max(audio.start, current - 3)
        let end = min(audio.end, max(current + 2, audio.start + 0.1))
        if end - start < 0.1 {
            start = max(audio.start, end - 0.1)
        }
        return ListeningHuntDiscovery(start: start, end: end)
    }

    public mutating func discoverAtCurrentPosition(_ targetID: UUID) throws {
        try discover(targetID, discovery: discoveryAroundCurrentPosition())
    }

    public mutating func clearDiscovery(_ targetID: UUID) throws {
        let index = try index(of: targetID)
        try change { next in
            next.targets[index].discovery = nil
            if next.sequential {
                for later in next.targets.indices where later > index {
                    next.targets[later].discovery = nil
                    next.targets[later].hintUsed = false
                }
            }
        }
    }

    public mutating func setSequential(_ enabled: Bool) throws {
        if enabled {
            var missing = false
            for target in targets {
                if target.discovery == nil {
                    missing = true
                } else if missing {
                    throw AudioToolError.invalid("Current discoveries are out of order. Reorder the targets or reset this round first")
                }
            }
        }
        try change { $0.sequential = enabled }
    }

    public mutating func setMode(_ mode: ListeningHuntMode) throws {
        guard self.mode != mode else { return }
        try change { next in
            next.mode = mode
            next.restart()
        }
    }

    public mutating func resetRound() throws {
        try change { next in
            for index in next.targets.indices {
                next.targets[index].discovery = nil
                next.targets[index].hintUsed = false
            }
            next.mode = .entireEpisode
            next.restart()
        }
    }

    public mutating func finishRound() throws {
        guard isComplete else {
            throw AudioToolError.invalid("Find every target before finishing this round")
        }
        let round = ListeningHuntRound(score: score, maximumScore: maximumScore,
                                       targetCount: targets.count,
                                       hintsUsed: targets.filter(\.hintUsed).count)
        var next = self
        next.rounds.append(round)
        if next.rounds.count > 50 {
            next.rounds.removeFirst(next.rounds.count - 50)
        }
        try next.resetRound()
        self = next
    }

    public mutating func select(_ targetID: UUID) throws {
        let target = targets[try index(of: targetID)]
        guard let found = target.discovery else {
            throw AudioToolError.invalid("This target has not been found yet")
        }
        try change { next in
            next.mode = .discoveries
            try next.seekPlayback(to: found.start)
        }
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                var cleared = false
                for index in next.targets.indices {
                    if let found = next.targets[index].discovery, found.end > next.audio.end {
                        next.targets[index].discovery = nil
                        cleared = true
                    } else if cleared && next.sequential {
                        next.targets[index].discovery = nil
                        next.targets[index].hintUsed = false
                    }
                }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "Find a target before replaying discoveries")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the scavenger hunt")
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
        let definitions = targets.map { target -> ListeningHuntTarget in
            var value = target
            value.discovery = nil
            value.hintUsed = false
            return value
        }
        return try ListenerEntryValidation.encode(ListeningHuntDocument(
            format: "audio-player-listening-scavenger-hunt", version: 1, targets: definitions
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(ListeningHuntDocument.self, from: data)
        guard document.format == "audio-player-listening-scavenger-hunt", document.version == 1 else {
            throw AudioToolError.invalid("This scavenger hunt format or version is not supported")
        }
        guard !document.targets.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any hunt targets")
        }
        let imported = document.targets.map { target -> ListeningHuntTarget in
            var value = target.cleaned()
            value.id = UUID()
            value.discovery = nil
            value.hintUsed = false
            return value
        }
        try change { next in
            next.targets = (replacing ? [] : next.targets) + imported
        }
    }

    public func csvData() -> Data {
        var lines = ["target,category,points,earned_points,hint_used,start_seconds,end_seconds,note"]
        for target in targets {
            lines.append([
                ListenerCSV.field(target.title),
                ListenerCSV.field(target.category.title),
                String(target.points),
                String(target.earnedPoints),
                target.hintUsed ? "yes" : "no",
                target.discovery.map { String($0.start) } ?? "",
                target.discovery.map { String($0.end) } ?? "",
                ListenerCSV.field(target.discovery?.note ?? "")
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
