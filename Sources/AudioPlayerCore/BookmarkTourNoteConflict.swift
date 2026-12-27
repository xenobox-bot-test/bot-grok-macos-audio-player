import Foundation

public enum BookmarkTourNoteConflictResolution: String, Equatable, Sendable {
    case overwriteWithDraft
    case keepCurrentNote
    case combineNotes
}

public struct BookmarkTourNoteConflict: Equatable, Sendable {
    public var sessionID: UUID
    public var bookmarkID: UUID
    public var originalNote: String
    public var currentNote: String
    public var draftNote: String

    public init(sessionID: UUID, bookmarkID: UUID, originalNote: String, currentNote: String, draftNote: String) {
        self.sessionID = sessionID
        self.bookmarkID = bookmarkID
        self.originalNote = originalNote
        self.currentNote = currentNote
        self.draftNote = draftNote
    }

    public var combinedNote: String {
        [currentNote, draftNote]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    public var canCombine: Bool {
        !combinedNote.isEmpty && combinedNote.count <= 1000
    }
}

public extension BookmarkTourRecoveredSession {
    func noteConflict(with bookmark: Bookmark?) -> BookmarkTourNoteConflict? {
        guard let draft = noteDraft, let bookmark, bookmark.id == draft.bookmarkID else { return nil }
        let original: String
        if let saved = draft.originalBookmarkNote {
            original = saved
        } else if let stop = recap.stops.first(where: {
            $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID
        }) {
            original = stop.bookmarkNote
        } else {
            return nil
        }
        let originalNote = Bookmark.normalizedNote(original) ?? ""
        let currentNote = Bookmark.normalizedNote(bookmark.note) ?? ""
        let draftNote = Bookmark.normalizedNote(draft.text) ?? ""
        guard currentNote != originalNote, currentNote != draftNote else { return nil }
        return BookmarkTourNoteConflict(
            sessionID: id,
            bookmarkID: bookmark.id,
            originalNote: originalNote,
            currentNote: currentNote,
            draftNote: draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}
