import Foundation

public struct TranscriptChapterHeader: Identifiable, Equatable, Hashable, Sendable {
    public let chapterID: UUID
    public let title: String
    public let startTime: TimeInterval

    public var id: UUID { chapterID }

    public init(chapterID: UUID, title: String, startTime: TimeInterval) {
        self.chapterID = chapterID
        self.title = title
        self.startTime = startTime
    }

    public init(chapter: Chapter) {
        self.init(chapterID: chapter.id, title: chapter.title, startTime: chapter.startTime)
    }
}

public struct TranscriptChapterHeaderLayout: Equatable, Sendable {
    public let headersBeforeCueID: [Int: [TranscriptChapterHeader]]
    public let trailingHeaders: [TranscriptChapterHeader]

    public init(headersBeforeCueID: [Int: [TranscriptChapterHeader]], trailingHeaders: [TranscriptChapterHeader]) {
        self.headersBeforeCueID = headersBeforeCueID
        self.trailingHeaders = trailingHeaders
    }

    public static let empty = TranscriptChapterHeaderLayout(headersBeforeCueID: [:], trailingHeaders: [])

    public func headers(beforeCueID cueID: Int) -> [TranscriptChapterHeader] {
        headersBeforeCueID[cueID] ?? []
    }

    public var headerCount: Int {
        headersBeforeCueID.values.reduce(0) { $0 + $1.count } + trailingHeaders.count
    }
}

public enum TranscriptChapterGrouping {
    public static func orderedChapters(_ chapters: [Chapter]) -> [Chapter] {
        chapters.enumerated().sorted { lhs, rhs in
            if lhs.element.startTime != rhs.element.startTime { return lhs.element.startTime < rhs.element.startTime }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    public static func layout(visibleCues: [TranscriptCue], chapters: [Chapter], includesTrailingChapters: Bool = true) -> TranscriptChapterHeaderLayout {
        let ordered = orderedChapters(chapters)
        guard !ordered.isEmpty else { return .empty }
        guard !visibleCues.isEmpty else { return .empty }
        var headersBeforeCueID: [Int: [TranscriptChapterHeader]] = [:]
        var nextChapterIndex = 0
        for (index, cue) in visibleCues.enumerated() {
            let lowerBound = index == 0 ? -Double.infinity : visibleCues[index - 1].startTime
            var headers: [TranscriptChapterHeader] = []
            while nextChapterIndex < ordered.count {
                let chapter = ordered[nextChapterIndex]
                guard chapter.startTime > lowerBound, chapter.startTime <= cue.startTime else { break }
                headers.append(TranscriptChapterHeader(chapter: chapter))
                nextChapterIndex += 1
            }
            if !headers.isEmpty {
                headersBeforeCueID[cue.id] = headers
            }
        }
        let trailing = includesTrailingChapters ? ordered[nextChapterIndex...].map(TranscriptChapterHeader.init(chapter:)) : []
        return TranscriptChapterHeaderLayout(headersBeforeCueID: headersBeforeCueID, trailingHeaders: trailing)
    }

    public static func chapterTitle(for cue: TranscriptCue, chapters: [Chapter]) -> String? {
        orderedChapters(chapters).last { $0.startTime <= cue.startTime }?.title
    }
}
