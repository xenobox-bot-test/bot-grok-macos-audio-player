import Foundation

public struct MiniPlayerTranscriptRow: Equatable, Sendable, Identifiable {
    public var cueID: Int
    public var startTime: TimeInterval
    public var timeText: String
    public var text: String
    public var isCurrent: Bool

    public var id: Int { cueID }

    public init(cueID: Int, startTime: TimeInterval, timeText: String, text: String, isCurrent: Bool) {
        self.cueID = cueID
        self.startTime = startTime
        self.timeText = timeText
        self.text = text
        self.isCurrent = isCurrent
    }

    public var jumpHelp: String {
        "Jump to \(timeText)"
    }
}

public enum MiniPlayerTranscriptText {
    public static let title = "Transcript"
    public static let searchPlaceholder = "Search transcript"
    public static let previousLineTitle = "Previous Line"
    public static let nextLineTitle = "Next Line"
    public static let jumpToCurrentTitle = "Jump to Current Line"
    public static let copyCurrentLineTitle = "Copy Current Line"
    public static let copyVisibleTitle = "Copy Visible Lines"
    public static let reloadTitle = "Reload"
    public static let noTrack = "Choose an episode to read its transcript"
    public static let missing = "No transcript file sits next to this episode"
    public static let unreadable = "The transcript file next to this episode could not be read"
    public static let emptyFile = "The transcript file next to this episode has no lines"
    public static let noCurrentLine = "No transcript line is being spoken right now"
    public static let noVisibleLines = "No transcript lines are visible to copy"
    public static let copyFailed = "Could not copy the transcript"
    public static let jumpFailed = "Could not jump to that transcript line"
    public static let noNextLine = "This is the last transcript line"
    public static let noPreviousLine = "This is the first transcript line"

    public static func buttonHelp(hasTranscript: Bool, hasTrack: Bool) -> String {
        guard hasTrack else { return noTrack }
        return hasTranscript ? "Transcript: follow, search and jump to lines" : missing
    }

    public static func countText(visible: Int, total: Int) -> String {
        if visible == total {
            return total == 1 ? "1 line" : "\(total) lines"
        }
        return "\(visible) of \(total) lines"
    }

    public static func noMatches(search: String) -> String {
        "No transcript lines match \u{201C}\(search.trimmingCharacters(in: .whitespacesAndNewlines))\u{201D}"
    }

    public static func jumpedStatus(timeText: String) -> String {
        "Jumped to the transcript line at \(timeText)"
    }

    public static func copiedLineStatus(timeText: String) -> String {
        "Copied the transcript line at \(timeText)"
    }

    public static func copiedVisibleStatus(count: Int) -> String {
        count == 1 ? "Copied 1 transcript line" : "Copied \(count) transcript lines"
    }

    public static func reloadedStatus(lineCount: Int) -> String {
        lineCount == 1 ? "Reloaded the transcript with 1 line" : "Reloaded the transcript with \(lineCount) lines"
    }
}

public enum MiniPlayerTranscriptList {
    public static func singleLine(_ text: String) -> String {
        text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func rows(cues: [TranscriptCue], search: String, currentCueID: Int?) -> [MiniPlayerTranscriptRow] {
        TranscriptSearch.matchingCues(in: cues, query: search).map { cue in
            MiniPlayerTranscriptRow(
                cueID: cue.id,
                startTime: cue.startTime,
                timeText: MiniPlayerTimeText.clock(cue.startTime),
                text: singleLine(cue.text),
                isCurrent: cue.id == currentCueID
            )
        }
    }

    public static func emptyText(status: TranscriptDocument.Status, hasTrack: Bool, totalCount: Int, search: String) -> String? {
        guard hasTrack else { return MiniPlayerTranscriptText.noTrack }
        switch status {
        case .missing: return MiniPlayerTranscriptText.missing
        case .unreadable: return MiniPlayerTranscriptText.unreadable
        case .empty: return MiniPlayerTranscriptText.emptyFile
        case .loaded:
            guard totalCount > 0 else { return MiniPlayerTranscriptText.emptyFile }
            return TranscriptSearch.normalized(search).isEmpty ? nil : MiniPlayerTranscriptText.noMatches(search: search)
        }
    }

    public static func copyText(rows: [MiniPlayerTranscriptRow]) -> String {
        rows.map { "[\($0.timeText)] \($0.text)" }.joined(separator: "\n")
    }
}
