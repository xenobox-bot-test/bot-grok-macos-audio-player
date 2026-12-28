import Foundation

public struct PresentationExcerpt: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var audio: AudioToolSegment
    public var speakerNotes: String
    public var speakingSeconds: TimeInterval
    public var enabled: Bool
    public var optional: Bool

    public init(id: UUID = UUID(), title: String, audio: AudioToolSegment,
                speakerNotes: String = "", speakingSeconds: TimeInterval = 30,
                enabled: Bool = true, optional: Bool = false) {
        self.id = id
        self.title = title
        self.audio = audio
        self.speakerNotes = speakerNotes
        self.speakingSeconds = speakingSeconds
        self.enabled = enabled
        self.optional = optional
    }

    public var totalDuration: TimeInterval { audio.duration + speakingSeconds }

    public func cleaned() throws -> PresentationExcerpt {
        var value = self
        value.title = try AudioToolText.name(title, label: "excerpt title")
        value.speakerNotes = AudioToolText.clean(speakerNotes)
        return value
    }

    public func validate() throws {
        try ListenerEntryValidation.text(title, label: "excerpt title")
        try audio.validate()
        try ListenerEntryValidation.note(speakerNotes, limit: 4000)
        guard speakingSeconds.isFinite, (0...3600).contains(speakingSeconds) else {
            throw AudioToolError.invalid("Speaking time must be between 0 and 3600 seconds")
        }
    }
}

public struct PresentationRehearsal: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var duration: TimeInterval
    public var plannedDuration: TimeInterval
    public var note: String

    public init(id: UUID = UUID(), date: Date = Date(), duration: TimeInterval,
                plannedDuration: TimeInterval, note: String = "") {
        self.id = id
        self.date = date
        self.duration = duration
        self.plannedDuration = plannedDuration
        self.note = note
    }
}

public struct PresentationDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var excerpts: [PresentationExcerpt]
}

public struct AudioPresentationProject: AudioProject {
    public static let kindName = "audio presentation"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var excerpts: [PresentationExcerpt] = []
    public var rehearsals: [PresentationRehearsal] = []
    public var targetDuration: TimeInterval = 300
    public var pauseAfterExcerpt = true
    public var currentExcerptID: UUID?
    public var position: TimeInterval = 0
    public var finished = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var included: [PresentationExcerpt] {
        excerpts.filter(\.enabled)
    }

    public var currentExcerpt: PresentationExcerpt? {
        included.first { $0.id == currentExcerptID }
    }

    public var totalDuration: TimeInterval {
        included.reduce(0) { $0 + $1.totalDuration }
    }

    public var remainingTime: TimeInterval {
        targetDuration - totalDuration
    }

    public func offset(of excerptID: UUID) -> TimeInterval? {
        var total: TimeInterval = 0
        for excerpt in included {
            if excerpt.id == excerptID { return total }
            total += excerpt.totalDuration
        }
        return nil
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        guard excerpts.count <= 100, Set(excerpts.map(\.id)).count == excerpts.count else {
            throw AudioToolError.invalid("Save up to 100 excerpts with unique identifiers")
        }
        for excerpt in excerpts {
            try excerpt.validate()
        }
        guard targetDuration.isFinite, (10...86400).contains(targetDuration) else {
            throw AudioToolError.invalid("The target duration must be between 10 seconds and 24 hours")
        }
        guard rehearsals.count <= 50, Set(rehearsals.map(\.id)).count == rehearsals.count else {
            throw AudioToolError.invalid("Save up to 50 rehearsals with unique identifiers")
        }
        for rehearsal in rehearsals {
            guard rehearsal.date.timeIntervalSinceReferenceDate.isFinite,
                  rehearsal.duration.isFinite, rehearsal.duration > 0, rehearsal.duration <= 86400,
                  rehearsal.plannedDuration.isFinite, rehearsal.plannedDuration >= 0,
                  rehearsal.plannedDuration <= 100_000_000 else {
                throw AudioToolError.invalid("The saved rehearsal contains invalid timing")
            }
            try ListenerEntryValidation.note(rehearsal.note)
        }
        if included.isEmpty {
            guard currentExcerptID == nil, position == 0 else {
                throw AudioToolError.invalid("The saved playback position does not match the presentation")
            }
        } else {
            guard let current = currentExcerpt else {
                throw AudioToolError.invalid("The current presentation excerpt is missing or disabled")
            }
            guard position.isFinite, position >= current.audio.start, position <= current.audio.end else {
                throw AudioToolError.invalid("The saved position is outside the current excerpt")
            }
        }
    }

