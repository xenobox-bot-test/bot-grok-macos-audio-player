import Foundation

public enum BookmarkTourRecreationAction: Equatable, Sendable {
    case createNew
    case combineWithExisting
    case keepExisting
    case replaceExistingNote
}

public struct BookmarkTourRestoredBookmark: Codable, Equatable, Sendable {
    public var originalBookmarkID: UUID
    public var bookmarkID: UUID
    public var originalTitle: String? = nil
    public var restoredTitle: String? = nil

    public init(originalBookmarkID: UUID, bookmarkID: UUID) {
        self.originalBookmarkID = originalBookmarkID
        self.bookmarkID = bookmarkID
    }
}

public struct BookmarkTourBookmarkRecreation: Equatable, Sendable {
    public var sessionID: UUID
    public var draft: BookmarkTourCheckpointNoteDraft
    public var trackID: UUID?
    public var episode: String
    public var time: TimeInterval
    public var originalTitle: String
    public var requiresEpisodeSelection: Bool
    public var existingBookmark: Bookmark?
    public var problem: String?
    public var tourName: String?
    public var tourContainsOriginalStop: Bool

    public init(
        sessionID: UUID,
        draft: BookmarkTourCheckpointNoteDraft,
        trackID: UUID?,
        episode: String,
        time: TimeInterval,
        originalTitle: String,
        requiresEpisodeSelection: Bool,
        existingBookmark: Bookmark?,
        problem: String?,
        tourName: String?,
        tourContainsOriginalStop: Bool
    ) {
        self.sessionID = sessionID
        self.draft = draft
        self.trackID = trackID
        self.episode = episode
        self.time = time
        self.originalTitle = originalTitle
        self.requiresEpisodeSelection = requiresEpisodeSelection
        self.existingBookmark = existingBookmark
        self.problem = problem
        self.tourName = tourName
        self.tourContainsOriginalStop = tourContainsOriginalStop
    }

    public var trimmedDraft: String {
        draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var combinedNote: String {
        let current = existingBookmark?.note ?? ""
        let incoming = Bookmark.normalizedNote(draft.text) ?? ""
        if current.isEmpty { return incoming }
        if incoming.isEmpty || current == incoming { return current }
        return current + " " + incoming
    }

    public var canCombine: Bool {
        existingBookmark != nil && !combinedNote.isEmpty && combinedNote.count <= 1000
    }

    public var location: String {
        "\(episode.isEmpty ? "Episode" : episode) at \(AllBookmarksLog.clock(time))"
    }

    public static func parseTime(_ text: String) -> TimeInterval? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total: TimeInterval = 0
        for (index, part) in parts.enumerated() {
            guard !part.isEmpty,
                  part.allSatisfy({ $0.isASCII && ($0.isNumber || (index == parts.count - 1 && $0 == ".")) }),
                  let number = Double(part), number.isFinite, number >= 0 else { return nil }
            if index > 0 && number >= 60 { return nil }
            total = total * 60 + number
        }
        return total.isFinite && total <= 1_000_000_000 ? total : nil
    }
}

public extension BookmarkTourRecoveredSession {
    mutating func applyRestoredBookmark(from updated: BookmarkTourSessionRecap, tour: BookmarkTour?) {
        let previous = currentStop
        recap = updated
        noteDraft = nil
        guard let restored = updated.restoredBookmark,
              currentStopID == restored.originalBookmarkID,
              let stop = updated.stops.first(where: { $0.id == restored.bookmarkID }) else { return }
        currentStopID = restored.bookmarkID
        if !wasOnBreak, let previous,
           previous.pausedAtTime != nil, stop.pausedAtTime == nil,
           previous.bookmarkTime != stop.bookmarkTime || previous.episode != stop.episode {
            let leadIn = tour?.leadIn ?? updated.leadIn
            audioPosition = max(0, stop.bookmarkTime - Double(leadIn))
            remainingSeconds = Double(
                tour?.autoplaySeconds(for: stop.id)
                    ?? stop.autoplaySeconds
                    ?? updated.autoplay?.defaultSeconds
                    ?? 30
            )
        }
    }
}
