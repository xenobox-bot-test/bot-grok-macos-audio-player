import Foundation

public struct SittingBreakPoint: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var time: TimeInterval
    public var required: Bool

    public init(id: UUID = UUID(), title: String, time: TimeInterval, required: Bool = false) {
        self.id = id
        self.title = title
        self.time = time
        self.required = required
    }
}

public struct ListeningSitting: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var start: TimeInterval
    public var end: TimeInterval
    public var position: TimeInterval
    public var completed: Bool
    public var note: String

    public init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval, note: String = "") {
        self.id = id
        self.start = start
        self.end = end
        self.position = start
        self.completed = false
        self.note = note
    }

    public var duration: TimeInterval { end - start }
    public var remaining: TimeInterval { completed ? 0 : max(0, end - position) }
}

public struct EpisodeSittingDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var breakPoints: [SittingBreakPoint]
    public var maximumListeningTime: TimeInterval
    public var estimatedSpeed: Double
}

public struct EpisodeSittingProject: AudioProject {
    public static let kindName = "episode sitting plan"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var breakPoints: [SittingBreakPoint] = []
    public var sittings: [ListeningSitting] = []
    public var currentSittingID: UUID?
    public var maximumListeningTime: TimeInterval = 1200
    public var estimatedSpeed: Double = 1
    public var recapDuration: TimeInterval = 5
    public var scheduleStart: Date?
    public var daysBetweenSittings = 1
    public var skipWeekends = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var orderedBreakPoints: [SittingBreakPoint] {
        breakPoints.sorted { $0.time < $1.time }
    }

    public var currentIndex: Int? {
        sittings.firstIndex { $0.id == currentSittingID }
    }

    public var currentSitting: ListeningSitting? {
        currentIndex.map { sittings[$0] }
    }

    public var position: TimeInterval {
        currentSitting?.position ?? audio.start
    }

    public var maximumAudioDuration: TimeInterval {
        maximumListeningTime * estimatedSpeed
    }

    public var completedCount: Int {
        sittings.filter(\.completed).count
    }

    public var remainingListeningTime: TimeInterval {
        sittings.reduce(0) { $0 + $1.remaining } / estimatedSpeed
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        guard maximumListeningTime.isFinite, maximumListeningTime >= 10, maximumListeningTime <= 14400 else {
            throw AudioToolError.invalid("Each sitting must allow between 10 seconds and 4 hours of listening")
        }
        guard estimatedSpeed.isFinite, estimatedSpeed >= 0.5, estimatedSpeed <= 3 else {
            throw AudioToolError.invalid("Estimated playback speed must be between 0.5 and 3")
        }
        guard recapDuration.isFinite, recapDuration >= 0, recapDuration <= 60 else {
            throw AudioToolError.invalid("Recap duration must be between 0 and 60 seconds")
        }
        guard (1...14).contains(daysBetweenSittings) else {
            throw AudioToolError.invalid("Choose between 1 and 14 days between sittings")
        }
        if let scheduleStart, !scheduleStart.timeIntervalSinceReferenceDate.isFinite {
            throw AudioToolError.invalid("Choose a valid schedule date")
        }
        guard breakPoints.count <= 200, Set(breakPoints.map(\.id)).count == breakPoints.count else {
            throw AudioToolError.invalid("Save up to 200 break points with unique identifiers")
        }
        let sorted = orderedBreakPoints
        for (index, point) in sorted.enumerated() {
            try ListenerEntryValidation.text(point.title, label: "break point title")
            guard point.time.isFinite, point.time - audio.start >= 0.1, audio.end - point.time >= 0.1 else {
                throw AudioToolError.invalid("Place break points at least 0.1 seconds inside the episode")
            }
            if index > 0 && point.time - sorted[index - 1].time < 0.1 {
                throw AudioToolError.invalid("Break points must be at least 0.1 seconds apart")
            }
        }
        guard sittings.count <= 500, Set(sittings.map(\.id)).count == sittings.count else {
            throw AudioToolError.invalid("A plan can contain up to 500 sittings with unique identifiers")
        }
        var cursor = audio.start
        for sitting in sittings {
            try ListenerEntryValidation.range(start: sitting.start, end: sitting.end, audio: audio)
            guard abs(sitting.start - cursor) < 0.000001 else {
                throw AudioToolError.invalid("Listening sittings must cover the episode without gaps or overlaps")
            }
            guard sitting.duration <= maximumAudioDuration + 0.000001 else {
                throw AudioToolError.invalid("A sitting is longer than the listening time limit")
            }
            guard sitting.position.isFinite, sitting.position >= sitting.start, sitting.position <= sitting.end else {
                throw AudioToolError.invalid("A saved sitting position is outside its audio range")
            }
            if sitting.completed && sitting.position != sitting.end {
                throw AudioToolError.invalid("A completed sitting must end at its final position")
            }
            try ListenerEntryValidation.note(sitting.note, limit: 2000)
            cursor = sitting.end
        }
        if sittings.isEmpty {
            guard currentSittingID == nil else {
                throw AudioToolError.invalid("The selected sitting no longer exists")
            }
        } else {
            guard abs(cursor - audio.end) < 0.000001 else {
                throw AudioToolError.invalid("Listening sittings must cover the entire episode")
            }
            guard currentIndex != nil else {
                throw AudioToolError.invalid("Select a listening sitting")
            }
        }
    }

