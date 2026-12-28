import Foundation

public enum SportsSide: String, Codable, CaseIterable, Identifiable, Sendable {
    case home
    case away

    public var id: String { rawValue }

    public var opponent: SportsSide {
        self == .home ? .away : .home
    }
}

public enum SportsEventKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case score
    case foul
    case penalty
    case substitution
    case commentary

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .score: return "Score"
        case .foul: return "Foul"
        case .penalty: return "Penalty"
        case .substitution: return "Substitution"
        case .commentary: return "Commentary"
        }
    }
}

public enum SportsMatchMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case scoring
    case leadChanges
    case highlights
    case entireEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Events"
        case .scoring: return "Scoring"
        case .leadChanges: return "Lead Changes"
        case .highlights: return "Highlights"
        case .entireEpisode: return "Entire Episode"
        }
    }
}

public struct SportsMatchEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var period: Int
    public var side: SportsSide
    public var kind: SportsEventKind
    public var player: String
    public var points: Int
    public var replacement: String
    public var highlight: Bool
    public var overturned: Bool

    public init(id: UUID = UUID(), title: String = "", start: TimeInterval = 0,
                end: TimeInterval = 5, period: Int = 1, side: SportsSide = .home,
                kind: SportsEventKind = .score, player: String = "", points: Int = 1,
                replacement: String = "", highlight: Bool = false, overturned: Bool = false) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.period = period
        self.side = side
        self.kind = kind
        self.player = player
        self.points = points
        self.replacement = replacement
        self.highlight = highlight
        self.overturned = overturned
    }

    public func cleaned() -> SportsMatchEvent {
        var value = self
        value.title = AudioToolText.clean(title)
        value.player = AudioToolText.clean(player)
        value.replacement = AudioToolText.clean(replacement)
        if value.kind != .score { value.points = 0 }
        if value.kind != .substitution { value.replacement = "" }
        if value.kind == .commentary { value.overturned = false }
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "event description", limit: 500)
        guard (1...12).contains(period) else {
            throw AudioToolError.invalid("Choose a period between 1 and 12")
        }
        try ListenerEntryValidation.note(player, limit: 100)
        try ListenerEntryValidation.note(replacement, limit: 100)
        if kind == .score {
            guard (1...100).contains(points) else {
                throw AudioToolError.invalid("A scoring event must award between 1 and 100 points")
            }
        } else {
            guard points == 0 else {
                throw AudioToolError.invalid("Only scoring events can award points")
            }
        }
        if kind == .substitution {
            try ListenerEntryValidation.text(player, label: "player leaving", limit: 100)
            try ListenerEntryValidation.text(replacement, label: "player entering", limit: 100)
            guard player.lowercased() != replacement.lowercased() else {
                throw AudioToolError.invalid("A player cannot substitute for themselves")
            }
        } else {
            guard replacement.isEmpty else {
                throw AudioToolError.invalid("Only substitutions can name a replacement player")
            }
        }
    }
}

public struct SportsScoreLine: Equatable, Identifiable, Sendable {
    public var id: UUID { eventID }
    public var eventID: UUID
    public var home: Int
    public var away: Int
    public var leadChange: Bool
}

public struct SportsPeriodScore: Equatable, Identifiable, Sendable {
    public var id: Int { period }
    public var period: Int
    public var home: Int
    public var away: Int
}

public struct SportsPlayerStats: Equatable, Identifiable, Sendable {
    public var id: String { side.rawValue + ":" + player.lowercased() }
    public var side: SportsSide
    public var player: String
    public var points: Int
    public var fouls: Int
    public var penalties: Int
}

public struct SportsMatchDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var homeTeam: String
    public var awayTeam: String
    public var events: [SportsMatchEvent]
}

