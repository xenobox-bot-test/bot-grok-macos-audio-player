import Foundation

public struct SleepChapterStop: Equatable, Sendable {
    public let trackID: UUID
    public let chapterStart: TimeInterval
    public let chapterEnd: TimeInterval
    public let chapterTitle: String?
    public let endsTrack: Bool

    public init(trackID: UUID, chapterStart: TimeInterval, chapterEnd: TimeInterval, chapterTitle: String?, endsTrack: Bool) {
        self.trackID = trackID
        self.chapterStart = chapterStart
        self.chapterEnd = chapterEnd
        self.chapterTitle = chapterTitle
        self.endsTrack = endsTrack
    }

    public static let boundaryTolerance: TimeInterval = 0.05

    public static func resolve(
        chapters: [Chapter],
        trackID: UUID,
        position: TimeInterval,
        duration: TimeInterval,
        outroSeconds: TimeInterval = 0,
        introSeconds: TimeInterval = 0,
        keepsPositionInsideOutro: Bool = false
    ) -> SleepChapterStop? {
        let ordered = ChapterIndex.chapters(chapters, for: trackID)
        guard !ordered.isEmpty, duration.isFinite, duration > 0 else { return nil }
        let time = position.isFinite ? min(max(0, position), duration) : 0
        let active = ChapterIndex.activeChapter(in: ordered, trackID: trackID, at: time)
        let start = active?.startTime ?? 0
        let next = ordered.first { $0.startTime > time }
        var end = min(next?.startTime ?? duration, duration)
        if !keepsPositionInsideOutro,
           let outro = ShowTrimTiming.outroStart(outroSeconds: outroSeconds, introSeconds: introSeconds, duration: duration),
           time < outro, outro < end {
            end = outro
        }
        guard end > time else { return nil }
        return SleepChapterStop(
            trackID: trackID,
            chapterStart: start,
            chapterEnd: end,
            chapterTitle: active?.title,
            endsTrack: end >= duration - boundaryTolerance
        )
    }

    public static func resolve(
        chapters: [Chapter],
        keepingChapterStartingAt chapterStart: TimeInterval,
        trackID: UUID,
        duration: TimeInterval,
        outroSeconds: TimeInterval = 0,
        introSeconds: TimeInterval = 0,
        keepsPositionInsideOutro: Bool = false
    ) -> SleepChapterStop? {
        let ordered = ChapterIndex.chapters(chapters, for: trackID)
        let stillPresent = chapterStart <= boundaryTolerance
            || ordered.contains { abs($0.startTime - chapterStart) <= boundaryTolerance }
        guard stillPresent else { return nil }
        return resolve(
            chapters: chapters,
            trackID: trackID,
            position: chapterStart,
            duration: duration,
            outroSeconds: outroSeconds,
            introSeconds: introSeconds,
            keepsPositionInsideOutro: keepsPositionInsideOutro
        )
    }
}