    private mutating func change(_ body: (inout EpisodeSittingProject) throws -> Void) throws {
        var next = self
        try body(&next)
        try next.validate()
        self = next
    }

    private func sittingIndex(_ sittingID: UUID) throws -> Int {
        guard let index = sittings.firstIndex(where: { $0.id == sittingID }) else {
            throw AudioToolError.invalid("This listening sitting no longer exists")
        }
        return index
    }

    public mutating func save(_ point: SittingBreakPoint) throws {
        var value = point
        value.title = try AudioToolText.name(point.title, label: "break point title")
        try change { next in
            if let index = next.breakPoints.firstIndex(where: { $0.id == value.id }) {
                next.breakPoints[index] = value
            } else {
                next.breakPoints.append(value)
            }
            if !next.sittings.isEmpty { try next.rebuild() }
        }
    }

    public mutating func removeBreakPoint(_ pointID: UUID) throws {
        guard breakPoints.contains(where: { $0.id == pointID }) else {
            throw AudioToolError.invalid("This break point no longer exists")
        }
        try change { next in
            next.breakPoints.removeAll { $0.id == pointID }
            if !next.sittings.isEmpty { try next.rebuild() }
        }
    }

    @discardableResult
    public mutating func addChapters(_ chapters: [Chapter]) throws -> Int {
        let matching = chapters.filter { $0.trackID == audio.trackID }.sorted { $0.startTime < $1.startTime }
        var added = 0
        try change { next in
            for chapter in matching {
                let time = chapter.startTime
                guard time.isFinite, time - next.audio.start >= 0.1, next.audio.end - time >= 0.1 else { continue }
                if next.breakPoints.contains(where: { abs($0.time - time) < 0.1 }) { continue }
                let title = AudioToolText.clean(String(chapter.title.prefix(200)))
                next.breakPoints.append(SittingBreakPoint(title: title.isEmpty ? "Chapter break" : title, time: time))
                added += 1
            }
            guard added > 0 else {
                throw AudioToolError.invalid("There are no new chapter boundaries to add for this episode")
            }
            if !next.sittings.isEmpty { try next.rebuild() }
        }
        return added
    }

    public mutating func configure(maximumListeningTime: TimeInterval, estimatedSpeed: Double,
                                   recapDuration: TimeInterval) throws {
        try change { next in
            next.maximumListeningTime = maximumListeningTime
            next.estimatedSpeed = estimatedSpeed
            next.recapDuration = recapDuration
            try next.rebuild()
        }
    }

