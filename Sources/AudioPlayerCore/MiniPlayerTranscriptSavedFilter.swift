import Foundation

public enum MiniPlayerTranscriptSavedFilter: String, CaseIterable, Equatable, Sendable, Identifiable {
    case all
    case saved
    case bookmarked
    case inJournal

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All"
        case .saved: return "Saved"
        case .bookmarked: return "Bookmarked"
        case .inJournal: return "In Journal"
        }
    }

    public func includes(isBookmarked: Bool, isInJournal: Bool) -> Bool {
        switch self {
        case .all: return true
        case .saved: return isBookmarked || isInJournal
        case .bookmarked: return isBookmarked
        case .inJournal: return isInJournal
        }
    }
}

extension MiniPlayerTranscriptList {
    public static func filtered(
        rows: [MiniPlayerTranscriptRow],
        filter: MiniPlayerTranscriptSavedFilter,
        bookmarkedCueIDs: Set<Int>,
        journalCueIDs: Set<Int>
    ) -> [MiniPlayerTranscriptRow] {
        guard filter != .all else { return rows }
        return rows.filter {
            filter.includes(
                isBookmarked: bookmarkedCueIDs.contains($0.cueID),
                isInJournal: journalCueIDs.contains($0.cueID)
            )
        }
    }

    public static func filterCount(
        rows: [MiniPlayerTranscriptRow],
        filter: MiniPlayerTranscriptSavedFilter,
        bookmarkedCueIDs: Set<Int>,
        journalCueIDs: Set<Int>
    ) -> Int {
        filtered(rows: rows, filter: filter, bookmarkedCueIDs: bookmarkedCueIDs, journalCueIDs: journalCueIDs).count
    }

    public static func emptyText(
        status: TranscriptDocument.Status,
        hasTrack: Bool,
        totalCount: Int,
        search: String,
        filter: MiniPlayerTranscriptSavedFilter,
        searchMatchCount: Int
    ) -> String? {
        guard hasTrack else { return MiniPlayerTranscriptText.noTrack }
        switch status {
        case .missing: return MiniPlayerTranscriptText.missing
        case .unreadable: return MiniPlayerTranscriptText.unreadable
        case .empty: return MiniPlayerTranscriptText.emptyFile
        case .loaded:
            guard totalCount > 0 else { return MiniPlayerTranscriptText.emptyFile }
            if searchMatchCount == 0 {
                return TranscriptSearch.normalized(search).isEmpty ? nil : MiniPlayerTranscriptText.noMatches(search: search)
            }
            return filter == .all ? nil : MiniPlayerTranscriptText.noLinesForFilter(filter, search: search)
        }
    }
}

public enum MiniPlayerTranscriptSaveKind: Equatable, Sendable {
    case bookmark
    case journal
}

public struct MiniPlayerTranscriptSaveRecord: Equatable, Sendable {
    public var kind: MiniPlayerTranscriptSaveKind
    public var itemID: UUID
    public var trackID: UUID
    public var timeText: String

    public init(kind: MiniPlayerTranscriptSaveKind, itemID: UUID, trackID: UUID, timeText: String) {
        self.kind = kind
        self.itemID = itemID
        self.trackID = trackID
        self.timeText = timeText
    }

    public func isStillPresent(trackID currentTrackID: UUID?, bookmarkIDs: [UUID], journalEntryIDs: [UUID]) -> Bool {
        guard currentTrackID == trackID else { return false }
        switch kind {
        case .bookmark: return bookmarkIDs.contains(itemID)
        case .journal: return journalEntryIDs.contains(itemID)
        }
    }
}

extension MiniPlayerTranscriptText {
    public static let showAllLinesTitle = "Show All Lines"
    public static let undoSaveTitle = "Undo"
    public static let nothingToUndoSave = "There is no transcript save to undo"
    public static let savedItemAlreadyRemoved = "That saved transcript line was already removed"

    public static func filterTitle(_ filter: MiniPlayerTranscriptSavedFilter, count: Int) -> String {
        "\(filter.title) (\(count))"
    }

    public static func noLinesForFilter(_ filter: MiniPlayerTranscriptSavedFilter, search: String) -> String {
        let base: String
        switch filter {
        case .all: base = "No transcript lines"
        case .saved: base = "No saved transcript lines"
        case .bookmarked: base = "No bookmarked transcript lines"
        case .inJournal: base = "No transcript lines are in the Journal"
        }
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return "\(base) match \u{201C}\(trimmed)\u{201D}"
    }

    public static func undoneBookmarkStatus(timeText: String) -> String {
        "Removed the bookmark at \(timeText)"
    }

    public static func undoneJournalStatus(timeText: String) -> String {
        "Removed the Journal entry at \(timeText)"
    }

    public static func undoSaveHelp(kind: MiniPlayerTranscriptSaveKind, timeText: String) -> String {
        switch kind {
        case .bookmark: return "Undo the bookmark at \(timeText)"
        case .journal: return "Undo saving the line at \(timeText) to the Journal"
        }
    }
}
