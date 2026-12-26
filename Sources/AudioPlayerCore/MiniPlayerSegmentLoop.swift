import Foundation

public struct MiniPlayerSegmentLoopSnapshot: Equatable, Sendable {
    public var trackID: UUID?
    public var start: TimeInterval?
    public var end: TimeInterval?
    public var pausedStart: TimeInterval?
    public var pausedEnd: TimeInterval?

    public init(trackID: UUID?, start: TimeInterval?, end: TimeInterval?, pausedStart: TimeInterval?, pausedEnd: TimeInterval?) {
        self.trackID = trackID
        self.start = start
        self.end = end
        self.pausedStart = pausedStart
        self.pausedEnd = pausedEnd
    }
}

public struct MiniPlayerPausedSegmentLoop: Equatable, Sendable {
    public var trackID: UUID
    public var start: TimeInterval
    public var end: TimeInterval?

    public init(trackID: UUID, start: TimeInterval, end: TimeInterval?) {
        self.trackID = trackID
        self.start = start
        self.end = end
    }
}

public enum MiniPlayerSegmentLoopMath {
    public static let recentChoices: [TimeInterval] = [15, 30]

    public static func recentRange(currentTime: TimeInterval, seconds: TimeInterval, duration: TimeInterval) -> (start: TimeInterval, end: TimeInterval)? {
        guard currentTime.isFinite, seconds.isFinite, seconds > 0, duration.isFinite, duration > 0 else { return nil }
        let end = min(max(currentTime, 0), duration)
        let start = max(0, end - seconds)
        guard end - start >= SegmentLoop.minimumLength else { return nil }
        return (start, end)
    }

    public static func chapterRange(chapters: [Chapter], trackID: UUID, at time: TimeInterval, duration: TimeInterval) -> (start: TimeInterval, end: TimeInterval, title: String?)? {
        let ordered = ChapterIndex.chapters(chapters, for: trackID)
        guard !ordered.isEmpty, duration.isFinite, duration > 0 else { return nil }
        let active = ChapterIndex.activeChapter(in: ordered, trackID: trackID, at: time)
        let start = active?.startTime ?? 0
        let end = ordered.first { $0.startTime > start }?.startTime ?? duration
        guard min(end, duration) - start >= SegmentLoop.minimumLength else { return nil }
        return (start, min(end, duration), active?.title)
    }
}

public enum MiniPlayerSegmentLoopText {
    public static let title = "A-B Loop"
    public static let idleBadge = "A-B"
    public static let startOnlyBadge = "A Set"
    public static let activeBadge = "Loop"
    public static let pausedBadge = "Loop Off"
    public static let setStartTitle = "Set A Here"
    public static let setEndTitle = "Set B Here"
    public static let currentChapterTitle = "Loop Current Chapter"
    public static let enabledTitle = "Loop On"
    public static let jumpToStartTitle = "Jump to A"
    public static let clearTitle = "Clear Loop"
    public static let needsTrack = "Play a track to set an A-B loop"
    public static let needsStart = "Set A before setting B"
    public static let endTooClose = "Move at least half a second past A before setting B"
    public static let noChapters = "This track has no chapters to loop"
    public static let nothingToToggle = "Set A and B to turn the loop on or off"
    public static let nothingToClear = "No A-B loop is set"

    public static func recentTitle(seconds: TimeInterval) -> String {
        "Loop Last \(Int(seconds)) Seconds"
    }

    public static func clock(_ time: TimeInterval) -> String {
        MiniPlayerTimeText.clock(time)
    }

    public static func startMarkedStatus(at time: TimeInterval) -> String {
        "A set at \(clock(time)). Play on and set B to loop"
    }

    public static func loopingStatus(start: TimeInterval, end: TimeInterval) -> String {
        "Looping \(clock(start)) to \(clock(end))"
    }

    public static func recentStatus(seconds: TimeInterval, start: TimeInterval, end: TimeInterval) -> String {
        "Looping the last \(Int(seconds)) seconds, \(clock(start)) to \(clock(end))"
    }

    public static func chapterStatus(title: String?, start: TimeInterval, end: TimeInterval) -> String {
        let name = title.map { "chapter \($0)" } ?? "the start of the track"
        return "Looping \(name), \(clock(start)) to \(clock(end))"
    }

    public static func pausedStatus(start: TimeInterval, end: TimeInterval?) -> String {
        guard let end else { return "Loop paused with A at \(clock(start))" }
        return "Loop paused, \(clock(start)) to \(clock(end))"
    }

    public static func resumedStatus(start: TimeInterval, end: TimeInterval?) -> String {
        guard let end else { return "Loop resumed with A at \(clock(start))" }
        return "Loop resumed, \(clock(start)) to \(clock(end))"
    }

    public static let clearedStatus = "A-B loop cleared"

    public static func jumpedStatus(to time: TimeInterval) -> String {
        "Jumped back to A at \(clock(time))"
    }

    public static func recentTooShort(seconds: TimeInterval) -> String {
        "Less than half a second has played, so the last \(Int(seconds)) seconds cannot loop yet"
    }

    public static func rangeText(start: TimeInterval?, end: TimeInterval?, paused: MiniPlayerPausedSegmentLoop?) -> String {
        if let paused {
            guard let end = paused.end else { return "Paused, A \(clock(paused.start))" }
            return "Paused, A \(clock(paused.start))  B \(clock(end))"
        }
        guard let start else { return "No loop set" }
        guard let end else { return "A \(clock(start))" }
        return "A \(clock(start))  B \(clock(end))"
    }

    public static func buttonHelp(start: TimeInterval?, end: TimeInterval?, paused: Bool) -> String {
        if paused { return "A-B loop, paused" }
        guard let start else { return "A-B loop" }
        guard let end else { return "A-B loop, A set at \(clock(start))" }
        return "A-B loop on, \(clock(start)) to \(clock(end))"
    }
}