    private mutating func change(_ body: (inout AudioPresentationProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.reconcile(previous: self)
        try next.validate()
        self = next
    }

    private mutating func reconcile(previous: AudioPresentationProject) {
        let available = included
        guard let first = available.first else {
            currentExcerptID = nil
            position = 0
            finished = false
            return
        }
        if let current = currentExcerpt {
            if let previousExcerpt = previous.currentExcerpt,
               previousExcerpt.id == current.id,
               previousExcerpt.audio.trackID != current.audio.trackID {
                position = current.audio.start
                finished = false
                return
            }
            position = min(current.audio.end, max(current.audio.start, position))
            if !finished && position >= current.audio.end {
                position = current.audio.start
            }
            return
        }
        let old = previous.included
        if let index = old.firstIndex(where: { $0.id == previous.currentExcerptID }) {
            for candidate in old.dropFirst(index + 1) {
                if let match = available.first(where: { $0.id == candidate.id }) {
                    currentExcerptID = match.id
                    position = match.audio.start
                    finished = false
                    return
                }
            }
            if let last = available.last {
                currentExcerptID = last.id
                position = last.audio.end
                finished = true
                return
            }
        }
        currentExcerptID = first.id
        position = first.audio.start
        finished = false
    }

    private func index(of excerptID: UUID) throws -> Int {
        guard let index = excerpts.firstIndex(where: { $0.id == excerptID }) else {
            throw AudioToolError.invalid("This presentation excerpt no longer exists")
        }
        return index
    }

    public mutating func save(_ excerpt: PresentationExcerpt) throws {
        let value = try excerpt.cleaned()
        try value.validate()
        try change { next in
            if let index = next.excerpts.firstIndex(where: { $0.id == value.id }) {
                next.excerpts[index] = value
            } else {
                next.excerpts.append(value)
            }
        }
    }

    public mutating func remove(_ excerptID: UUID) throws {
        let index = try index(of: excerptID)
        try change { $0.excerpts.remove(at: index) }
    }

    public mutating func duplicate(_ excerptID: UUID) throws {
        let index = try index(of: excerptID)
        try change { next in
            var copy = next.excerpts[index]
            copy.id = UUID()
            copy.title = String(copy.title.prefix(193)) + " (copy)"
            copy.title = AudioToolText.clean(copy.title)
            next.excerpts.insert(copy, at: index + 1)
        }
    }

    public mutating func move(_ excerptID: UUID, by offset: Int) throws {
        let index = try index(of: excerptID)
        guard offset == -1 || offset == 1 else {
            throw AudioToolError.invalid("Move an excerpt up or down by one position")
        }
        let destination = index + offset
        guard excerpts.indices.contains(destination) else {
            throw AudioToolError.invalid("This excerpt cannot move further in that direction")
        }
        try change { $0.excerpts.swapAt(index, destination) }
    }

    public mutating func setEnabled(_ excerptID: UUID, _ enabled: Bool) throws {
        let index = try index(of: excerptID)
        try change { $0.excerpts[index].enabled = enabled }
    }

    public mutating func setTarget(_ duration: TimeInterval) throws {
        try change { $0.targetDuration = duration }
    }

    public mutating func setPauseAfterExcerpt(_ pause: Bool) throws {
        try change { $0.pauseAfterExcerpt = pause }
    }

    @discardableResult
    public mutating func fitToTarget() throws -> Int {
        guard !included.isEmpty else {
            throw AudioToolError.invalid("Add or enable excerpts before fitting the presentation")
        }
        var next = self
        var disabled = 0
        let candidates = included.enumerated()
            .filter { $0.element.optional }
            .sorted {
                if $0.element.totalDuration == $1.element.totalDuration {
                    return $0.offset > $1.offset
                }
                return $0.element.totalDuration > $1.element.totalDuration
            }
            .map(\.element)
        for candidate in candidates where next.totalDuration > next.targetDuration {
            guard next.included.count > 1 else { break }
            if let index = next.excerpts.firstIndex(where: { $0.id == candidate.id }) {
                next.excerpts[index].enabled = false
                disabled += 1
            }
        }
        guard next.totalDuration <= next.targetDuration else {
            throw AudioToolError.invalid("Disabling optional excerpts is not enough to meet the target. Shorten required excerpts or increase the target")
        }
        next.reconcile(previous: self)
        try next.validate()
        self = next
        return disabled
    }

    public mutating func recordRehearsal(duration: TimeInterval, note: String, date: Date = Date()) throws {
        guard !included.isEmpty else {
            throw AudioToolError.invalid("Add or enable excerpts before recording a rehearsal")
        }
        guard duration.isFinite, duration > 0, duration <= 86400 else {
            throw AudioToolError.invalid("Enter a rehearsal duration greater than zero and up to 24 hours")
        }
        let rehearsal = PresentationRehearsal(date: date, duration: duration,
                                              plannedDuration: totalDuration,
                                              note: AudioToolText.clean(note))
        try change { next in
            next.rehearsals.append(rehearsal)
            if next.rehearsals.count > 50 {
                next.rehearsals.removeFirst(next.rehearsals.count - 50)
            }
        }
    }

    public mutating func removeRehearsal(_ rehearsalID: UUID) throws {
        guard let index = rehearsals.firstIndex(where: { $0.id == rehearsalID }) else {
            throw AudioToolError.invalid("This rehearsal no longer exists")
        }
        try change { $0.rehearsals.remove(at: index) }
    }

    public mutating func select(_ excerptID: UUID) throws {
        let excerpt = excerpts[try index(of: excerptID)]
        guard excerpt.enabled else {
            throw AudioToolError.invalid("Enable this excerpt before playing it")
        }
        currentExcerptID = excerpt.id
        position = excerpt.audio.start
        finished = false
    }

    public mutating func restart() {
        finished = false
        currentExcerptID = included.first?.id
        position = included.first?.audio.start ?? 0
    }

    public mutating func preparePlayback() throws {
        try validate()
        guard !included.isEmpty else {
            throw AudioToolError.invalid("Add or enable an excerpt before playing the presentation")
        }
        if finished {
            restart()
        } else if let current = currentExcerpt, position >= current.audio.end {
            position = current.audio.start
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        guard let current = currentExcerpt else {
            throw AudioToolError.invalid("Add or enable an excerpt to play this presentation")
        }
        return AudioProjectCursor(segment: current.audio, position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite, let current = currentExcerpt else { return }
        position = min(current.audio.end, max(current.audio.start, time))
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        let available = included
        guard let index = available.firstIndex(where: { $0.id == currentExcerptID }) else {
            throw AudioToolError.invalid("The current presentation excerpt is missing")
        }
        if index + 1 < available.count {
            let completed = available[index]
            let next = available[index + 1]
            currentExcerptID = next.id
            position = next.audio.start
            finished = false
            if pauseAfterExcerpt {
                return .stop("Finished \(completed.title). Continue with your speaker notes, then play the next excerpt")
            }
            return .continuePlaying
        }
        position = available[index].audio.end
        finished = true
        return .stop("Finished the presentation audio")
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard let current = currentExcerpt else {
            throw AudioToolError.invalid("Choose an excerpt before changing the playback position")
        }
        guard time.isFinite, time >= current.audio.start, time < current.audio.end else {
            throw AudioToolError.invalid("Choose a position inside the current excerpt")
        }
        position = time
        finished = false
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        guard let cursor = try? playbackCursor() else { return .stop }
        return cursor.segment == segment ? .keep : .restart
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PresentationDocument(
            format: "audio-player-presentation", version: 1, excerpts: excerpts
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PresentationDocument.self, from: data)
        guard document.format == "audio-player-presentation", document.version == 1 else {
            throw AudioToolError.invalid("This presentation format or version is not supported")
        }
        guard !document.excerpts.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any presentation excerpts")
        }
        let imported = try document.excerpts.map { excerpt -> PresentationExcerpt in
            var value = try excerpt.cleaned()
            value.id = UUID()
            try value.validate()
            return value
        }
        try change { next in
            next.excerpts = (replacing ? [] : next.excerpts) + imported
            if replacing { next.restart() }
        }
    }

    public func csvData() -> Data {
        var lines = ["order,title,episode,start_seconds,end_seconds,speaking_seconds,presentation_offset_seconds,enabled,optional,speaker_notes"]
        for (index, excerpt) in excerpts.enumerated() {
            lines.append([
                String(index + 1),
                ListenerCSV.field(excerpt.title),
                ListenerCSV.field(excerpt.audio.sourceTitle),
                String(excerpt.audio.start),
                String(excerpt.audio.end),
                String(excerpt.speakingSeconds),
                offset(of: excerpt.id).map { String($0) } ?? "",
                excerpt.enabled ? "yes" : "no",
                excerpt.optional ? "yes" : "no",
                ListenerCSV.field(excerpt.speakerNotes)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