    public mutating func generatePlan() throws {
        try change { try $0.rebuild() }
    }

    private mutating func rebuild() throws {
        guard maximumListeningTime.isFinite, maximumListeningTime >= 10, maximumListeningTime <= 14400,
              estimatedSpeed.isFinite, estimatedSpeed >= 0.5, estimatedSpeed <= 3 else {
            throw AudioToolError.invalid("Enter a valid sitting length and estimated playback speed")
        }
        let limit = maximumAudioDuration
        let points = orderedBreakPoints
        let previous = sittings
        let previousPosition = position
        var result: [ListeningSitting] = []
        var cursor = audio.start

        while cursor < audio.end {
            guard result.count < 500 else {
                throw AudioToolError.invalid("This plan needs more than 500 sittings. Increase the sitting length")
            }
            let limitEnd = cursor + limit
            let reachable = points.filter { $0.time > cursor && $0.time <= limitEnd }
            var end: TimeInterval
            if let required = reachable.first(where: { $0.required }) {
                end = required.time
            } else if limitEnd >= audio.end {
                end = audio.end
            } else if let preferred = reachable.last(where: { $0.time >= cursor + limit / 2 }) {
                end = preferred.time
            } else {
                end = limitEnd
                if audio.end - end < 0.1 {
                    end = audio.end - 0.1
                }
            }
            if let existing = previous.first(where: { $0.start == cursor && $0.end == end }) {
                result.append(existing)
            } else {
                result.append(ListeningSitting(start: cursor, end: end))
            }
            cursor = end
        }
        for old in previous where !old.note.isEmpty {
            if result.contains(where: { $0.id == old.id }) { continue }
            if let target = result.firstIndex(where: { old.start >= $0.start && old.start < $0.end }) {
                let combined = [result[target].note, old.note].filter { !$0.isEmpty }.joined(separator: "\n")
                result[target].note = String(combined.prefix(2000)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        sittings = result
        if let containing = result.first(where: { previousPosition >= $0.start && previousPosition < $0.end }) {
            currentSittingID = containing.id
        } else {
            currentSittingID = result.first(where: { !$0.completed })?.id ?? result.last?.id
        }
    }

    public mutating func splitSitting(_ sittingID: UUID, at time: TimeInterval) throws {
        let index = try sittingIndex(sittingID)
        let sitting = sittings[index]
        guard time.isFinite, time - sitting.start >= 0.1, sitting.end - time >= 0.1 else {
            throw AudioToolError.invalid("Split the sitting so that both parts last at least 0.1 seconds")
        }
        try change { next in
            var first = ListeningSitting(start: sitting.start, end: time, note: sitting.note)
            var second = ListeningSitting(start: time, end: sitting.end)
            if sitting.completed {
                first.position = first.end
                first.completed = true
                second.position = second.end
                second.completed = true
            } else if sitting.position >= time {
                first.position = first.end
                first.completed = true
                second.position = sitting.position
            } else {
                first.position = sitting.position
            }
            next.sittings.replaceSubrange(index...index, with: [first, second])
            if next.currentSittingID == sittingID {
                next.currentSittingID = sitting.position >= time ? second.id : first.id
            }
        }
    }

    public mutating func mergeWithNext(_ sittingID: UUID) throws {
        let index = try sittingIndex(sittingID)
        guard index + 1 < sittings.count else {
            throw AudioToolError.invalid("There is no following sitting to merge")
        }
        let first = sittings[index]
        let second = sittings[index + 1]
        guard second.end - first.start <= maximumAudioDuration + 0.000001 else {
            throw AudioToolError.invalid("The combined sitting would exceed the listening time limit")
        }
        guard !breakPoints.contains(where: { $0.required && abs($0.time - first.end) < 0.000001 }) else {
            throw AudioToolError.invalid("Remove the required break between these sittings before merging them")
        }
        try change { next in
            var merged = ListeningSitting(start: first.start, end: second.end)
            if first.completed && second.completed {
                merged.completed = true
                merged.position = merged.end
            } else if first.completed {
                merged.position = second.position
            } else {
                merged.position = first.position
            }
            merged.note = String([first.note, second.note].filter { !$0.isEmpty }.joined(separator: "\n").prefix(2000))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            next.sittings.replaceSubrange(index...(index + 1), with: [merged])
            if next.currentSittingID == first.id || next.currentSittingID == second.id {
                next.currentSittingID = merged.id
            }
        }
    }

    public mutating func selectSitting(_ sittingID: UUID, restart: Bool = false) throws {
        let index = try sittingIndex(sittingID)
        try change { next in
            next.currentSittingID = sittingID
            if restart || next.sittings[index].completed {
                next.sittings[index].completed = false
                next.sittings[index].position = next.sittings[index].start
            } else {
                let sitting = next.sittings[index]
                next.sittings[index].position = max(sitting.start, sitting.position - next.recapDuration)
            }
        }
    }

    public mutating func setCompleted(_ sittingID: UUID, completed: Bool) throws {
        let index = try sittingIndex(sittingID)
        try change { next in
            next.sittings[index].completed = completed
            next.sittings[index].position = completed ? next.sittings[index].end : next.sittings[index].start
        }
    }

    public mutating func setNote(_ sittingID: UUID, note: String) throws {
        let index = try sittingIndex(sittingID)
        try change { $0.sittings[index].note = AudioToolText.clean(note) }
    }

    public mutating func resetProgress() throws {
        guard !sittings.isEmpty else {
            throw AudioToolError.invalid("Create a listening plan before resetting progress")
        }
        try change { next in
            for i in next.sittings.indices {
                next.sittings[i].completed = false
                next.sittings[i].position = next.sittings[i].start
            }
            next.currentSittingID = next.sittings.first?.id
        }
    }

    public mutating func schedule(from date: Date?, every days: Int, skipWeekends: Bool) throws {
        try change { next in
            next.scheduleStart = date
            next.daysBetweenSittings = days
            next.skipWeekends = skipWeekends
        }
    }

    public func scheduledDates(calendar: Calendar = .current) -> [UUID: Date] {
        guard let scheduleStart else { return [:] }
        var result: [UUID: Date] = [:]
        var date = calendar.startOfDay(for: scheduleStart)
        func available(_ value: Date) -> Date {
            var day = value
            while skipWeekends && calendar.isDateInWeekend(day) {
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
            return day
        }
        for sitting in sittings where !sitting.completed {
            date = available(date)
            result[sitting.id] = date
            guard let next = calendar.date(byAdding: .day, value: daysBetweenSittings, to: date) else { break }
            date = next
        }
        return result
    }

    public func title(for sitting: ListeningSitting) -> String {
        if let point = breakPoints.first(where: { abs($0.time - sitting.end) < 0.000001 }) {
            return "Until \(point.title)"
        }
        return sitting.end == audio.end ? "Until the end of the episode" : "Timed break"
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.breakPoints.removeAll { track.duration - $0.time < 0.1 }
            }
            next.sittings = []
            next.currentSittingID = nil
            try next.rebuild()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        guard let index = currentIndex else {
            throw AudioToolError.invalid("Create a listening plan before playing")
        }
        if sittings[index].completed || sittings[index].position >= sittings[index].end {
            let following = Array(sittings.indices).filter { $0 > index } + Array(sittings.indices).filter { $0 <= index }
            if let next = following.first(where: { !sittings[$0].completed }) {
                currentSittingID = sittings[next].id
                if sittings[next].position >= sittings[next].end {
                    sittings[next].position = sittings[next].start
                }
            } else {
                throw AudioToolError.invalid("All sittings are complete. Choose a sitting to listen again or reset progress")
            }
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        guard let sitting = currentSitting else {
            return AudioProjectCursor(segment: audio, position: audio.start)
        }
        var segment = audio
        segment.start = sitting.start
        segment.end = sitting.end
        return AudioProjectCursor(segment: segment, position: sitting.position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite, let index = currentIndex else { return }
        sittings[index].position = min(sittings[index].end, max(sittings[index].start, time))
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        guard let index = currentIndex else {
            throw AudioToolError.invalid("Create a listening plan before playing")
        }
        sittings[index].position = sittings[index].end
        sittings[index].completed = true
        let following = Array(sittings.indices).filter { $0 > index } + Array(sittings.indices).filter { $0 < index }
        if let next = following.first(where: { !sittings[$0].completed }) {
            currentSittingID = sittings[next].id
            return .stop("Finished sitting \(index + 1). Sitting \(next + 1) is ready for your next listen")
        }
        return .stop("Finished all listening sittings")
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        guard let index = sittings.firstIndex(where: { time >= $0.start && time < $0.end }) else {
            throw AudioToolError.invalid("Create a listening plan before seeking")
        }
        currentSittingID = sittings[index].id
        sittings[index].position = time
        sittings[index].completed = false
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        guard let cursor = try? playbackCursor() else { return .stop }
        return cursor.segment == segment ? .keep : .restart
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(EpisodeSittingDocument(
            format: "audio-player-episode-sittings", version: 1, breakPoints: breakPoints,
            maximumListeningTime: maximumListeningTime, estimatedSpeed: estimatedSpeed
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(EpisodeSittingDocument.self, from: data)
        guard document.format == "audio-player-episode-sittings", document.version == 1 else {
            throw AudioToolError.invalid("This sitting plan format or version is not supported")
        }
        guard !document.breakPoints.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any break points")
        }
        guard Set(document.breakPoints.map(\.id)).count == document.breakPoints.count else {
            throw AudioToolError.invalid("The imported plan contains duplicate break point identifiers")
        }
        let imported = try document.breakPoints.map { point -> SittingBreakPoint in
            var value = point
            value.id = UUID()
            value.title = try AudioToolText.name(point.title, label: "break point title")
            return value
        }
        try change { next in
            next.breakPoints = (replacing ? [] : next.breakPoints) + imported
            if replacing {
                next.maximumListeningTime = document.maximumListeningTime
                next.estimatedSpeed = document.estimatedSpeed
            }
            try next.rebuild()
        }
    }

    public func csvData() -> Data {
        let dates = scheduledDates()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        var lines = ["sitting,start_seconds,end_seconds,position_seconds,completed,scheduled_date,ending,note"]
        for (index, sitting) in sittings.enumerated() {
            lines.append([
                String(index + 1), String(sitting.start), String(sitting.end), String(sitting.position),
                sitting.completed ? "true" : "false",
                dates[sitting.id].map { formatter.string(from: $0) } ?? "",
                ListenerCSV.field(title(for: sitting)), ListenerCSV.field(sitting.note)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    public func reportData() throws -> Data {
        try validate()
        guard !sittings.isEmpty else {
            throw AudioToolError.invalid("Create a listening plan before exporting")
        }
        let dates = scheduledDates()
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        var lines = ["# \(name)", "", audio.sourceTitle, "",
                     "Completed sittings: \(completedCount) of \(sittings.count)", ""]
        for (index, sitting) in sittings.enumerated() {
            var line = "- [\(sitting.completed ? "x" : " ")] Sitting \(index + 1): \(AudioToolText.format(sitting.start)) to \(AudioToolText.format(sitting.end)), \(title(for: sitting))"
            if let date = dates[sitting.id] {
                line += ", scheduled \(formatter.string(from: date))"
            }
            lines.append(line)
            if !sitting.note.isEmpty {
                for note in sitting.note.components(separatedBy: .newlines) {
                    lines.append("    \(note)")
                }
            }
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