public struct SportsMatchProject: AudioProject {
    public static let kindName = "sports match log"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var homeTeam = "Home"
    public var awayTeam = "Away"
    public var events: [SportsMatchEvent] = []
    public var mode = SportsMatchMode.all
    public var periodFilter: Int?
    public var sideFilter: SportsSide?
    public var contextSeconds: TimeInterval = 0
    public var finalized = false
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
        try Self.validateTeams(home: homeTeam, away: awayTeam)
        guard contextSeconds.isFinite, contextSeconds >= 0, contextSeconds <= 30 else {
            throw AudioToolError.invalid("Replay context must be between 0 and 30 seconds")
        }
        if let periodFilter, !(1...12).contains(periodFilter) {
            throw AudioToolError.invalid("Choose a period between 1 and 12")
        }
        guard events.count <= 300, Set(events.map { $0.id }).count == events.count else {
            throw AudioToolError.invalid("Save up to 300 match events with unique identifiers")
        }
        for event in events {
            try event.validate(audio: audio)
        }
        for index in events.indices.dropFirst() {
            guard events[index - 1].start <= events[index].start else {
                throw AudioToolError.invalid("Match events must be in time order")
            }
            guard events[index - 1].period <= events[index].period else {
                throw AudioToolError.invalid("Match periods cannot go backward in the recording")
            }
        }
        if finalized && events.isEmpty {
            throw AudioToolError.invalid("Add at least one event before finalizing the match")
        }
    }

    private static func validateTeams(home: String, away: String) throws {
        try ListenerEntryValidation.text(home, label: "home team", limit: 100)
        try ListenerEntryValidation.text(away, label: "away team", limit: 100)
        guard home.lowercased() != away.lowercased() else {
            throw AudioToolError.invalid("The two teams must have different names")
        }
    }

    public func team(_ side: SportsSide) -> String {
        side == .home ? homeTeam : awayTeam
    }

    public var scoreLines: [SportsScoreLine] {
        var home = 0
        var away = 0
        var leader = 0
        var result: [SportsScoreLine] = []
        for event in events {
            if !event.overturned && event.kind == .score {
                if event.side == .home {
                    home += event.points
                } else {
                    away += event.points
                }
            }
            let current = home == away ? 0 : (home > away ? 1 : -1)
            var changed = false
            if current != 0 {
                changed = current != leader
                leader = current
            }
            result.append(SportsScoreLine(eventID: event.id, home: home, away: away, leadChange: changed))
        }
        return result
    }

    public var homeScore: Int { scoreLines.last?.home ?? 0 }
    public var awayScore: Int { scoreLines.last?.away ?? 0 }

    public var resultText: String {
        let home = homeScore
        let away = awayScore
        if home == away {
            return finalized ? "Draw" : "Tied"
        }
        let winner = home > away ? homeTeam : awayTeam
        return finalized ? "Winner: \(winner) by \(abs(home - away))" : "Leader: \(winner) by \(abs(home - away))"
    }

    public var periods: [SportsPeriodScore] {
        var result: [SportsPeriodScore] = []
        for event in events {
            var index: Int
            if let existing = result.firstIndex(where: { $0.period == event.period }) {
                index = existing
            } else {
                result.append(SportsPeriodScore(period: event.period, home: 0, away: 0))
                index = result.count - 1
            }
            if !event.overturned && event.kind == .score {
                if event.side == .home {
                    result[index].home += event.points
                } else {
                    result[index].away += event.points
                }
            }
        }
        return result
    }

    public var playerStats: [SportsPlayerStats] {
        var result: [SportsPlayerStats] = []
        for event in events where !event.overturned && !event.player.isEmpty {
            let key = event.side.rawValue + ":" + event.player.lowercased()
            if !result.contains(where: { $0.id == key }) {
                result.append(SportsPlayerStats(side: event.side, player: event.player,
                                                points: 0, fouls: 0, penalties: 0))
            }
            guard let index = result.firstIndex(where: { $0.id == key }) else { continue }
            switch event.kind {
            case .score: result[index].points += event.points
            case .foul: result[index].fouls += 1
            case .penalty: result[index].penalties += 1
            case .substitution, .commentary: break
            }
        }
        return result.sorted {
            if $0.points != $1.points { return $0.points > $1.points }
            return $0.id < $1.id
        }
    }

    public var visibleEvents: [SportsMatchEvent] {
        let changes = Set(scoreLines.filter { $0.leadChange }.map { $0.eventID })
        return events.filter { event in
            if let periodFilter, event.period != periodFilter { return false }
            if let sideFilter, event.side != sideFilter { return false }
            switch mode {
            case .all, .entireEpisode: return true
            case .scoring: return event.kind == .score && !event.overturned
            case .leadChanges: return changes.contains(event.id)
            case .highlights: return event.highlight
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        if mode == .entireEpisode { return [audio] }
        return ListenerTimelinePlayback.merged(
            audio: audio,
            ranges: visibleEvents.map {
                ListenerTimeRange(max(audio.start, $0.start - contextSeconds),
                                  min(audio.end, $0.end + contextSeconds))
            }
        )
    }

    private mutating func change(_ body: (inout SportsMatchProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.events = next.events.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of eventID: UUID) throws -> Int {
        guard let index = events.firstIndex(where: { $0.id == eventID }) else {
            throw AudioToolError.invalid("This match event no longer exists")
        }
        return index
    }

    private func requireOpen() throws {
        guard !finalized else {
            throw AudioToolError.invalid("Reopen the match before changing its events or teams")
        }
    }

    public mutating func save(_ event: SportsMatchEvent) throws {
        try requireOpen()
        let value = event.cleaned()
        try change { next in
            if let index = next.events.firstIndex(where: { $0.id == value.id }) {
                next.events[index] = value
            } else {
                next.events.append(value)
            }
        }
    }

    public mutating func remove(_ eventID: UUID) throws {
        try requireOpen()
        let index = try index(of: eventID)
        try change { $0.events.remove(at: index) }
    }

    public mutating func setOverturned(_ overturned: Bool, for eventID: UUID) throws {
        try requireOpen()
        let index = try index(of: eventID)
        guard events[index].kind != .commentary else {
            throw AudioToolError.invalid("Commentary cannot be overturned")
        }
        try change { $0.events[index].overturned = overturned }
    }

    public mutating func setHighlight(_ highlight: Bool, for eventID: UUID) throws {
        let index = try index(of: eventID)
        try change { $0.events[index].highlight = highlight }
    }

    public mutating func markLeadChangesAsHighlights() throws {
        let changes = Set(scoreLines.filter { $0.leadChange }.map { $0.eventID })
        guard !changes.isEmpty else {
            throw AudioToolError.invalid("There are no lead changes to mark as highlights")
        }
        try change { next in
            for index in next.events.indices where changes.contains(next.events[index].id) {
                next.events[index].highlight = true
            }
        }
    }

    public mutating func setTeams(home: String, away: String) throws {
        try requireOpen()
        let home = AudioToolText.clean(home)
        let away = AudioToolText.clean(away)
        try Self.validateTeams(home: home, away: away)
        try change { next in
            next.homeTeam = home
            next.awayTeam = away
        }
    }

    public mutating func swapSides() throws {
        try requireOpen()
        try change { next in
            let home = next.homeTeam
            next.homeTeam = next.awayTeam
            next.awayTeam = home
            for index in next.events.indices {
                next.events[index].side = next.events[index].side.opponent
            }
            next.sideFilter = next.sideFilter?.opponent
        }
    }

    public mutating func setFinalized(_ value: Bool) throws {
        try change { $0.finalized = value }
    }

    public mutating func configure(mode: SportsMatchMode, period: Int?, side: SportsSide?,
                                   contextSeconds: TimeInterval) throws {
        try change { next in
            let changed = next.mode != mode || next.periodFilter != period || next.sideFilter != side
            next.mode = mode
            next.periodFilter = period
            next.sideFilter = side
            next.contextSeconds = contextSeconds
            if changed { next.restart() }
        }
    }

    public mutating func select(_ eventID: UUID) throws {
        let event = events[try index(of: eventID)]
        if mode != .entireEpisode && !visibleEvents.contains(where: { $0.id == eventID }) {
            throw AudioToolError.invalid("This event is hidden by the current filters")
        }
        let start = mode == .entireEpisode ? event.start : max(audio.start, event.start - contextSeconds)
        try seekPlayback(to: start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try requireOpen()
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.events.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no match events available with these filters")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the match events")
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
        return try ListenerEntryValidation.encode(SportsMatchDocument(
            format: "audio-player-sports-match-log", version: 1,
            homeTeam: homeTeam, awayTeam: awayTeam, events: events
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        try requireOpen()
        let document = try ListenerEntryValidation.decode(SportsMatchDocument.self, from: data)
        guard document.format == "audio-player-sports-match-log", document.version == 1 else {
            throw AudioToolError.invalid("This sports match format or version is not supported")
        }
        let home = AudioToolText.clean(document.homeTeam)
        let away = AudioToolText.clean(document.awayTeam)
        try Self.validateTeams(home: home, away: away)
        guard document.events.count <= 300 else {
            throw AudioToolError.invalid("Save up to 300 match events with unique identifiers")
        }
        let useImportedTeams = replacing || events.isEmpty
        if !useImportedTeams {
            guard home.lowercased() == homeTeam.lowercased(),
                  away.lowercased() == awayTeam.lowercased() else {
                throw AudioToolError.invalid("The imported teams do not match this match. Replace existing events or change the team names")
            }
        }
        let imported = try document.events.map { event -> SportsMatchEvent in
            var value = event.cleaned()
            try value.validate(audio: audio)
            value.id = UUID()
            return value
        }
        try change { next in
            next.events = (replacing ? [] : next.events) + imported
            if useImportedTeams {
                next.homeTeam = home
                next.awayTeam = away
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["description,start_seconds,end_seconds,period,team,event,player,points,replacement,highlight,overturned,home_score,away_score"]
        let lines = scoreLines
        for (index, event) in events.enumerated() {
            let line = lines[index]
            rows.append([
                ListenerCSV.field(event.title),
                String(event.start),
                String(event.end),
                String(event.period),
                ListenerCSV.field(team(event.side)),
                ListenerCSV.field(event.kind.title),
                ListenerCSV.field(event.player),
                String(event.points),
                ListenerCSV.field(event.replacement),
                event.highlight ? "true" : "false",
                event.overturned ? "true" : "false",
                String(line.home),
                String(line.away)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
