import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var canCopyTranscript: Bool {
        hasTranscriptForCurrentTrack
    }

    public var canCopyVisibleTranscriptLines: Bool {
        !visibleTranscriptCues.isEmpty
    }

    public var canCopyCurrentTranscriptLine: Bool {
        activeTranscriptCue != nil
    }

    public var copyVisibleTranscriptLinesTitle: String {
        if showsBookmarkedTranscriptLinesOnly {
            return isTranscriptSearchActive ? "Copy Matching Bookmarked Lines" : "Copy Bookmarked Lines"
        }
        return isTranscriptSearchActive ? "Copy Matching Lines" : "Copy Transcript"
    }

    public func transcriptExportText(style: TranscriptQuoteStyle) -> String {
        TranscriptQuoteExport.export(cues: currentTrackTranscriptCues, trackTitle: currentTrack?.title, style: style)
    }

    public func visibleTranscriptLinesExportText(style: TranscriptQuoteStyle) -> String {
        TranscriptQuoteExport.export(cues: visibleTranscriptCues, trackTitle: currentTrack?.title, style: style)
    }

    public func transcriptQuoteText(for cue: TranscriptCue, style: TranscriptQuoteStyle) -> String {
        TranscriptQuoteExport.quote(cue: cue, trackTitle: currentTrack?.title, style: style)
    }

    @discardableResult
    public func copyTranscript(style: TranscriptQuoteStyle = .plain, to pasteboard: NSPasteboard = .general) -> Bool {
        guard canCopyTranscript else {
            transcriptCopyRecord = nil
            return false
        }
        return writeTranscriptCopy(
            transcriptExportText(style: style),
            status: TranscriptQuoteExport.copiedLinesStatus(count: currentTrackTranscriptCues.count, matchingOnly: false, style: style),
            to: pasteboard
        )
    }

    @discardableResult
    public func copyVisibleTranscriptLines(style: TranscriptQuoteStyle = .plain, to pasteboard: NSPasteboard = .general) -> Bool {
        let cues = visibleTranscriptCues
        guard !cues.isEmpty else {
            transcriptCopyRecord = nil
            return false
        }
        return writeTranscriptCopy(
            visibleTranscriptLinesExportText(style: style),
            status: TranscriptQuoteExport.copiedLinesStatus(count: cues.count, matchingOnly: isTranscriptLineFilterActive, style: style),
            to: pasteboard
        )
    }

    @discardableResult
    public func copyTranscriptLine(_ cue: TranscriptCue, style: TranscriptQuoteStyle = .plain, to pasteboard: NSPasteboard = .general) -> Bool {
        guard currentTrackTranscriptCues.contains(cue) else {
            transcriptCopyRecord = nil
            return false
        }
        let status = style == .markdown ? "Copied line as Markdown" : "Copied line"
        return writeTranscriptCopy(transcriptQuoteText(for: cue, style: style), status: status, to: pasteboard)
    }

    @discardableResult
    public func copyCurrentTranscriptLine(style: TranscriptQuoteStyle = .plain, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let cue = activeTranscriptCue else {
            transcriptCopyRecord = nil
            return false
        }
        return copyTranscriptLine(cue, style: style, to: pasteboard)
    }

    public var transcriptCopyStatus: String? {
        guard let record = transcriptCopyRecord, record.trackID == currentTrack?.id else { return nil }
        return record.text
    }

    public func clearTranscriptCopyStatus() {
        transcriptCopyRecord = nil
    }

    private func writeTranscriptCopy(_ text: String, status: String, to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        let copied = pasteboard.setString(text, forType: .string)
        transcriptCopyRecord = currentTrack.map { ($0.id, copied ? status : "Could not copy transcript") }
        return copied
    }
}
