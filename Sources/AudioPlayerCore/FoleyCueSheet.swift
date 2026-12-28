import Foundation

public enum FoleyCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case footsteps
    case props
    case cloth
    case ambience
    case impact

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .footsteps: return "Footsteps"
        case .props: return "Props"
        case .cloth: return "Clothing"
        case .ambience: return "Ambience"
        case .impact: return "Impacts"
        }
    }
}

public enum FoleyMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case pending
    case approved
    case conflicts
    case entireEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Cues"
        case .pending: return "Pending"
        case .approved: return "Approved"
        case .conflicts: return "Conflicts"
        case .entireEpisode: return "Entire Episode"
        }
    }
}

public struct FoleyTake: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var performer: String
    public var rating: Int
    public var note: String

    public init(id: UUID = UUID(), performer: String, rating: Int, note: String = "") {
        self.id = id
        self.performer = performer
        self.rating = rating
        self.note = note
    }
}

public struct FoleyCue: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var category: FoleyCategory
    public var performer: String
    public var props: [String]
    public var notes: String
    public var takes: [FoleyTake]
    public var approvedTakeID: UUID?

    public init(id: UUID = UUID(), title: String = "", start: TimeInterval = 0,
                end: TimeInterval = 5, category: FoleyCategory = .props,
                performer: String = "", props: [String] = [], notes: String = "",
                takes: [FoleyTake] = [], approvedTakeID: UUID? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.category = category
        self.performer = performer
        self.props = props
        self.notes = notes
        self.takes = takes
        self.approvedTakeID = approvedTakeID
    }

    public func cleaned() -> FoleyCue {
        var value = self
        value.title = AudioToolText.clean(title)
        value.performer = AudioToolText.clean(performer)
        value.notes = AudioToolText.clean(notes)
        var seen = Set<String>()
        value.props = []
        for prop in props {
            let cleaned = AudioToolText.clean(prop)
            if !cleaned.isEmpty && seen.insert(cleaned.lowercased()).inserted {
                value.props.append(cleaned)
            }
        }
        value.takes = takes.map {
            var take = $0
            take.performer = AudioToolText.clean(take.performer)
            take.note = AudioToolText.clean(take.note)
            return take
        }
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "cue title", limit: 200)
        try ListenerEntryValidation.note(performer, limit: 100)
        try ListenerEntryValidation.note(notes, limit: 2000)
        guard props.count <= 20, Set(props.map { $0.lowercased() }).count == props.count else {
            throw AudioToolError.invalid("A cue can use up to 20 different props")
        }
        for prop in props {
            try ListenerEntryValidation.text(prop, label: "prop", limit: 100)
        }
        guard takes.count <= 30, Set(takes.map { $0.id }).count == takes.count else {
            throw AudioToolError.invalid("A cue can have up to 30 takes with unique identifiers")
        }
        for take in takes {
            try ListenerEntryValidation.text(take.performer, label: "performer", limit: 100)
            try ListenerEntryValidation.note(take.note, limit: 1000)
            guard (1...5).contains(take.rating) else {
                throw AudioToolError.invalid("Take ratings must be between 1 and 5")
            }
        }
        if let approvedTakeID {
            guard let take = takes.first(where: { $0.id == approvedTakeID }) else {
                throw AudioToolError.invalid("The approved take no longer exists")
            }
            guard take.performer.lowercased() == performer.lowercased() else {
                throw AudioToolError.invalid("The approved take must belong to the assigned performer")
            }
        }
    }

    public func overlaps(_ other: FoleyCue, reset: TimeInterval) -> Bool {
        start < other.end + reset && other.start < end + reset
    }
}

public struct FoleyPerformerSummary: Equatable, Identifiable, Sendable {
    public var id: String { performer.lowercased() }
    public var performer: String
    public var cues: Int
    public var approved: Int
    public var duration: TimeInterval
}

public struct FoleyPropSummary: Equatable, Identifiable, Sendable {
    public var id: String { prop.lowercased() }
    public var prop: String
    public var cues: Int
    public var firstUse: TimeInterval
}

