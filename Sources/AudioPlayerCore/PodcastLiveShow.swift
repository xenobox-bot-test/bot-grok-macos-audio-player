import Foundation

public enum LiveShowDepartment: String, Codable, CaseIterable, Identifiable, Sendable {
    case host
    case sound
    case lighting
    case stage
    case audience

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .host: return "Host"
        case .sound: return "Sound"
        case .lighting: return "Lighting"
        case .stage: return "Stage"
        case .audience: return "Audience"
        }
    }
}

public enum LiveShowCueStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case planned
    case ready
    case live
    case completed
    case skipped

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .planned: return "Planned"
        case .ready: return "Ready"
        case .live: return "Live"
        case .completed: return "Completed"
        case .skipped: return "Skipped"
        }
    }
}

public enum LiveShowMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case remaining
    case ready
    case completed
    case department

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Cues"
        case .remaining: return "Remaining"
        case .ready: return "Ready or Live"
        case .completed: return "Completed"
        case .department: return "Department"
        }
    }
}

public struct LiveShowCue: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var department: LiveShowDepartment
    public var owner: String
    public var liveDuration: TimeInterval
    public var prerequisiteIDs: [UUID]
    public var status: LiveShowCueStatus
    public var actualDuration: TimeInterval?
    public var essential: Bool
    public var skipReason: String
    public var notes: String

    public init(id: UUID = UUID(), title: String = "", start: TimeInterval = 0,
                end: TimeInterval = 5, department: LiveShowDepartment = .host,
                owner: String = "", liveDuration: TimeInterval? = nil,
                prerequisiteIDs: [UUID] = [], essential: Bool = true, notes: String = "") {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.department = department
        self.owner = owner
        self.liveDuration = liveDuration ?? max(0, end - start)
        self.prerequisiteIDs = prerequisiteIDs
        self.status = .planned
        self.actualDuration = nil
        self.essential = essential
        self.skipReason = ""
        self.notes = notes
    }

    public var effectiveDuration: TimeInterval {
        switch status {
        case .skipped: return 0
        case .completed: return actualDuration ?? liveDuration
        case .planned, .ready, .live: return liveDuration
        }
    }

    public func cleaned() -> LiveShowCue {
        var value = self
        value.title = AudioToolText.clean(title)
        value.owner = AudioToolText.clean(owner)
        value.skipReason = AudioToolText.clean(skipReason)
        value.notes = AudioToolText.clean(notes)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "cue title", limit: 200)
        try ListenerEntryValidation.note(owner, limit: 100)
        try ListenerEntryValidation.note(notes, limit: 2000)
        try ListenerEntryValidation.note(skipReason, limit: 500)
        guard AudioToolText.validTime(liveDuration), liveDuration >= 0.1 - 0.000001 else {
            throw AudioToolError.invalid("The live duration of a cue must be at least 0.1 seconds")
        }
        guard prerequisiteIDs.count <= 20, Set(prerequisiteIDs).count == prerequisiteIDs.count,
              !prerequisiteIDs.contains(id) else {
            throw AudioToolError.invalid("A cue can depend on up to 20 other cues and cannot depend on itself")
        }
        if status != .planned && status != .skipped && owner.isEmpty {
            throw AudioToolError.invalid("Assign an owner before \(title) is marked ready or performed")
        }
        if status == .completed {
            guard let actualDuration, AudioToolText.validTime(actualDuration),
                  actualDuration >= 0.1 - 0.000001 else {
                throw AudioToolError.invalid("Enter the actual duration of the completed cue")
            }
        } else if actualDuration != nil {
            throw AudioToolError.invalid("Only completed cues can have an actual duration")
        }
        if status == .skipped {
            guard !essential else {
                throw AudioToolError.invalid("\(title) is essential and cannot be skipped")
            }
            try ListenerEntryValidation.text(skipReason, label: "skip reason", limit: 500)
        } else if !skipReason.isEmpty {
            throw AudioToolError.invalid("Only skipped cues can have a skip reason")
        }
    }
}

public struct LiveShowSlot: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var offset: TimeInterval
    public var duration: TimeInterval

    public var end: TimeInterval { offset + duration }
}

public struct LiveShowDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var venue: String
    public var timeLimit: TimeInterval
    public var cues: [LiveShowCue]
}

