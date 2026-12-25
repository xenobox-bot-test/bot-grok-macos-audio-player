import Foundation

public struct ChapterRepeatRange: Equatable, Sendable {
    public var trackID: UUID
    public var chapterStart: TimeInterval
    public var chapterEnd: TimeInterval
    public var chapterTitle: String?

    public init(trackID: UUID, chapterStart: TimeInterval, chapterEnd: TimeInterval, chapterTitle: String?) {
        self.trackID = trackID
        self.chapterStart = chapterStart.isFinite ? max(0, chapterStart) : 0
        self.chapterEnd = chapterEnd.isFinite ? max(0, chapterEnd) : 0
        self.chapterTitle = chapterTitle
    }

    public var length: TimeInterval { max(0, chapterEnd - chapterStart) }

    public var displayTitle: String {
        guard let chapterTitle, !chapterTitle.isEmpty else { return "the start of the track" }
        return chapterTitle
    }

    public func contains(_ time: TimeInterval) -> Bool {
        guard time.isFinite else { return false }
        return time + ChapterRepeat.boundaryTolerance >= chapterStart && time < chapterEnd
    }

    public func endsTrack(duration: TimeInterval) -> Bool {
        chapterEnd >= duration - ChapterRepeat.boundaryTolerance
    }
}

public struct ChapterRepeat: Equatable, Sendable {
    public static let boundaryTolerance: TimeInterval = 0.05
    public static let minimumLength: TimeInterval = 0.5

    public private(set) var range: ChapterRepeatRange?
    public private(set) var completedLoopCount = 0

    public init() {}

    public var isActive: Bool { range != nil }

    public var trackID: UUID? { range?.trackID }

    @discardableResult
    public mutating func start(_ newRange: ChapterRepeatRange) -> Bool {
        guard newRange.length >= Self.minimumLength else { return false }
        range = newRange
        completedLoopCount = 0
        return true
    }

    public mutating func updateBounds(_ newRange: ChapterRepeatRange) {
        guard let range, range.trackID == newRange.trackID, newRange.length >= Self.minimumLength else { return }
        self.range = newRange
    }

    public mutating func clear() {
        range = nil
        completedLoopCount = 0
    }

    public mutating func clearIfTrackChanged(to newTrackID: UUID?) {
        guard let trackID = range?.trackID, trackID != newTrackID else { return }
        clear()
    }

    public mutating func recordLoop() {
        completedLoopCount += 1
    }

    public func loopBackTarget(at time: TimeInterval, trackID: UUID?) -> TimeInterval? {
        guard let range, range.trackID == trackID, time.isFinite else { return nil }
        guard time >= range.chapterEnd else { return nil }
        return range.chapterStart
    }

    public func restartsAfterTrackEnd(trackID: UUID?, duration: TimeInterval) -> Bool {
        guard let range, range.trackID == trackID, duration > 0 else { return false }
        return range.endsTrack(duration: duration)
    }
}

public enum ChapterRepeatPlanner {
    public static func range(
        chapters: [Chapter],
        trackID: UUID,
        at time: TimeInterval,
        duration: TimeInterval
    ) -> ChapterRepeatRange? {
        guard duration.isFinite, duration > 0 else { return nil }
        let ordered = ChapterIndex.chapters(chapters, for: trackID)
        guard !ordered.isEmpty else { return nil }
        let position = time.isFinite ? min(max(0, time), duration) : 0
        let active = ChapterIndex.activeChapter(in: ordered, trackID: trackID, at: position)
        let start = active?.startTime ?? 0
        let next = ordered.first { $0.startTime > position && $0.startTime > start }
        let end = min(next?.startTime ?? duration, duration)
        let range = ChapterRepeatRange(trackID: trackID, chapterStart: start, chapterEnd: end, chapterTitle: active?.title)
        guard range.length >= ChapterRepeat.minimumLength else { return nil }
        return range
    }

    public static func range(
        chapters: [Chapter],
        keepingChapterStartingAt chapterStart: TimeInterval,
        trackID: UUID,
        duration: TimeInterval
    ) -> ChapterRepeatRange? {
        let ordered = ChapterIndex.chapters(chapters, for: trackID)
        let stillPresent = chapterStart <= ChapterRepeat.boundaryTolerance
            || ordered.contains { abs($0.startTime - chapterStart) <= ChapterRepeat.boundaryTolerance }
        guard stillPresent else { return nil }
        return range(chapters: chapters, trackID: trackID, at: chapterStart, duration: duration)
    }

    public static func range(
        of chapter: Chapter,
        chapters: [Chapter],
        duration: TimeInterval
    ) -> ChapterRepeatRange? {
        range(chapters: chapters, keepingChapterStartingAt: chapter.startTime, trackID: chapter.trackID, duration: duration)
    }
}
