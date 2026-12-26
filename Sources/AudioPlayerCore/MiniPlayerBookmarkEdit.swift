import Foundation

public struct MiniPlayerBookmarkEditSession: Equatable, Sendable {
    public let bookmarkID: UUID
    public let trackID: UUID
    public let time: TimeInterval
    public let originalTitle: String
    public let originalNote: String?
    public var labelDraft: String
    public var noteDraft: String

    public init(
        bookmarkID: UUID,
        trackID: UUID,
        time: TimeInterval,
        originalTitle: String,
        originalNote: String?,
        labelDraft: String,
        noteDraft: String
    ) {
        self.bookmarkID = bookmarkID
        self.trackID = trackID
        self.time = time
        self.originalTitle = originalTitle
        self.originalNote = originalNote
        self.labelDraft = labelDraft
        self.noteDraft = noteDraft
    }

    public init(bookmark: Bookmark) {
        self.init(
            bookmarkID: bookmark.id,
            trackID: bookmark.trackID,
            time: bookmark.time,
            originalTitle: bookmark.title,
            originalNote: bookmark.note,
            labelDraft: bookmark.title,
            noteDraft: bookmark.note ?? ""
        )
    }

    public var resolvedTitle: String {
        Bookmark.normalizedTitle(labelDraft, for: time)
    }

    public var resolvedNote: String? {
        Bookmark.normalizedNote(noteDraft)
    }

    public var hasChanges: Bool {
        resolvedTitle != originalTitle || resolvedNote != originalNote
    }

    public var problem: String? {
        MiniPlayerBookmarkEdit.problem(labelDraft: labelDraft, noteDraft: noteDraft)
    }
}

public enum MiniPlayerBookmarkEdit {
    public static let labelLimit = 80
    public static let noteLimit = 240

    public static func problem(labelDraft: String, noteDraft: String) -> String? {
        if labelDraft.count > labelLimit {
            return MiniPlayerBookmarkText.labelTooLong
        }
        if noteDraft.count > noteLimit {
            return MiniPlayerBookmarkText.noteTooLong
        }
        return nil
    }

    public static func isActive(
        _ session: MiniPlayerBookmarkEditSession?,
        currentTrackID: UUID?,
        bookmarkIDsInCurrentTrack: [UUID]
    ) -> Bool {
        guard let session, let currentTrackID else { return false }
        return session.trackID == currentTrackID && bookmarkIDsInCurrentTrack.contains(session.bookmarkID)
    }
}
