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
        guard let draft = noteDraft else { return nil }
        return draft.conflict(in: recap, with: bookmark)
    }
}

public extension BookmarkTourCheckpointNoteDraft {
    func conflict(in recap: BookmarkTourSessionRecap, with bookmark: Bookmark?) -> BookmarkTourNoteConflict? {
        guard let bookmark, bookmark.id == bookmarkID else { return nil }
        let original: String
        if let saved = originalBookmarkNote {
            original = saved
        } else if let stop = recap.stops.first(where: {
            $0.id == stopID && $0.bookmarkID == bookmarkID
        }) {
            original = stop.bookmarkNote
        } else {
            return nil
        }
        let originalNote = Bookmark.normalizedNote(original) ?? ""
        let currentNote = Bookmark.normalizedNote(bookmark.note) ?? ""
        let draftNote = Bookmark.normalizedNote(text) ?? ""
        guard currentNote != originalNote, currentNote != draftNote else { return nil }
        return BookmarkTourNoteConflict(
            sessionID: recap.id,
            bookmarkID: bookmark.id,
            originalNote: originalNote,
            currentNote: currentNote,
            draftNote: text.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}
