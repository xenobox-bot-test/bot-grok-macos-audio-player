import Foundation

public enum PodcastRecordingScheduleError: Error, Equatable, LocalizedError {
    case missing(String)
    case invalid(String)
    case conflict(String)

    public var errorDescription: String? {
        switch self {
        case .missing(let item): return "This \(item) no longer exists"
        case .invalid(let message): return message
        case .conflict(let message): return message
        }
    }
}

public struct PodcastAvailabilityWindow: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var start: Date
    public var end: Date

    public init(id: UUID = UUID(), start: Date, end: Date) {
        self.id = id
        self.start = start
        self.end = end
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

public struct PodcastRecordingParticipant: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var required: Bool
    public var timeZoneID: String
    public var availability: [PodcastAvailabilityWindow]

    public init(id: UUID = UUID(), name: String = "", required: Bool = true,
                timeZoneID: String = TimeZone.current.identifier,
                availability: [PodcastAvailabilityWindow] = []) {
        self.id = id
        self.name = name
        self.required = required
        self.timeZoneID = timeZoneID
        self.availability = availability
    }

    public var mergedAvailability: [PodcastAvailabilityWindow] {
        let sorted = availability.sorted { $0.start < $1.start }
        var result: [PodcastAvailabilityWindow] = []
        for window in sorted {
            if let last = result.last, window.start <= last.end {
                if window.end > last.end { result[result.count - 1].end = window.end }
            } else {
                result.append(window)
            }
        }
        return result
    }

    public func isAvailable(from start: Date, to end: Date) -> Bool {
        mergedAvailability.contains { $0.start <= start && $0.end >= end }
    }

    public func localTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: timeZoneID) ?? TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm zzz"
        return formatter.string(from: date)
    }
}

public enum PodcastRecordingSessionStatus: String, Codable, CaseIterable, Equatable, Sendable {
    case scheduled
    case completed
    case cancelled

    public var title: String {
        switch self {
        case .scheduled: return "Scheduled"
        case .completed: return "Completed"
        case .cancelled: return "Cancelled"
        }
    }
}

public struct PodcastRecordingSession: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: Date
    public var end: Date
    public var location: String
    public var audioStart: TimeInterval
    public var audioEnd: TimeInterval
    public var status: PodcastRecordingSessionStatus

    public init(id: UUID = UUID(), title: String = "", start: Date, end: Date, location: String = "",
                audioStart: TimeInterval = 0, audioEnd: TimeInterval = 5,
                status: PodcastRecordingSessionStatus = .scheduled) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.location = location
        self.audioStart = audioStart
        self.audioEnd = audioEnd
        self.status = status
    }
}

public struct PodcastRecordingSlot: Equatable, Identifiable, Sendable {
    public var start: Date
    public var end: Date
    public var attendees: [UUID]
    public var id: Date { start }
}

public struct PodcastRecordingScheduleDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var participants: [PodcastRecordingParticipant]
    public var sessions: [PodcastRecordingSession]
    public var bufferMinutes: Int
}