public struct FoleyDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var resetSeconds: TimeInterval
    public var cues: [FoleyCue]
}

public struct FoleyProject: AudioProject {
    public static let kindName = "foley cue sheet"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var cues: [FoleyCue] = []
    public var mode = FoleyMode.all
    public var categoryFilter: FoleyCategory?
    public var resetSeconds: TimeInterval = 0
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
        guard resetSeconds.isFinite, resetSeconds >= 0, resetSeconds <= 30 else {
            throw AudioToolError.invalid("Reset time must be between 0 and 30 seconds")
        }
        guard cues.count <= 200, Set(cues.map { $0.id }).count == cues.count else {
            throw AudioToolError.invalid("Save up to 200 foley cues with unique identifiers")
        }
        for cue in cues {
            try cue.validate(audio: audio)
        }
        for index in cues.indices.dropFirst() {
            guard cues[index - 1].start <= cues[index].start else {
                throw AudioToolError.invalid("Foley cues must be in time order")
            }
        }
    }

    public func conflicts(for cue: FoleyCue) -> [FoleyCue] {
        cues.filter { other in
            guard other.id != cue.id else { return false }
            let samePerformer = !cue.performer.isEmpty &&
                cue.performer.lowercased() == other.performer.lowercased()
            return samePerformer && cue.overlaps(other, reset: resetSeconds)
        }
    }

    public func sharedProps(for cue: FoleyCue) -> [String] {
        var result: [String] = []
        for prop in cue.props {
            let used = cues.contains { other in
                other.id != cue.id && cue.overlaps(other, reset: resetSeconds) &&
                    other.props.contains { $0.lowercased() == prop.lowercased() }
            }
            if used { result.append(prop) }
        }
        return result
    }

    public func hasConflict(_ cue: FoleyCue) -> Bool {
        !conflicts(for: cue).isEmpty || !sharedProps(for: cue).isEmpty
    }

    public var visibleCues: [FoleyCue] {
        cues.filter { cue in
            if let categoryFilter, cue.category != categoryFilter { return false }
            switch mode {
            case .all, .entireEpisode: return true
            case .pending: return cue.approvedTakeID == nil
            case .approved: return cue.approvedTakeID != nil
            case .conflicts: return hasConflict(cue)
            }
        }
    }

    public var performers: [FoleyPerformerSummary] {
        var result: [FoleyPerformerSummary] = []
        for cue in cues where !cue.performer.isEmpty {
            if let index = result.firstIndex(where: { $0.id == cue.performer.lowercased() }) {
                result[index].cues += 1
                result[index].duration += cue.end - cue.start
                if cue.approvedTakeID != nil { result[index].approved += 1 }
            } else {
                result.append(FoleyPerformerSummary(
                    performer: cue.performer, cues: 1,
                    approved: cue.approvedTakeID == nil ? 0 : 1,
                    duration: cue.end - cue.start
                ))
            }
        }
        return result.sorted { $0.id < $1.id }
    }

    public var propList: [FoleyPropSummary] {
        var result: [FoleyPropSummary] = []
        for cue in cues {
            for prop in cue.props {
                if let index = result.firstIndex(where: { $0.id == prop.lowercased() }) {
                    result[index].cues += 1
                } else {
                    result.append(FoleyPropSummary(prop: prop, cues: 1, firstUse: cue.start))
                }
            }
        }
        return result
    }

    public var approvedCount: Int {
        cues.filter { $0.approvedTakeID != nil }.count
    }

    public var playbackSegments: [AudioToolSegment] {
        if mode == .entireEpisode { return [audio] }
        return ListenerTimelinePlayback.merged(
            audio: audio, ranges: visibleCues.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout FoleyProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.cues = next.cues.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        let conflicted = next.cues.indices.filter {
            next.cues[$0].approvedTakeID != nil && next.hasConflict(next.cues[$0])
        }
        for index in conflicted {
            next.cues[index].approvedTakeID = nil
        }
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of cueID: UUID) throws -> Int {
        guard let index = cues.firstIndex(where: { $0.id == cueID }) else {
            throw AudioToolError.invalid("This foley cue no longer exists")
        }
        return index
    }

    public mutating func save(_ cue: FoleyCue) throws {
        let value = cue.cleaned()
        try change { next in
            var updated = value
            if let index = next.cues.firstIndex(where: { $0.id == value.id }) {
                let old = next.cues[index]
                let changed = old.title != value.title || old.start != value.start ||
                    old.end != value.end || old.category != value.category ||
                    old.performer.lowercased() != value.performer.lowercased() ||
                    old.props.map { $0.lowercased() } != value.props.map { $0.lowercased() }
                updated.takes = old.takes
                updated.approvedTakeID = changed ? nil : old.approvedTakeID
                next.cues[index] = updated
            } else {
                updated.takes = []
                updated.approvedTakeID = nil
                next.cues.append(updated)
            }
        }
    }

    public mutating func remove(_ cueID: UUID) throws {
        let index = try index(of: cueID)
        try change { $0.cues.remove(at: index) }
    }

    public mutating func recordTake(_ cueID: UUID, rating: Int, note: String = "") throws {
        let index = try index(of: cueID)
        guard !cues[index].performer.isEmpty else {
            throw AudioToolError.invalid("Assign a performer before recording a take")
        }
        let take = FoleyTake(performer: cues[index].performer, rating: rating,
                             note: AudioToolText.clean(note))
        try change { $0.cues[index].takes.append(take) }
    }

    public mutating func approve(_ takeID: UUID?, for cueID: UUID) throws {
        let index = try index(of: cueID)
        if let takeID {
            let cue = cues[index]
            guard let take = cue.takes.first(where: { $0.id == takeID }) else {
                throw AudioToolError.invalid("This take no longer exists")
            }
            guard !cue.performer.isEmpty,
                  take.performer.lowercased() == cue.performer.lowercased() else {
                throw AudioToolError.invalid("Only a take by the assigned performer can be approved")
            }
            guard !hasConflict(cue) else {
                throw AudioToolError.invalid("Resolve performer and prop conflicts before approving this cue")
            }
        }
        try change { $0.cues[index].approvedTakeID = takeID }
    }

    public mutating func removeTake(_ takeID: UUID, from cueID: UUID) throws {
        let index = try index(of: cueID)
        guard cues[index].takes.contains(where: { $0.id == takeID }) else {
            throw AudioToolError.invalid("This take no longer exists")
        }
        try change { next in
            next.cues[index].takes.removeAll { $0.id == takeID }
            if next.cues[index].approvedTakeID == takeID {
                next.cues[index].approvedTakeID = nil
            }
        }
    }

    public mutating func assignUnassigned(to roster: [String]) throws {
        var names: [String] = []
        for entry in roster {
            let cleaned = AudioToolText.clean(entry)
            if cleaned.isEmpty { continue }
            let name = try AudioToolText.name(cleaned, label: "performer", limit: 100)
            if !names.contains(where: { $0.lowercased() == name.lowercased() }) {
                names.append(name)
            }
        }
        guard !names.isEmpty, names.count <= 30 else {
            throw AudioToolError.invalid("Enter between 1 and 30 performers")
        }
        guard cues.contains(where: { $0.performer.isEmpty }) else {
            throw AudioToolError.invalid("Every cue already has a performer")
        }
        try change { next in
            for index in next.cues.indices where next.cues[index].performer.isEmpty {
                let cue = next.cues[index]
                var best: String?
                var bestLoad = TimeInterval.infinity
                for name in names {
                    let assigned = next.cues.filter {
                        $0.id != cue.id && $0.performer.lowercased() == name.lowercased()
                    }
                    if assigned.contains(where: { cue.overlaps($0, reset: next.resetSeconds) }) {
                        continue
                    }
                    let load = assigned.reduce(0.0) { $0 + ($1.end - $1.start) }
                    if load < bestLoad {
                        best = name
                        bestLoad = load
                    }
                }
                if let best { next.cues[index].performer = best }
            }
        }
    }

    public mutating func shift(from cueID: UUID, by offset: TimeInterval) throws {
        let index = try index(of: cueID)
        guard offset.isFinite, offset != 0, abs(offset) <= 10_000_000 else {
            throw AudioToolError.invalid("Enter a nonzero time shift")
        }
        try change { next in
            for i in index..<next.cues.count {
                next.cues[i].start += offset
                next.cues[i].end += offset
                next.cues[i].approvedTakeID = nil
            }
        }
    }

    public mutating func duplicate(_ cueID: UUID, at start: TimeInterval) throws {
        let original = cues[try index(of: cueID)]
        var copy = original
        copy.id = UUID()
        copy.start = start
        copy.end = start + (original.end - original.start)
        copy.takes = []
        copy.approvedTakeID = nil
        try ListenerEntryValidation.range(start: copy.start, end: copy.end, audio: audio)
        try change { $0.cues.append(copy) }
    }

    public mutating func configure(mode: FoleyMode, category: FoleyCategory?,
                                   resetSeconds: TimeInterval) throws {
        try change { next in
            let changed = next.mode != mode || next.categoryFilter != category
            next.mode = mode
            next.categoryFilter = category
            next.resetSeconds = resetSeconds
            if changed { next.restart() }
        }
    }

    public mutating func select(_ cueID: UUID) throws {
        let cue = cues[try index(of: cueID)]
        if mode != .entireEpisode && !visibleCues.contains(where: { $0.id == cueID }) {
            throw AudioToolError.invalid("This cue is hidden by the current filters")
        }
        try seekPlayback(to: cue.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.cues.removeAll { $0.end > next.audio.end }
            }
            for index in next.cues.indices {
                next.cues[index].approvedTakeID = nil
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no foley cues available with these filters")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the foley cues")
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
        return try ListenerEntryValidation.encode(FoleyDocument(
            format: "audio-player-foley-cue-sheet", version: 1,
            resetSeconds: resetSeconds, cues: cues
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(FoleyDocument.self, from: data)
        guard document.format == "audio-player-foley-cue-sheet", document.version == 1 else {
            throw AudioToolError.invalid("This foley cue sheet format or version is not supported")
        }
        guard document.resetSeconds.isFinite, document.resetSeconds >= 0,
              document.resetSeconds <= 30 else {
            throw AudioToolError.invalid("Reset time must be between 0 and 30 seconds")
        }
        guard document.cues.count <= 200 else {
            throw AudioToolError.invalid("Save up to 200 foley cues with unique identifiers")
        }
        let imported = try document.cues.map { cue -> FoleyCue in
            var value = cue.cleaned()
            try value.validate(audio: audio)
            value.id = UUID()
            var mapping: [UUID: UUID] = [:]
            for index in value.takes.indices {
                let replacement = UUID()
                mapping[value.takes[index].id] = replacement
                value.takes[index].id = replacement
            }
            if let approved = value.approvedTakeID {
                value.approvedTakeID = mapping[approved]
            }
            return value
        }
        let wasEmpty = cues.isEmpty
        try change { next in
            next.cues = (replacing ? [] : next.cues) + imported
            if replacing || wasEmpty {
                next.resetSeconds = document.resetSeconds
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["title,start_seconds,end_seconds,category,performer,props,status,takes,conflicts,notes"]
        for cue in cues {
            let status = cue.approvedTakeID == nil ? "Pending" : "Approved"
            var conflicts = conflicts(for: cue).map { $0.title }
            conflicts += sharedProps(for: cue).map { "Prop: " + $0 }
            rows.append([
                ListenerCSV.field(cue.title),
                String(cue.start),
                String(cue.end),
                ListenerCSV.field(cue.category.title),
                ListenerCSV.field(cue.performer),
                ListenerCSV.field(cue.props.joined(separator: "; ")),
                ListenerCSV.field(status),
                String(cue.takes.count),
                ListenerCSV.field(conflicts.joined(separator: "; ")),
                ListenerCSV.field(cue.notes)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
