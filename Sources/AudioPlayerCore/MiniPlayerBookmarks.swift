import Foundation

public struct MiniPlayerBookmarkRow: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let time: TimeInterval
    public let timeText: String
    public let note: String?
    public let isAtPlayhead: Bool
    public let isAhead: Bool

    public init(
        id: UUID,
        title: String,
        time: TimeInterval,
        timeText: String,
        note: String?,
        isAtPlayhead: Bool,
        isAhead: Bool
    ) {
        self.id = id
        self.title = title
        self.time = time
        self.timeText = timeText
        self.note = note
        self.isAtPlayhead = isAtPlayhead
        self.isAhead = isAhead
    }
}

public enum MiniPlayerBookmarkText {
    public static let buttonTitle = "Bookmarks"
    public static let addTitle = "Bookmark This Moment"
    public static let labelPlaceholder = "Label (optional)"
    public static let notePlaceholder = "Note (optional)"
    public static let noTrack = "Play a track to bookmark moments in the Mini Player"
    public static let noBookmarks = "No bookmarks in this track yet"
    public static let needsTrackToAdd = "Play a track before bookmarking from the Mini Player"
    public static let needsTrackToJump = "Play a track before jumping to a bookmark from the Mini Player"
    public static let alreadyBookmarked = "This moment is already bookmarked"
    public static let missingBookmark = "That bookmark is not in this track"
    public static let jumpFailed = "Could not jump to that bookmark"
    public static let removeFailed = "Could not remove that bookmark"
    public static let playheadTolerance: TimeInterval = 1
    public static let editTitle = "Edit Bookmark"
    public static let saveTitle = "Save"
    public static let cancelTitle = "Cancel"
    public static let editLabelPlaceholder = "Label"
    public static let nothingToEdit = "That bookmark is not in this track"
    public static let needsTrackToEdit = "Play a track before editing a bookmark from the Mini Player"
    public static let editSaveFailed = "Could not save that bookmark"
    public static let labelTooLong = "Label can be up to \(MiniPlayerBookmarkEdit.labelLimit) characters"
    public static let noteTooLong = "Note can be up to \(MiniPlayerBookmarkEdit.noteLimit) characters"

    public static func addedStatus(title: String, timeText: String) -> String {
        "Bookmarked \(title) at \(timeText) from the Mini Player"
    }

    public static func updatedStatus(title: String) -> String {
        "Updated \(title) at this moment from the Mini Player"
    }

    public static func jumpedStatus(title: String, timeText: String) -> String {
        "Jumped to \(title) at \(timeText) from the Mini Player"
    }

    public static func removedStatus(title: String) -> String {
        "Removed \(title) from the Mini Player"
    }

    public static func countText(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 bookmark" : "\(count) bookmarks"
    }

    public static func addHelp(timeText: String, hasTrack: Bool) -> String {
        guard hasTrack else { return needsTrackToAdd }
        return "Bookmark this moment at \(timeText)"
    }

    public static func buttonHelp(count: Int, hasTrack: Bool) -> String {
        guard hasTrack else { return buttonTitle }
        guard count > 0 else { return "\(buttonTitle), none in this track" }
        return count == 1 ? "\(buttonTitle), 1 in this track" : "\(buttonTitle), \(count) in this track"
    }

    public static func savedStatus(title: String, timeText: String) -> String {
        "Saved \(title) at \(timeText) from the Mini Player"
    }

    public static func unchangedStatus(title: String) -> String {
        "No changes to \(title)"
    }

    public static func editHelp(title: String) -> String {
        "Edit \(title)"
    }

    public static func removeHelp(title: String) -> String {
        "Remove \(title)"
    }

    public static func jumpHelp(title: String, timeText: String) -> String {
        "Jump to \(title) at \(timeText)"
    }
}

public enum MiniPlayerBookmarkList {
    public static func orderedBookmarks(_ bookmarks: [Bookmark], trackID: UUID) -> [Bookmark] {
        bookmarks
            .filter { $0.trackID == trackID }
            .sorted { lhs, rhs in
                if lhs.time != rhs.time { return lhs.time < rhs.time }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public static func rows(
        bookmarks: [Bookmark],
        trackID: UUID?,
        position: TimeInterval
    ) -> [MiniPlayerBookmarkRow] {
        guard let trackID else { return [] }
        let playhead = position.isFinite ? max(0, position) : 0
        return orderedBookmarks(bookmarks, trackID: trackID).map { bookmark in
            let distance = bookmark.time - playhead
            return MiniPlayerBookmarkRow(
                id: bookmark.id,
                title: bookmark.title,
                time: bookmark.time,
                timeText: MiniPlayerTimeText.clock(bookmark.time),
                note: bookmark.note,
                isAtPlayhead: abs(distance) <= MiniPlayerBookmarkText.playheadTolerance,
                isAhead: distance > MiniPlayerBookmarkText.playheadTolerance
            )
        }
    }

    public static func enteredText(_ text: String) -> String? {
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }
}
