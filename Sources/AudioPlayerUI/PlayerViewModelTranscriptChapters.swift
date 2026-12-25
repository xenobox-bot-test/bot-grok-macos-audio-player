import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var canToggleTranscriptChapterHeaders: Bool {
        hasTranscriptForCurrentTrack && !currentTrackChapters.isEmpty
    }

    public var transcriptChapterHeadersButtonTitle: String {
        showsTranscriptChapterHeaders ? "Hide Chapter Headers" : "Show Chapter Headers"
    }

    public func toggleTranscriptChapterHeaders() {
        showsTranscriptChapterHeaders.toggle()
    }

    public var transcriptChapterHeaderLayout: TranscriptChapterHeaderLayout {
        guard showsTranscriptChapterHeaders, hasTranscriptForCurrentTrack else { return .empty }
        let visible = visibleTranscriptCues
        let endsWithLastLine = visible.last?.id == currentTrackTranscriptCues.last?.id
        return TranscriptChapterGrouping.layout(
            visibleCues: visible,
            chapters: currentTrackChapters,
            includesTrailingChapters: endsWithLastLine
        )
    }

    public func transcriptChapterHeaders(before cue: TranscriptCue) -> [TranscriptChapterHeader] {
        transcriptChapterHeaderLayout.headers(beforeCueID: cue.id)
    }

    public var trailingTranscriptChapterHeaders: [TranscriptChapterHeader] {
        transcriptChapterHeaderLayout.trailingHeaders
    }

    public func transcriptChapterTitle(for cue: TranscriptCue) -> String? {
        TranscriptChapterGrouping.chapterTitle(for: cue, chapters: currentTrackChapters)
    }

    public func isCurrentTranscriptChapterHeader(_ header: TranscriptChapterHeader) -> Bool {
        activeChapter?.id == header.chapterID
    }

    public func transcriptChapterHeaderHelp(_ header: TranscriptChapterHeader) -> String {
        "Jump to chapter \(header.title) at \(TimeFormatting.clock(header.startTime))"
    }

    @discardableResult
    public func seek(toTranscriptChapterHeader header: TranscriptChapterHeader) -> Bool {
        guard currentTrackChapters.contains(where: { $0.id == header.chapterID }) else { return false }
        return seek(to: header.startTime)
    }
}