public struct PodcastLiveShowProject: AudioProject {
    public static let kindName = "podcast live show"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var cues: [LiveShowCue] = []
    public var venue = ""
    public var timeLimit: TimeInterval = 3600
    public var mode = LiveShowMode.all
    public var department = LiveShowDepartment.host
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func cue(_ id: UUID?) -> LiveShowCue? {
        guard let id else { return nil }
        return cues.first { $0.id == id }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        try ListenerEntryValidation.note(venue, limit: 200)
        guard AudioToolText.validTime(timeLimit), timeLimit >= 60 else {
            throw AudioToolError.invalid("The show time limit must be at least one minute")
        }
        guard cues.count <= 300, Set(cues.map { $0.id }).count == cues.count else {
            throw AudioToolError.invalid("Save up to 300 cues with unique identifiers")
        }
        guard cues.filter({ $0.status == .live }).count <= 1 else {
            throw AudioToolError.invalid("Only one cue can be live at a time")
        }
        var lookup: [UUID: LiveShowCue] = [:]
        for cue in cues { lookup[cue.id] = cue }
        var positions: [UUID: Int] = [:]
        for (index, cue) in cues.enumerated() { positions[cue.id] = index }
        for (index, cue) in cues.enumerated() {
            try cue.validate(audio: audio)
            if index > 0 && cues[index - 1].start > cue.start {
                throw AudioToolError.invalid("Cues must be in time order")
            }
            for prerequisiteID in cue.prerequisiteIDs {
                guard let prerequisite = lookup[prerequisiteID],
                      let prerequisiteIndex = positions[prerequisiteID] else {
                    throw AudioToolError.invalid("\(cue.title) depends on a cue that no longer exists")
                }
                guard prerequisiteIndex < index else {
                    throw AudioToolError.invalid("\(prerequisite.title) must come before \(cue.title)")
                }
                if cue.status == .live || cue.status == .completed {
                    guard prerequisite.status == .completed || prerequisite.status == .skipped else {
                        throw AudioToolError.invalid("Finish or skip \(prerequisite.title) before performing \(cue.title)")
                    }
                }
            }
        }
    }

    public var schedule: [LiveShowSlot] {
        var offset: TimeInterval = 0
        return cues.map { cue in
            let slot = LiveShowSlot(id: cue.id, offset: offset, duration: cue.effectiveDuration)
            offset += cue.effectiveDuration
            return slot
        }
    }

    public var totalDuration: TimeInterval {
        cues.reduce(0) { $0 + $1.effectiveDuration }
    }

    public var overrun: TimeInterval { max(0, totalDuration - timeLimit) }

    public var timingDrift: TimeInterval {
        cues.filter { $0.status == .completed }.reduce(0) {
            $0 + ($1.actualDuration ?? $1.liveDuration) - $1.liveDuration
        }
    }

    public func blockingCues(for cue: LiveShowCue) -> [LiveShowCue] {
        cue.prerequisiteIDs.compactMap { self.cue($0) }.filter {
            $0.status != .completed && $0.status != .skipped
        }
    }

    public var nextCue: LiveShowCue? {
        if let live = cues.first(where: { $0.status == .live }) { return live }
        return cues.first {
            ($0.status == .planned || $0.status == .ready) && blockingCues(for: $0).isEmpty
        }
    }

    public func conflicts(for cue: LiveShowCue) -> [LiveShowCue] {
        guard !cue.owner.isEmpty, cue.status != .skipped else { return [] }
        return cues.filter { other in
            other.id != cue.id && other.status != .skipped &&
                other.owner.caseInsensitiveCompare(cue.owner) == .orderedSame &&
                other.start < cue.end && cue.start < other.end
        }
    }

