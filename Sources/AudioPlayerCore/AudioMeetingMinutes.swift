import Foundation

public enum MeetingAgendaStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case pending
    case discussed
    case deferred

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pending: return "Pending"
        case .discussed: return "Discussed"
        case .deferred: return "Deferred"
        }
    }
}

public enum MeetingPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case entireRecording
    case agenda
    case unresolved
    case openActions

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .entireRecording: return "Entire Recording"
        case .agenda: return "Agenda Items"
        case .unresolved: return "Unresolved Agenda"
        case .openActions: return "Open Follow-ups"
        }
    }
}

public struct MeetingAgendaItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var presenter: String
    public var discussion: String
    public var decision: String
    public var status: MeetingAgendaStatus

    public init(id: UUID = UUID(), title: String, start: TimeInterval, end: TimeInterval,
                presenter: String = "", discussion: String = "", decision: String = "",
                status: MeetingAgendaStatus = .pending) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.presenter = presenter
        self.discussion = discussion
        self.decision = decision
        self.status = status
    }

    public func cleaned() throws -> MeetingAgendaItem {
        var value = self
        value.title = try AudioToolText.name(title, label: "agenda title")
        value.presenter = AudioToolText.clean(presenter)
        value.discussion = AudioToolText.clean(discussion)
        value.decision = AudioToolText.clean(decision)
        return value
    }
}

public struct MeetingFollowUp: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var agendaID: UUID
    public var title: String
    public var owner: String
    public var dueDate: Date?
    public var done: Bool

    public init(id: UUID = UUID(), agendaID: UUID, title: String, owner: String = "",
                dueDate: Date? = nil, done: Bool = false) {
        self.id = id
        self.agendaID = agendaID
        self.title = title
        self.owner = owner
        self.dueDate = dueDate
        self.done = done
    }

    public func cleaned() throws -> MeetingFollowUp {
        var value = self
        value.title = try AudioToolText.name(title, label: "follow-up", limit: 300)
        value.owner = AudioToolText.clean(owner)
        return value
    }

    public func isOverdue(at date: Date) -> Bool {
        guard !done, let dueDate else { return false }
        return dueDate < date
    }
}

public struct MeetingWorkload: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var open: Int
    public var overdue: Int
    public var done: Int
}

public struct AudioMeetingDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var meetingDate: Date
    public var attendees: [String]
    public var agenda: [MeetingAgendaItem]
    public var followUps: [MeetingFollowUp]
}