public struct PodcastRecordingScheduleProject: AudioProject {
    public static let kindName = "podcast recording schedule"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var participants: [PodcastRecordingParticipant] = []
    public var sessions: [PodcastRecordingSession] = []
    public var bufferMinutes = 15
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio,
            ranges: sessions.filter { $0.status != .cancelled }.map { ListenerTimeRange($0.audioStart, $0.audioEnd) }
        )
    }

    public var hasEntries: Bool { !participants.isEmpty || !sessions.isEmpty }

    private static func validDate(_ date: Date) -> Bool {
        let value = date.timeIntervalSince1970
        return value.isFinite && value >= 0 && value <= 4_102_444_800
    }

    private static func validateWindow(_ start: Date, _ end: Date) throws {
        guard validDate(start), validDate(end), end > start,
              end.timeIntervalSince(start) <= 7 * 24 * 3600 else {
            throw PodcastRecordingScheduleError.invalid("Choose a time window between 1970 and 2100 that ends after it starts and lasts no more than seven days")
        }
    }

    public func conflicts(_ first: PodcastRecordingSession, _ second: PodcastRecordingSession) -> Bool {
        guard first.status != .cancelled, second.status != .cancelled else { return false }
        let buffer = Double(bufferMinutes) * 60
        return first.start < second.end.addingTimeInterval(buffer)
            && second.start < first.end.addingTimeInterval(buffer)
    }

    public func attendees(from start: Date, to end: Date) -> [PodcastRecordingParticipant] {
        participants.filter { $0.isAvailable(from: start, to: end) }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard (0...120).contains(bufferMinutes) else {
            throw PodcastRecordingScheduleError.invalid("The break between sessions must be 0 to 120 minutes")
        }
        guard participants.count <= 30, sessions.count <= 100,
              Set(participants.map { $0.id }).count == participants.count,
              Set(sessions.map { $0.id }).count == sessions.count else {
            throw PodcastRecordingScheduleError.invalid("Save up to 30 participants and 100 sessions with unique identifiers")
        }
        var names = Set<String>()
        for participant in participants {
            try ListenerEntryValidation.text(participant.name, label: "participant name", limit: 100)
            guard names.insert(participant.name.lowercased()).inserted else {
                throw PodcastRecordingScheduleError.invalid("Each participant must have a different name")
            }
            guard TimeZone(identifier: participant.timeZoneID) != nil else {
                throw PodcastRecordingScheduleError.invalid("Unknown time zone: \(participant.timeZoneID)")
            }
            guard participant.availability.count <= 100,
                  Set(participant.availability.map { $0.id }).count == participant.availability.count else {
                throw PodcastRecordingScheduleError.invalid("Save up to 100 availability windows for each participant")
            }
            for window in participant.availability {
                try Self.validateWindow(window.start, window.end)
            }
        }
        for session in sessions {
            try ListenerEntryValidation.text(session.title, label: "session title")
            try ListenerEntryValidation.note(session.location, limit: 200)
            try Self.validateWindow(session.start, session.end)
            try ListenerEntryValidation.range(start: session.audioStart, end: session.audioEnd, audio: audio)
            if session.status == .scheduled {
                guard !participants.isEmpty else {
                    throw PodcastRecordingScheduleError.invalid("Add participants before scheduling a recording session")
                }
                let missing = participants.filter {
                    $0.required && !$0.isAvailable(from: session.start, to: session.end)
                }
                if !missing.isEmpty {
                    throw PodcastRecordingScheduleError.conflict(
                        "\(session.title) conflicts with the availability of \(missing.map { $0.name }.joined(separator: ", "))"
                    )
                }
            }
        }
        let sorted = sessions.sorted { $0.start < $1.start }
        for i in sorted.indices {
            for j in sorted.indices where j > i {
                if conflicts(sorted[i], sorted[j]) {
                    throw PodcastRecordingScheduleError.conflict(
                        "\(sorted[i].title) and \(sorted[j].title) overlap or do not leave the required break"
                    )
                }
            }
        }
    }

    public mutating func saveParticipant(_ value: PodcastRecordingParticipant) throws {
        var saved = value
        saved.name = try AudioToolText.name(value.name, label: "participant name", limit: 100)
        saved.timeZoneID = AudioToolText.clean(value.timeZoneID)
        saved.availability.sort { $0.start < $1.start }
        let item = saved
        try change { next in
            if let index = next.participants.firstIndex(where: { $0.id == item.id }) {
                next.participants[index] = item
            } else {
                next.participants.append(item)
            }
        }
    }

    public mutating func removeParticipant(_ id: UUID) throws {
        guard participants.contains(where: { $0.id == id }) else {
            throw PodcastRecordingScheduleError.missing("participant")
        }
        try change { $0.participants.removeAll { $0.id == id } }
    }

    public mutating func addAvailability(_ participantID: UUID, start: Date, end: Date, repeatWeeks: Int = 0) throws {
        guard let index = participants.firstIndex(where: { $0.id == participantID }) else {
            throw PodcastRecordingScheduleError.missing("participant")
        }
        try Self.validateWindow(start, end)
        guard (0...12).contains(repeatWeeks) else {
            throw PodcastRecordingScheduleError.invalid("Repeat availability for up to 12 additional weeks")
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: participants[index].timeZoneID) ?? TimeZone(secondsFromGMT: 0)!
        var windows: [PodcastAvailabilityWindow] = []
        for week in 0...repeatWeeks {
            guard let repeatedStart = calendar.date(byAdding: .day, value: week * 7, to: start) else {
                throw PodcastRecordingScheduleError.invalid("Could not repeat this availability")
            }
            let repeatedEnd = repeatedStart.addingTimeInterval(end.timeIntervalSince(start))
            windows.append(PodcastAvailabilityWindow(start: repeatedStart, end: repeatedEnd))
        }
        let added = windows
        try change { next in
            next.participants[index].availability.append(contentsOf: added)
            next.participants[index].availability.sort { $0.start < $1.start }
        }
    }

    public mutating func removeAvailability(_ windowID: UUID, from participantID: UUID) throws {
        guard let index = participants.firstIndex(where: { $0.id == participantID }) else {
            throw PodcastRecordingScheduleError.missing("participant")
        }
        guard participants[index].availability.contains(where: { $0.id == windowID }) else {
            throw PodcastRecordingScheduleError.missing("availability window")
        }
        try change { $0.participants[index].availability.removeAll { $0.id == windowID } }
    }

    public mutating func setBuffer(_ minutes: Int) throws {
        try change { $0.bufferMinutes = minutes }
    }

    public func commonWindows(excluding sessionID: UUID? = nil) -> [PodcastAvailabilityWindow] {
        guard !participants.isEmpty else { return [] }
        let required = participants.filter { $0.required }
        var common: [PodcastAvailabilityWindow]
        if let first = required.first {
            common = first.mergedAvailability
            for participant in required.dropFirst() {
                var intersection: [PodcastAvailabilityWindow] = []
                for a in common {
                    for b in participant.mergedAvailability {
                        let start = max(a.start, b.start)
                        let end = min(a.end, b.end)
                        if start < end {
                            intersection.append(PodcastAvailabilityWindow(start: start, end: end))
                        }
                    }
                }
                common = intersection
            }
        } else {
            var union = PodcastRecordingParticipant()
            union.availability = participants.flatMap { $0.availability }
            common = union.mergedAvailability
        }
        let buffer = Double(bufferMinutes) * 60
        for session in sessions where session.status != .cancelled && session.id != sessionID {
            let blockedStart = session.start.addingTimeInterval(-buffer)
            let blockedEnd = session.end.addingTimeInterval(buffer)
            var remaining: [PodcastAvailabilityWindow] = []
            for window in common {
                if blockedEnd <= window.start || blockedStart >= window.end {
                    remaining.append(window)
                } else {
                    if window.start < blockedStart {
                        remaining.append(PodcastAvailabilityWindow(start: window.start, end: blockedStart))
                    }
                    if blockedEnd < window.end {
                        remaining.append(PodcastAvailabilityWindow(start: blockedEnd, end: window.end))
                    }
                }
            }
            common = remaining
        }
        return common.sorted { $0.start < $1.start }
    }

    public func suggestSlots(minutes: Int, after: Date? = nil, preferAttendance: Bool = false) throws -> [PodcastRecordingSlot] {
        guard (5...720).contains(minutes) else {
            throw PodcastRecordingScheduleError.invalid("A recording session must last 5 to 720 minutes")
        }
        let duration = Double(minutes) * 60
        var result: [PodcastRecordingSlot] = []
        for window in commonWindows() {
            var cursor = window.start
            if let after, cursor < after { cursor = after }
            while cursor.addingTimeInterval(duration) <= window.end {
                let end = cursor.addingTimeInterval(duration)
                result.append(PodcastRecordingSlot(
                    start: cursor, end: end,
                    attendees: attendees(from: cursor, to: end).map { $0.id }
                ))
                cursor = end.addingTimeInterval(Double(bufferMinutes) * 60)
                if result.count >= 100 { break }
            }
            if result.count >= 100 { break }
        }
        if preferAttendance {
            result.sort {
                $0.attendees.count == $1.attendees.count
                    ? $0.start < $1.start
                    : $0.attendees.count > $1.attendees.count
            }
        }
        return result
    }

    public mutating func saveSession(_ value: PodcastRecordingSession) throws {
        var saved = value
        saved.title = try AudioToolText.name(value.title, label: "session title")
        saved.location = AudioToolText.clean(value.location)
        let item = saved
        try change { next in
            if let index = next.sessions.firstIndex(where: { $0.id == item.id }) {
                guard next.sessions[index].status == .scheduled else {
                    throw PodcastRecordingScheduleError.invalid("Only scheduled sessions can be edited")
                }
                var updated = item
                updated.status = .scheduled
                next.sessions[index] = updated
            } else {
                var added = item
                added.status = .scheduled
                next.sessions.append(added)
            }
            next.sessions.sort { $0.start < $1.start }
        }
    }

    public mutating func setSessionStatus(_ id: UUID, to status: PodcastRecordingSessionStatus) throws {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else {
            throw PodcastRecordingScheduleError.missing("recording session")
        }
        let current = sessions[index].status
        let allowed = (current == .scheduled && (status == .completed || status == .cancelled))
            || (current == .cancelled && status == .scheduled)
        guard allowed else {
            throw PodcastRecordingScheduleError.invalid("This recording session cannot move to the selected status")
        }
        try change { $0.sessions[index].status = status }
    }

    public mutating func removeSession(_ id: UUID) throws {
        guard sessions.contains(where: { $0.id == id }) else {
            throw PodcastRecordingScheduleError.missing("recording session")
        }
        try change { $0.sessions.removeAll { $0.id == id } }
    }

    public mutating func selectSession(_ id: UUID) throws {
        guard let session = sessions.first(where: { $0.id == id }) else {
            throw PodcastRecordingScheduleError.missing("recording session")
        }
        guard session.status != .cancelled else {
            throw PodcastRecordingScheduleError.invalid("Restore this cancelled session before playing its audio")
        }
        try seekPlayback(to: session.audioStart)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let end = next.audio.end
                next.sessions.removeAll { $0.audioEnd > end }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastRecordingScheduleDocument(
            format: "audio-player-podcast-recording-schedule", version: 1,
            participants: participants, sessions: sessions, bufferMinutes: bufferMinutes
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastRecordingScheduleDocument.self, from: data)
        guard document.format == "audio-player-podcast-recording-schedule", document.version == 1 else {
            throw PodcastRecordingScheduleError.invalid("This recording schedule format or version is not supported")
        }
        var checked = self
        checked.participants = document.participants
        checked.sessions = document.sessions
        checked.bufferMinutes = document.bufferMinutes
        try checked.validate()
        let importedParticipants = document.participants.map { original -> PodcastRecordingParticipant in
            var value = original
            value.id = UUID()
            value.availability = original.availability.map {
                PodcastAvailabilityWindow(start: $0.start, end: $0.end)
            }
            return value
        }
        let importedSessions = document.sessions.map { original -> PodcastRecordingSession in
            var value = original
            value.id = UUID()
            return value
        }
        try change { next in
            if replacing {
                next.participants = importedParticipants
                next.sessions = importedSessions
                next.bufferMinutes = document.bufferMinutes
                next.restart()
            } else {
                next.participants.append(contentsOf: importedParticipants)
                next.sessions.append(contentsOf: importedSessions)
            }
            next.sessions.sort { $0.start < $1.start }
        }
    }

    private static func calendarEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
    }

    public func calendarData() -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//AudioPlayer//Recording Schedule//EN", "CALSCALE:GREGORIAN"]
        for session in sessions where session.status != .cancelled {
            lines.append("BEGIN:VEVENT")
            lines.append("UID:\(session.id.uuidString)@audio-player")
            lines.append("DTSTAMP:\(formatter.string(from: session.start))")
            lines.append("DTSTART:\(formatter.string(from: session.start))")
            lines.append("DTEND:\(formatter.string(from: session.end))")
            lines.append("SUMMARY:\(Self.calendarEscape(session.title))")
            if !session.location.isEmpty {
                lines.append("LOCATION:\(Self.calendarEscape(session.location))")
            }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    public func csvData() -> Data {
        let formatter = ISO8601DateFormatter()
        var rows = ["session,start_utc,end_utc,location,status,attendees,audio_start_seconds,audio_end_seconds"]
        for session in sessions {
            let names = attendees(from: session.start, to: session.end).map { $0.name }.joined(separator: "; ")
            rows.append([
                session.title, formatter.string(from: session.start), formatter.string(from: session.end),
                session.location, session.status.rawValue, names,
                String(session.audioStart), String(session.audioEnd)
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastRecordingScheduleProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastRecordingScheduleProject) throws -> Void) throws {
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
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "Add a recording session before playing")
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