    public var visibleCues: [LiveShowCue] {
        cues.filter { cue in
            switch mode {
            case .all: return true
            case .remaining: return cue.status == .planned || cue.status == .ready || cue.status == .live
            case .ready: return cue.status == .ready || cue.status == .live
            case .completed: return cue.status == .completed
            case .department: return cue.department == department
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio,
            ranges: visibleCues.filter { $0.status != .skipped }.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout PodcastLiveShowProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        let atBeginning = !timeline.finished &&
            (previous.first == nil || timeline.position == previous.first?.start)
        try body(&next)
        next.cues = next.cues.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        try next.validate()
        let segments = next.playbackSegments
        if segments.isEmpty {
            next.timeline = ListenerTimelinePlayback()
            next.timeline.position = next.audio.start
        } else if atBeginning && previous.first?.start != segments.first?.start {
            next.restart()
        } else if next.timeline.finished {
            if !segments.contains(where: { $0.end == next.timeline.position }) {
                next.timeline.finished = false
                next.timeline.reconcile(segments, audio: next.audio)
            }
        } else {
            next.timeline.reconcile(segments, audio: next.audio)
        }
        try next.validate()
        self = next
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = cues.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This cue no longer exists")
        }
        return index
    }

    public mutating func save(_ cue: LiveShowCue) throws {
        var value = cue.cleaned()
        value.status = .planned
        value.actualDuration = nil
        value.skipReason = ""
        try value.validate(audio: audio)
        try change { next in
            if let index = next.cues.firstIndex(where: { $0.id == value.id }) {
                let previous = next.cues[index]
                var updated = value
                updated.status = previous.status
                updated.actualDuration = previous.actualDuration
                updated.skipReason = previous.skipReason
                let contentChanged = previous.title != updated.title ||
                    previous.start != updated.start || previous.end != updated.end ||
                    previous.department != updated.department || previous.owner != updated.owner ||
                    previous.liveDuration != updated.liveDuration ||
                    previous.prerequisiteIDs != updated.prerequisiteIDs
                if contentChanged {
                    if previous.status == .live {
                        throw AudioToolError.invalid("Finish the live cue before changing its timing, owner, or dependencies")
                    }
                    try next.ensureNoPerformedDependents(previous.id)
                    updated.status = .planned
                    updated.actualDuration = nil
                    updated.skipReason = ""
                }
                next.cues[index] = updated
            } else {
                var added = value
                added.status = .planned
                added.actualDuration = nil
                added.skipReason = ""
                next.cues.append(added)
            }
        }
    }

    private func ensureNoPerformedDependents(_ id: UUID) throws {
        if let dependent = cues.first(where: {
            $0.prerequisiteIDs.contains(id) && ($0.status == .live || $0.status == .completed)
        }) {
            throw AudioToolError.invalid("Reset \(dependent.title) before changing this cue")
        }
    }

    public mutating func markReady(_ id: UUID) throws {
        let index = try index(of: id)
        guard cues[index].status == .planned else {
            throw AudioToolError.invalid("Only planned cues can be marked ready")
        }
        guard !cues[index].owner.isEmpty else {
            throw AudioToolError.invalid("Assign an owner before marking this cue ready")
        }
        try change { $0.cues[index].status = .ready }
    }

    public mutating func goLive(_ id: UUID) throws {
        let index = try index(of: id)
        guard cues[index].status == .ready else {
            throw AudioToolError.invalid("Mark this cue ready before going live")
        }
        if let live = cues.first(where: { $0.status == .live }) {
            throw AudioToolError.invalid("Finish \(live.title) before starting another cue")
        }
        let blocked = blockingCues(for: cues[index])
        guard blocked.isEmpty else {
            throw AudioToolError.invalid("Finish or skip these cues first: " + blocked.map { $0.title }.joined(separator: ", "))
        }
        try change { $0.cues[index].status = .live }
    }

    public mutating func complete(_ id: UUID, actualDuration: TimeInterval) throws {
        let index = try index(of: id)
        guard cues[index].status == .live else {
            throw AudioToolError.invalid("Only a live cue can be completed")
        }
        try change {
            $0.cues[index].status = .completed
            $0.cues[index].actualDuration = actualDuration
        }
    }

    public mutating func skip(_ id: UUID, reason: String) throws {
        let index = try index(of: id)
        let cue = cues[index]
        guard !cue.essential else {
            throw AudioToolError.invalid("\(cue.title) is essential and cannot be skipped")
        }
        guard cue.status == .planned || cue.status == .ready else {
            throw AudioToolError.invalid("Only planned or ready cues can be skipped")
        }
        let reason = try AudioToolText.name(reason, label: "skip reason", limit: 500)
        try change {
            $0.cues[index].status = .skipped
            $0.cues[index].skipReason = reason
        }
    }

    public mutating func resetCue(_ id: UUID) throws {
        let index = try index(of: id)
        try ensureNoPerformedDependents(id)
        try change {
            $0.cues[index].status = .planned
            $0.cues[index].actualDuration = nil
            $0.cues[index].skipReason = ""
        }
    }

    public mutating func resetShow() throws {
        try change { next in
            for index in next.cues.indices {
                next.cues[index].status = .planned
                next.cues[index].actualDuration = nil
                next.cues[index].skipReason = ""
            }
            next.restart()
        }
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try index(of: id)
        guard cues[index].status != .live else {
            throw AudioToolError.invalid("Finish or reset the live cue before deleting it")
        }
        let dependents = cues.filter { $0.prerequisiteIDs.contains(id) }
        guard dependents.isEmpty else {
            throw AudioToolError.invalid("Remove this cue from the dependencies of: " +
                                         dependents.map { $0.title }.joined(separator: ", "))
        }
        try change { $0.cues.removeAll { $0.id == id } }
    }

    public mutating func configureEvent(venue: String, timeLimit: TimeInterval) throws {
        try change {
            $0.venue = AudioToolText.clean(venue)
            $0.timeLimit = timeLimit
        }
    }

    public mutating func fitOptionalCues() throws {
        try change { next in
            let candidates = next.cues.sorted { $0.start < $1.start }.reversed().filter {
                !$0.essential && ($0.status == .planned || $0.status == .ready)
            }
            for candidate in candidates where next.overrun > 0 {
                let blocked = next.cues.contains {
                    $0.prerequisiteIDs.contains(candidate.id) &&
                    ($0.status == .live || $0.status == .completed)
                }
                if !blocked, let index = next.cues.firstIndex(where: { $0.id == candidate.id }) {
                    next.cues[index].status = .skipped
                    next.cues[index].skipReason = "Skipped to fit the show time limit"
                }
            }
            if next.overrun > 0 {
                throw AudioToolError.invalid("The show still exceeds its time limit after skipping optional cues. Shorten the remaining cues or increase the limit")
            }
        }
    }

    public mutating func configure(mode: LiveShowMode, department: LiveShowDepartment) throws {
        try change { next in
            let changed = next.mode != mode || (mode == .department && next.department != department)
            next.mode = mode
            next.department = department
            if changed { next.restart() }
        }
    }

    public mutating func select(_ id: UUID) throws {
        let cue = cues[try index(of: id)]
        guard visibleCues.contains(where: { $0.id == id }), cue.status != .skipped else {
            throw AudioToolError.invalid("This cue is skipped or hidden by the current filter")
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
                var removed = Set(next.cues.filter { $0.end > next.audio.end }.map { $0.id })
                var changed = true
                while changed {
                    changed = false
                    for cue in next.cues where !removed.contains(cue.id) {
                        if cue.prerequisiteIDs.contains(where: { removed.contains($0) }) {
                            removed.insert(cue.id)
                            changed = true
                        }
                    }
                }
                next.cues.removeAll { removed.contains($0.id) }
            }
            for index in next.cues.indices {
                next.cues[index].status = .planned
                next.cues[index].actualDuration = nil
                next.cues[index].skipReason = ""
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no live show cues available with these filters")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the live show cues")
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
        return try ListenerEntryValidation.encode(LiveShowDocument(
            format: "audio-player-podcast-live-show", version: 1,
            venue: venue, timeLimit: timeLimit, cues: cues
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(LiveShowDocument.self, from: data)
        guard document.format == "audio-player-podcast-live-show", document.version == 1 else {
            throw AudioToolError.invalid("This live show format or version is not supported")
        }
        guard document.cues.count <= 300,
              Set(document.cues.map { $0.id }).count == document.cues.count else {
            throw AudioToolError.invalid("Save up to 300 cues with unique identifiers")
        }
        var mapping: [UUID: UUID] = [:]
        for cue in document.cues { mapping[cue.id] = UUID() }
        let imported = try document.cues.map { cue -> LiveShowCue in
            var value = cue.cleaned()
            try value.validate(audio: audio)
            guard let id = mapping[cue.id] else {
                throw AudioToolError.invalid("An imported cue has no identifier")
            }
            value.id = id
            value.prerequisiteIDs = try cue.prerequisiteIDs.map { prerequisite in
                guard let mapped = mapping[prerequisite] else {
                    throw AudioToolError.invalid("An imported cue refers to a missing prerequisite")
                }
                return mapped
            }
            return value
        }
        try change { next in
            next.cues = (replacing ? [] : next.cues) + imported
            if replacing {
                next.venue = AudioToolText.clean(document.venue)
                next.timeLimit = document.timeLimit
                next.restart()
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["title,start_seconds,end_seconds,department,owner,live_offset_seconds,live_duration_seconds,actual_duration_seconds,status,essential,prerequisites,skip_reason,notes"]
        let slots = schedule
        for cue in visibleCues {
            let offset = slots.first(where: { $0.id == cue.id })?.offset ?? 0
            let prerequisites = cue.prerequisiteIDs.compactMap { self.cue($0)?.title }.joined(separator: "; ")
            rows.append([
                ListenerCSV.field(cue.title),
                String(cue.start),
                String(cue.end),
                ListenerCSV.field(cue.department.title),
                ListenerCSV.field(cue.owner),
                String(offset),
                String(cue.liveDuration),
                cue.actualDuration.map { String($0) } ?? "",
                ListenerCSV.field(cue.status.title),
                cue.essential ? "yes" : "no",
                ListenerCSV.field(prerequisites),
                ListenerCSV.field(cue.skipReason),
                ListenerCSV.field(cue.notes)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