public struct AudioMeetingProject: AudioProject {
    public static let kindName = "audio meeting minutes"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var meetingDate: Date
    public var attendees: [String] = []
    public var agenda: [MeetingAgendaItem] = []
    public var followUps: [MeetingFollowUp] = []
    public var mode = MeetingPlaybackMode.entireRecording
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack, meetingDate: Date = Date()) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        self.meetingDate = meetingDate
        try validate()
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard meetingDate.timeIntervalSinceReferenceDate.isFinite else {
            throw AudioToolError.invalid("The meeting date is invalid")
        }
        let attendeeKeys = attendees.map { $0.lowercased() }
        guard attendees.count <= 50, Set(attendeeKeys).count == attendees.count else {
            throw AudioToolError.invalid("Save up to 50 attendees with unique names")
        }
        for attendee in attendees {
            try ListenerEntryValidation.text(attendee, label: "attendee", limit: 100)
        }
        guard agenda.count <= 100, Set(agenda.map(\.id)).count == agenda.count else {
            throw AudioToolError.invalid("Save up to 100 agenda items with unique identifiers")
        }
        for item in agenda {
            try ListenerEntryValidation.text(item.title, label: "agenda title")
            try ListenerEntryValidation.range(start: item.start, end: item.end, audio: audio)
            try ListenerEntryValidation.note(item.discussion, limit: 4000)
            try ListenerEntryValidation.note(item.decision, limit: 2000)
            guard item.presenter.isEmpty || attendees.contains(item.presenter) else {
                throw AudioToolError.invalid("The presenter of \(item.title) is not in the attendee list")
            }
            if !item.decision.isEmpty && item.status != .discussed {
                throw AudioToolError.invalid("Mark \(item.title) as discussed before recording a decision")
            }
        }
        for index in agenda.indices.dropFirst() where agenda[index - 1].start > agenda[index].start {
            throw AudioToolError.invalid("Agenda items must be saved in time order")
        }
        guard followUps.count <= 200, Set(followUps.map(\.id)).count == followUps.count else {
            throw AudioToolError.invalid("Save up to 200 follow-ups with unique identifiers")
        }
        let agendaIDs = Set(agenda.map(\.id))
        for followUp in followUps {
            try ListenerEntryValidation.text(followUp.title, label: "follow-up", limit: 300)
            guard agendaIDs.contains(followUp.agendaID) else {
                throw AudioToolError.invalid("A follow-up refers to a missing agenda item")
            }
            guard followUp.owner.isEmpty || attendees.contains(followUp.owner) else {
                throw AudioToolError.invalid("The owner of \(followUp.title) is not in the attendee list")
            }
            if let due = followUp.dueDate {
                guard due.timeIntervalSinceReferenceDate.isFinite, due >= meetingDate else {
                    throw AudioToolError.invalid("A follow-up cannot be due before the meeting")
                }
            }
        }
    }

    private mutating func change(_ body: (inout AudioMeetingProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.agenda = next.agenda.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map(\.element)
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func agendaIndex(_ agendaID: UUID) throws -> Int {
        guard let index = agenda.firstIndex(where: { $0.id == agendaID }) else {
            throw AudioToolError.invalid("This agenda item no longer exists")
        }
        return index
    }

    public mutating func setMeetingDate(_ date: Date) throws {
        try change { $0.meetingDate = date }
    }

    public mutating func addAttendee(_ value: String) throws {
        let attendee = try AudioToolText.name(value, label: "attendee", limit: 100)
        guard !attendees.contains(where: { $0.lowercased() == attendee.lowercased() }) else {
            throw AudioToolError.invalid("\(attendee) is already an attendee")
        }
        try change { $0.attendees.append(attendee) }
    }

    public mutating func renameAttendee(_ old: String, to value: String) throws {
        guard let index = attendees.firstIndex(of: old) else {
            throw AudioToolError.invalid("This attendee no longer exists")
        }
        let renamed = try AudioToolText.name(value, label: "attendee", limit: 100)
        try change { next in
            next.attendees[index] = renamed
            for i in next.agenda.indices where next.agenda[i].presenter == old {
                next.agenda[i].presenter = renamed
            }
            for i in next.followUps.indices where next.followUps[i].owner == old {
                next.followUps[i].owner = renamed
            }
        }
    }

    public mutating func removeAttendee(_ attendee: String, reassignTo replacement: String?) throws {
        guard attendees.contains(attendee) else {
            throw AudioToolError.invalid("This attendee no longer exists")
        }
        let target = replacement ?? ""
        guard target != attendee, target.isEmpty || attendees.contains(target) else {
            throw AudioToolError.invalid("Choose a different attendee for reassignment")
        }
        try change { next in
            next.attendees.removeAll { $0 == attendee }
            for i in next.agenda.indices where next.agenda[i].presenter == attendee {
                next.agenda[i].presenter = target
            }
            for i in next.followUps.indices where next.followUps[i].owner == attendee {
                next.followUps[i].owner = target
            }
        }
    }

    public mutating func save(_ item: MeetingAgendaItem) throws {
        let value = try item.cleaned()
        try change { next in
            if let index = next.agenda.firstIndex(where: { $0.id == value.id }) {
                next.agenda[index] = value
            } else {
                next.agenda.append(value)
            }
        }
    }

    public mutating func remove(_ agendaID: UUID) throws {
        let index = try agendaIndex(agendaID)
        try change { next in
            next.agenda.remove(at: index)
            next.followUps.removeAll { $0.agendaID == agendaID }
        }
    }

    public mutating func saveFollowUp(_ followUp: MeetingFollowUp) throws {
        let value = try followUp.cleaned()
        try change { next in
            if let index = next.followUps.firstIndex(where: { $0.id == value.id }) {
                next.followUps[index] = value
            } else {
                next.followUps.append(value)
            }
        }
    }

    public mutating func setFollowUp(_ followUpID: UUID, done: Bool) throws {
        guard let index = followUps.firstIndex(where: { $0.id == followUpID }) else {
            throw AudioToolError.invalid("This follow-up no longer exists")
        }
        try change { $0.followUps[index].done = done }
    }

    public mutating func removeFollowUp(_ followUpID: UUID) throws {
        guard let index = followUps.firstIndex(where: { $0.id == followUpID }) else {
            throw AudioToolError.invalid("This follow-up no longer exists")
        }
        try change { $0.followUps.remove(at: index) }
    }

    @discardableResult
    public mutating func rescheduleOverdue(to date: Date, now: Date = Date()) throws -> Int {
        guard date.timeIntervalSinceReferenceDate.isFinite, date > now, date >= meetingDate else {
            throw AudioToolError.invalid("Choose a new due date in the future")
        }
        let overdue = Set(followUps.filter { $0.isOverdue(at: now) }.map(\.id))
        guard !overdue.isEmpty else {
            throw AudioToolError.invalid("There are no overdue follow-ups")
        }
        try change { next in
            for i in next.followUps.indices where overdue.contains(next.followUps[i].id) {
                next.followUps[i].dueDate = date
            }
        }
        return overdue.count
    }

    public func workload(at date: Date = Date()) -> [MeetingWorkload] {
        var owners = attendees
        if followUps.contains(where: { $0.owner.isEmpty }) { owners.append("") }
        return owners.compactMap { owner in
            let assigned = followUps.filter { $0.owner == owner }
            guard !assigned.isEmpty else { return nil }
            return MeetingWorkload(
                id: owner.isEmpty ? "unassigned" : "attendee:" + owner,
                name: owner.isEmpty ? "Unassigned" : owner,
                open: assigned.filter { !$0.done }.count,
                overdue: assigned.filter { $0.isOverdue(at: date) }.count,
                done: assigned.filter(\.done).count
            )
        }
    }

    public var selectedAgenda: [MeetingAgendaItem] {
        switch mode {
        case .entireRecording, .agenda:
            return agenda
        case .unresolved:
            return agenda.filter { $0.status != .discussed }
        case .openActions:
            let open = Set(followUps.filter { !$0.done }.map(\.agendaID))
            return agenda.filter { open.contains($0.id) }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        if mode == .entireRecording { return [audio] }
        return ListenerTimelinePlayback.merged(
            audio: audio, ranges: selectedAgenda.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public mutating func setMode(_ mode: MeetingPlaybackMode) throws {
        try change { next in
            next.mode = mode
            next.restart()
        }
    }

    public mutating func select(_ agendaID: UUID) throws {
        let item = agenda[try agendaIndex(agendaID)]
        guard selectedAgenda.contains(where: { $0.id == agendaID }) else {
            throw AudioToolError.invalid("This agenda item is excluded by the current playback mode")
        }
        try seekPlayback(to: item.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.agenda.removeAll { $0.end > track.duration }
                let remaining = Set(next.agenda.map(\.id))
                next.followUps.removeAll { !remaining.contains($0.agendaID) }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "No agenda items match this playback mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        timeline.record(time, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the meeting")
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        try timeline.seek(to: time, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(AudioMeetingDocument(
            format: "audio-player-meeting-minutes", version: 1, meetingDate: meetingDate,
            attendees: attendees, agenda: agenda, followUps: followUps
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(AudioMeetingDocument.self, from: data)
        guard document.format == "audio-player-meeting-minutes", document.version == 1 else {
            throw AudioToolError.invalid("This meeting minutes format or version is not supported")
        }
        guard !document.agenda.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any agenda items")
        }
        var source = self
        source.meetingDate = document.meetingDate
        source.attendees = document.attendees
        source.agenda = document.agenda
        source.followUps = document.followUps
        try source.validate()

        try change { next in
            if replacing {
                next.meetingDate = document.meetingDate
                next.attendees = []
                next.agenda = []
                next.followUps = []
            }
            var names: [String: String] = [:]
            for attendee in document.attendees {
                if let existing = next.attendees.first(where: { $0.lowercased() == attendee.lowercased() }) {
                    names[attendee] = existing
                } else {
                    next.attendees.append(attendee)
                    names[attendee] = attendee
                }
            }
            var identifiers: [UUID: UUID] = [:]
            for item in document.agenda {
                var value = item
                value.id = UUID()
                identifiers[item.id] = value.id
                value.presenter = names[item.presenter] ?? ""
                next.agenda.append(value)
            }
            for followUp in document.followUps {
                guard let mapped = identifiers[followUp.agendaID] else {
                    throw AudioToolError.invalid("An imported follow-up refers to a missing agenda item")
                }
                var value = followUp
                value.id = UUID()
                value.agendaID = mapped
                value.owner = names[followUp.owner] ?? ""
                next.followUps.append(value)
            }
            next.restart()
        }
    }

    public static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    public static func endOfDay(_ date: Date) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        guard let next = calendar.date(byAdding: .day, value: 1, to: start) else { return date }
        return next.addingTimeInterval(-1)
    }

    public func csvData() -> Data {
        var lines = ["agenda,start_seconds,end_seconds,presenter,status,decision,follow_up,owner,due_date,follow_up_status"]
        for item in agenda {
            let tasks = followUps.filter { $0.agendaID == item.id }
            let base = [
                ListenerCSV.field(item.title),
                String(item.start),
                String(item.end),
                ListenerCSV.field(item.presenter),
                item.status.rawValue,
                ListenerCSV.field(item.decision)
            ]
            if tasks.isEmpty {
                lines.append((base + ["\"\"", "\"\"", "", ""]).joined(separator: ","))
            } else {
                for task in tasks {
                    lines.append((base + [
                        ListenerCSV.field(task.title),
                        ListenerCSV.field(task.owner),
                        task.dueDate.map { Self.dateText($0) } ?? "",
                        task.done ? "done" : "open"
                    ]).joined(separator: ","))
                }
            }
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    public func minutesData() throws -> Data {
        try validate()
        guard !agenda.isEmpty else {
            throw AudioToolError.invalid("Add an agenda item before exporting meeting minutes")
        }
        var lines = [
            "# \(name)", "",
            "Date: \(Self.dateText(meetingDate))",
            "Recording: \(audio.sourceTitle)",
            "Attendees: \(attendees.isEmpty ? "None recorded" : attendees.joined(separator: ", "))",
            ""
        ]
        for item in agenda {
            lines.append("## \(item.title)")
            lines.append("")
            lines.append("\(AudioToolText.format(item.start)) to \(AudioToolText.format(item.end)) - \(item.status.title)")
            if !item.presenter.isEmpty { lines.append("Presenter: \(item.presenter)") }
            if !item.discussion.isEmpty {
                lines.append("")
                lines.append(item.discussion)
            }
            if !item.decision.isEmpty {
                lines.append("")
                lines.append("Decision: \(item.decision)")
            }
            let tasks = followUps.filter { $0.agendaID == item.id }
            if !tasks.isEmpty { lines.append("") }
            for task in tasks {
                var line = "- [\(task.done ? "x" : " ")] \(task.title) - \(task.owner.isEmpty ? "Unassigned" : task.owner)"
                if let due = task.dueDate { line += " - due \(Self.dateText(due))" }
                lines.append(line)
            }
            lines.append("")
        }
        return Data(lines.joined(separator: "\n").utf8)
    }
}
