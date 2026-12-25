import Foundation

public struct SkippedChapterMark: Codable, Equatable, Hashable, Sendable {
    public var trackID: UUID
    public var startTime: TimeInterval

    public init(trackID: UUID, startTime: TimeInterval) {
        self.trackID = trackID
        self.startTime = startTime.isFinite ? max(0, startTime) : 0
    }

    public init(chapter: Chapter) {
        self.init(trackID: chapter.trackID, startTime: chapter.startTime)
    }

    public func matches(_ chapter: Chapter) -> Bool {
        trackID == chapter.trackID && abs(startTime - chapter.startTime) < SkippedChapterLog.matchTolerance
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case startTime
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            trackID: try container.decode(UUID.self, forKey: .trackID),
            startTime: try container.decodeIfPresent(TimeInterval.self, forKey: .startTime) ?? 0
        )
    }
}

public enum SkippedChapterLog {
    public static let matchTolerance: TimeInterval = 0.05

    public static func normalized(_ marks: [SkippedChapterMark]) -> [SkippedChapterMark] {
        var result: [SkippedChapterMark] = []
        for mark in marks {
            let clean = SkippedChapterMark(trackID: mark.trackID, startTime: mark.startTime)
            let duplicate = result.contains {
                $0.trackID == clean.trackID && abs($0.startTime - clean.startTime) < matchTolerance
            }
            if !duplicate {
                result.append(clean)
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.trackID != rhs.trackID { return lhs.trackID.uuidString < rhs.trackID.uuidString }
            return lhs.startTime < rhs.startTime
        }
    }

    public static func contains(_ chapter: Chapter, in marks: [SkippedChapterMark]) -> Bool {
        marks.contains { $0.matches(chapter) }
    }

    public static func toggling(_ chapter: Chapter, in marks: [SkippedChapterMark]) -> [SkippedChapterMark] {
        if contains(chapter, in: marks) {
            return normalized(marks.filter { !$0.matches(chapter) })
        }
        return normalized(marks + [SkippedChapterMark(chapter: chapter)])
    }

    public static func droppingMarks(notIn trackIDs: Set<UUID>, from marks: [SkippedChapterMark]) -> [SkippedChapterMark] {
        marks.filter { trackIDs.contains($0.trackID) }
    }
}

public struct ChapterSkipTarget: Equatable, Sendable {
    public var runStart: TimeInterval
    public var destination: TimeInterval
    public var finishesTrack: Bool
    public var skippedTitles: [String]

    public init(runStart: TimeInterval, destination: TimeInterval, finishesTrack: Bool, skippedTitles: [String]) {
        self.runStart = runStart
        self.destination = destination
        self.finishesTrack = finishesTrack
        self.skippedTitles = skippedTitles
    }

    public var statusText: String {
        guard let first = skippedTitles.first else { return "Skipped chapter" }
        if skippedTitles.count == 1 {
            return finishesTrack ? "Skipped \(first) and finished the track" : "Skipped \(first)"
        }
        let more = skippedTitles.count - 1
        let suffix = more == 1 ? "1 more chapter" : "\(more) more chapters"
        return finishesTrack ? "Skipped \(first) and \(suffix) and finished the track" : "Skipped \(first) and \(suffix)"
    }
}

public enum ChapterSkipPlanner {
    public static func target(
        at time: TimeInterval,
        chapters: [Chapter],
        trackID: UUID,
        marks: [SkippedChapterMark],
        duration: TimeInterval
    ) -> ChapterSkipTarget? {
        guard !marks.isEmpty, time.isFinite else { return nil }
        let ordered = ChapterIndex.chapters(chapters, for: trackID)
        guard let active = ChapterIndex.activeChapter(in: ordered, trackID: trackID, at: time),
              let activeIndex = ordered.firstIndex(of: active),
              SkippedChapterLog.contains(active, in: marks) else { return nil }
        var runStartIndex = activeIndex
        while runStartIndex > 0, SkippedChapterLog.contains(ordered[runStartIndex - 1], in: marks) {
            runStartIndex -= 1
        }
        var endIndex = runStartIndex
        var titles: [String] = []
        while endIndex < ordered.count, SkippedChapterLog.contains(ordered[endIndex], in: marks) {
            titles.append(ordered[endIndex].title)
            endIndex += 1
        }
        let runStart = ordered[runStartIndex].startTime
        if endIndex < ordered.count {
            let destination = ordered[endIndex].startTime
            guard destination > time else { return nil }
            return ChapterSkipTarget(runStart: runStart, destination: destination, finishesTrack: false, skippedTitles: titles)
        }
        guard duration.isFinite, duration > time else { return nil }
        return ChapterSkipTarget(runStart: runStart, destination: duration, finishesTrack: true, skippedTitles: titles)
    }
}
