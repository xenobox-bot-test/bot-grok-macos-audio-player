import Foundation

public enum MiniPlayerTranscriptSaving {
    public static let bookmarkLabelLimit = 60

    public static func cleanedLine(_ text: String) -> String {
        MiniPlayerTranscriptList.singleLine(text)
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func hasSavableText(_ cue: TranscriptCue) -> Bool {
        !cleanedLine(cue.text).isEmpty
    }

    public static func bookmarkLabel(for cue: TranscriptCue) -> String {
        let cleaned = cleanedLine(cue.text)
        guard !cleaned.isEmpty else { return Bookmark.defaultTitle(for: TranscriptCueBookmark.normalizedTime(cue.startTime)) }
        return truncated(cleaned, limit: bookmarkLabelLimit)
    }

    public static func truncated(_ text: String, limit: Int) -> String {
        guard limit > 1, text.count > limit else { return text }
        let head = String(text.prefix(limit - 1))
        if let space = head.lastIndex(of: " "), head.distance(from: head.startIndex, to: space) >= limit / 2 {
            return String(head[..<space]).trimmingCharacters(in: .whitespaces) + "\u{2026}"
        }
        return head.trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    public static func journalQuote(for cue: TranscriptCue) -> String {
        "\u{201C}\(cleanedLine(cue.text))\u{201D}"
    }

    public static func journalEntry(
        for cue: TranscriptCue,
        trackID: UUID,
        in entries: [ListeningJournalEntry]
    ) -> ListeningJournalEntry? {
        let quote = journalQuote(for: cue)
        let time = TranscriptCueBookmark.normalizedTime(cue.startTime)
        return entries.first { $0.trackID == trackID && $0.position == time && $0.text == quote }
    }

    public static func journalSavedCueIDs(
        in cues: [TranscriptCue],
        trackID: UUID?,
        entries: [ListeningJournalEntry]
    ) -> Set<Int> {
        guard let trackID else { return [] }
        let saved = Set(entries.filter { $0.trackID == trackID }.compactMap { entry -> String? in
            guard let position = entry.position else { return nil }
            return "\(position)|\(entry.text)"
        })
        guard !saved.isEmpty else { return [] }
        return Set(cues.filter { cue in
            saved.contains("\(TranscriptCueBookmark.normalizedTime(cue.startTime))|\(journalQuote(for: cue))")
        }.map(\.id))
    }
}

extension MiniPlayerTranscriptText {
    public static let bookmarkLineTitle = "Bookmark"
    public static let saveLineToJournalTitle = "Save to Journal"
    public static let bookmarkCurrentLineTitle = "Bookmark Current Line"
    public static let saveCurrentLineToJournalTitle = "Save Current Line to Journal"
    public static let blankLine = "This transcript line has no text to save"
    public static let foreignLine = "That transcript line is not part of this episode"
    public static let bookmarkFailed = "Could not bookmark that transcript line"
    public static let bookmarkedBadgeHelp = "Bookmarked"
    public static let journalBadgeHelp = "Saved to Journal"

    public static func bookmarkedStatus(timeText: String) -> String {
        "Bookmarked at \(timeText)"
    }

    public static func alreadyBookmarkedStatus(timeText: String) -> String {
        "Already bookmarked at \(timeText)"
    }

    public static func savedToJournalStatus(timeText: String) -> String {
        "Saved to Journal at \(timeText)"
    }

    public static func alreadyInJournalStatus(timeText: String) -> String {
        "Already in the Journal at \(timeText)"
    }
}
