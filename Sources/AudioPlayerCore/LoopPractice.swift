import Foundation

public enum PracticeTime {
    public static func format(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0, time < 1_000_000_000 else { return "0:00.000" }
        let milliseconds = Int((time * 1_000).rounded())
        let hours = milliseconds / 3_600_000
        let minutes = (milliseconds / 60_000) % 60
        let seconds = (milliseconds / 1_000) % 60
        let fraction = milliseconds % 1_000
        if hours > 0 {
            return String(format: "%d:%02d:%02d.%03d", hours, minutes, seconds, fraction)
        }
        return String(format: "%d:%02d.%03d", minutes, seconds, fraction)
    }

    public static func parse(_ text: String) throws -> TimeInterval {
        guard let value = ChapterPlaylistState.parseTime(text.replacingOccurrences(of: ",", with: ".")) else {
            throw ChapterPlaylistError.invalid("Enter a time such as 12.5, 1:12.500, or 1:02:03")
        }
        return value
    }
}

public struct LoopPracticeSegment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var trackID: UUID
    public var episodeTitle: String
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var note: String = ""
    public var repetitions: Int = 3
    public var gap: TimeInterval = 2
    public var initialRate: Float = 0.75
    public var finalRate: Float = 1
    public var completed: Bool = false
    public var completedRepetitions: Int = 0
    public var completedSessions: Int = 0
    public var lastPracticed: Date? = nil

    public init(trackID: UUID, episodeTitle: String, title: String, start: TimeInterval, end: TimeInterval) {
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.title = title
        self.start = start
        self.end = end
    }

    public var duration: TimeInterval { max(0, end - start) }

    public func rate(for repetition: Int) -> Float {
        guard repetitions > 1 else { return initialRate }
        let index = min(max(0, repetition), repetitions - 1)
        let fraction = Float(index) / Float(repetitions - 1)
        return initialRate + (finalRate - initialRate) * fraction
    }

    public var estimatedDuration: TimeInterval {
        guard (1...50).contains(repetitions), initialRate > 0, finalRate > 0 else { return 0 }
        var total = Double(repetitions - 1) * gap
        for index in 0..<repetitions {
            total += duration / Double(rate(for: index))
        }
        return total
    }

    public func validate() throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 200 else {
            throw ChapterPlaylistError.invalid("Enter a practice name between 1 and 200 characters")
        }
        guard start.isFinite, end.isFinite, start >= 0, end - start >= 0.5 else {
            throw ChapterPlaylistError.invalid("Set A before B and choose a segment at least half a second long")
        }
        guard (1...50).contains(repetitions) else {
            throw ChapterPlaylistError.invalid("Choose between 1 and 50 repetitions")
        }
        guard gap.isFinite, gap >= 0, gap <= 60 else {
            throw ChapterPlaylistError.invalid("Choose a pause between 0 and 60 seconds")
        }
        guard initialRate.isFinite, finalRate.isFinite,
              initialRate >= PlaybackRate.minimum, initialRate <= PlaybackRate.maximum,
              finalRate >= PlaybackRate.minimum, finalRate <= PlaybackRate.maximum,
              finalRate >= initialRate else {
            throw ChapterPlaylistError.invalid("Choose speeds from 0.5x to 2x, with the final speed at least the starting speed")
        }
        guard note.count <= 10_000, completedRepetitions >= 0, completedSessions >= 0 else {
            throw ChapterPlaylistError.invalid("The practice note or practice history is invalid")
        }
    }

    public func problem(duration: TimeInterval) -> String? {
        guard duration.isFinite, duration > 0 else {
            return "The length of this episode is unknown"
        }
        if start >= duration {
            return "This segment starts after the end of the episode"
        }
        if end > duration + 0.01 {
            return "This segment ends after the end of the episode"
        }
        return nil
    }

    public func repaired(duration: TimeInterval) throws -> LoopPracticeSegment {
        guard duration.isFinite, duration >= 0.5 else {
            throw ChapterPlaylistError.invalid("The episode is too short or its length is unknown")
        }
        var result = self
        result.start = min(start, duration - 0.5)
        result.end = min(end, duration)
        if result.end - result.start < 0.5 {
            result.start = max(0, result.end - 0.5)
        }
        try result.validate()
        result.completed = false
        return result
    }
}

public struct LoopPracticeState: StudyPersistedState {
    public var segments: [LoopPracticeSegment] = []
    public var selectedID: UUID?
    public var advanceAutomatically = false

    public init() {}

    public var selected: LoopPracticeSegment? {
        segments.first { $0.id == selectedID } ?? segments.first
    }

    public func validate() throws {
        guard segments.count <= 2_000 else {
            throw ChapterPlaylistError.invalid("You can save up to 2,000 practice segments")
        }
        var ids = Set<UUID>()
        for segment in segments {
            guard ids.insert(segment.id).inserted else {
                throw ChapterPlaylistError.invalid("The saved practice segments contain duplicates")
            }
            try segment.validate()
        }
    }
}
