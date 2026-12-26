import Foundation

public struct MiniPlayerChapterRow: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let startTime: TimeInterval
    public let startText: String
    public let isCurrent: Bool
    public let isSkipped: Bool
    public let progressFraction: Double?
    public let progressText: String?

    public init(
        id: UUID,
        title: String,
        startTime: TimeInterval,
        startText: String,
        isCurrent: Bool,
        isSkipped: Bool,
        progressFraction: Double?,
        progressText: String?
    ) {
        self.id = id
        self.title = title
        self.startTime = startTime
        self.startText = startText
        self.isCurrent = isCurrent
        self.isSkipped = isSkipped
        self.progressFraction = progressFraction
        self.progressText = progressText
    }
}

public enum MiniPlayerChapterText {
    public static let buttonTitle = "Chapters"
    public static let previousTitle = "Previous Chapter"
    public static let nextTitle = "Next Chapter"
    public static let noTrack = "Play a track to see its chapters in the Mini Player"
    public static let noChapters = "This track has no chapters"
    public static let beforeFirstChapter = "Before the first chapter"
    public static let needsTrackToJump = "Play a track before jumping to a chapter from the Mini Player"
    public static let missingChapter = "That chapter is not in this track"
    public static let jumpFailed = "Could not jump to that chapter"
    public static let noEarlierChapter = "There is no earlier chapter"
    public static let noLaterChapter = "There is no later chapter"

    public static func jumpedStatus(title: String) -> String {
        "Jumped to \(title) from the Mini Player"
    }

    public static func restartedStatus(title: String) -> String {
        "Restarted \(title) from the Mini Player"
    }

    public static func buttonHelp(currentTitle: String?, hasTrack: Bool, hasChapters: Bool) -> String {
        guard hasTrack else { return buttonTitle }
        guard hasChapters else { return "\(buttonTitle), none in this track" }
        guard let currentTitle, !currentTitle.isEmpty else { return buttonTitle }
        return "\(buttonTitle), now in \(currentTitle)"
    }

    public static func positionText(currentIndex: Int?, count: Int) -> String? {
        guard count > 0 else { return nil }
        guard let currentIndex, currentIndex >= 0, currentIndex < count else {
            return count == 1 ? "1 chapter" : "\(count) chapters"
        }
        return "Chapter \(currentIndex + 1) of \(count)"
    }

    public static func progressText(elapsed: TimeInterval, length: TimeInterval) -> String {
        "\(MiniPlayerTimeText.clock(elapsed)) of \(MiniPlayerTimeText.clock(length))"
    }
}

public enum MiniPlayerChapterPicker {
    public static func orderedChapters(_ chapters: [Chapter], trackID: UUID) -> [Chapter] {
        ChapterIndex.chapters(chapters, for: trackID)
    }

    public static func endTime(of chapter: Chapter, in ordered: [Chapter], duration: TimeInterval) -> TimeInterval? {
        if let next = ordered.first(where: { $0.startTime > chapter.startTime }) {
            return next.startTime
        }
        guard duration.isFinite, duration > chapter.startTime else { return nil }
        return duration
    }

    public static func progress(
        position: TimeInterval,
        start: TimeInterval,
        end: TimeInterval
    ) -> (fraction: Double, elapsed: TimeInterval, length: TimeInterval)? {
        guard position.isFinite, start.isFinite, end.isFinite, end > start else { return nil }
        let length = end - start
        let elapsed = min(max(position - start, 0), length)
        return (elapsed / length, elapsed, length)
    }

    public static func rows(
        chapters: [Chapter],
        trackID: UUID?,
        position: TimeInterval,
        duration: TimeInterval,
        skippedIDs: Set<UUID>
    ) -> [MiniPlayerChapterRow] {
        guard let trackID else { return [] }
        let ordered = orderedChapters(chapters, trackID: trackID)
        let current = ChapterIndex.activeChapter(in: ordered, trackID: trackID, at: position)
        return ordered.map { chapter in
            let isCurrent = chapter.id == current?.id
            var fraction: Double?
            var text: String?
            if isCurrent, let end = endTime(of: chapter, in: ordered, duration: duration),
               let progress = progress(position: position, start: chapter.startTime, end: end) {
                fraction = progress.fraction
                text = MiniPlayerChapterText.progressText(elapsed: progress.elapsed, length: progress.length)
            }
            return MiniPlayerChapterRow(
                id: chapter.id,
                title: chapter.title,
                startTime: chapter.startTime,
                startText: MiniPlayerTimeText.clock(chapter.startTime),
                isCurrent: isCurrent,
                isSkipped: skippedIDs.contains(chapter.id),
                progressFraction: fraction,
                progressText: text
            )
        }
    }
}
