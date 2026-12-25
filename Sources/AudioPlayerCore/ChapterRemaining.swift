import Foundation

public struct ChapterRemaining: Equatable, Sendable {
    public let chapter: Chapter
    public let chapterNumber: Int
    public let chapterCount: Int
    public let chapterEnd: TimeInterval
    public let nextChapterTitle: String?
    public let mediaSecondsLeft: TimeInterval
    public let skippedSilenceSeconds: TimeInterval
    public let listeningSecondsLeft: TimeInterval
    public let endsAtOutroSkip: Bool

    public init(
        chapter: Chapter,
        chapterNumber: Int,
        chapterCount: Int,
        chapterEnd: TimeInterval,
        nextChapterTitle: String?,
        mediaSecondsLeft: TimeInterval,
        skippedSilenceSeconds: TimeInterval,
        listeningSecondsLeft: TimeInterval,
        endsAtOutroSkip: Bool
    ) {
        self.chapter = chapter
        self.chapterNumber = chapterNumber
        self.chapterCount = chapterCount
        self.chapterEnd = chapterEnd
        self.nextChapterTitle = nextChapterTitle
        self.mediaSecondsLeft = mediaSecondsLeft
        self.skippedSilenceSeconds = skippedSilenceSeconds
        self.listeningSecondsLeft = listeningSecondsLeft
        self.endsAtOutroSkip = endsAtOutroSkip
    }

    public static func skippedSilenceSeconds(
        from start: TimeInterval,
        to end: TimeInterval,
        ranges: [SilenceRange]
    ) -> TimeInterval {
        guard end > start else { return 0 }
        return SilenceSkipper.merged(ranges).reduce(0) { total, range in
            let lower = max(range.start, start)
            let upper = min(range.end, end)
            return total + max(0, upper - lower)
        }
    }

    public static func calculate(
        chapters: [Chapter],
        trackID: UUID,
        position: TimeInterval,
        duration: TimeInterval,
        rate: Float,
        introSeconds: TimeInterval = 0,
        outroSeconds: TimeInterval = 0,
        keepsPositionInsideOutro: Bool = false,
        silenceSkippingEnabled: Bool = false,
        silenceRanges: [SilenceRange] = []
    ) -> ChapterRemaining? {
        let ordered = ChapterIndex.chapters(chapters, for: trackID)
        guard !ordered.isEmpty else { return nil }
        let length = UpNextTimeLeft.sanitized(duration)
        guard length > 0 else { return nil }
        guard ChapterIndex.activeChapter(in: ordered, trackID: trackID, at: position) != nil else { return nil }

        var start = min(UpNextTimeLeft.sanitized(position), length)
        if ShowTrimTiming.startsAtBeginning(start),
           let intro = ShowTrimTiming.introTarget(introSeconds: introSeconds, outroSeconds: outroSeconds, duration: length) {
            start = intro
        }
        guard let current = ChapterIndex.activeChapter(in: ordered, trackID: trackID, at: start),
              let currentIndex = ordered.firstIndex(of: current) else { return nil }

        let next = currentIndex + 1 < ordered.count ? ordered[currentIndex + 1] : nil
        let chapterEnd = min(next?.startTime ?? length, length)
        var end = chapterEnd
        var endsAtOutroSkip = false
        if !keepsPositionInsideOutro,
           let outro = ShowTrimTiming.outroStart(outroSeconds: outroSeconds, introSeconds: introSeconds, duration: length),
           start < outro, outro < end {
            end = outro
            endsAtOutroSkip = true
        }
        let media = max(0, end - start)
        guard media > 0 else { return nil }
        let skipped = silenceSkippingEnabled
            ? skippedSilenceSeconds(from: start, to: end, ranges: silenceRanges)
            : 0
        let audible = max(0, media - skipped)
        let listening = audible / Double(PlaybackRate(rate).value)
        return ChapterRemaining(
            chapter: current,
            chapterNumber: currentIndex + 1,
            chapterCount: ordered.count,
            chapterEnd: end,
            nextChapterTitle: endsAtOutroSkip ? nil : next?.title,
            mediaSecondsLeft: media,
            skippedSilenceSeconds: skipped,
            listeningSecondsLeft: listening,
            endsAtOutroSkip: endsAtOutroSkip
        )
    }
}

public enum ChapterRemainingFormatting {
    public static func playerText(listeningSeconds: TimeInterval, finishClock: String, isPlaying: Bool) -> String {
        let left = UpNextTimeLeft.durationText(listeningSeconds) + " left in chapter"
        return isPlaying ? left + " · Ends " + finishClock : left + " · Ends " + finishClock + " if resumed"
    }

    public static func rowText(listeningSeconds: TimeInterval) -> String {
        UpNextTimeLeft.durationText(listeningSeconds) + " left"
    }

    public static func detailText(_ remaining: ChapterRemaining, isPlaying: Bool) -> String {
        var parts = [
            "Chapter \(remaining.chapterNumber) of \(remaining.chapterCount): \(remaining.chapter.title)",
            UpNextTimeLeft.durationText(remaining.listeningSecondsLeft) + " of listening left"
        ]
        if remaining.endsAtOutroSkip {
            parts.append("this chapter ends early at the show outro skip")
        } else if let next = remaining.nextChapterTitle {
            parts.append("then \(next)")
        } else {
            parts.append("last chapter of this track")
        }
        if remaining.skippedSilenceSeconds > 0 {
            parts.append(UpNextTimeLeft.durationText(remaining.skippedSilenceSeconds) + " of silence skipped")
        }
        if !isPlaying {
            parts.append("counted from now as if playback resumes")
        }
        return parts.joined(separator: ", ")
    }
}
