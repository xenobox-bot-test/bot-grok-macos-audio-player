import Foundation

public enum MiniPlayerEpisodeReview {
    public static let suggestionLimit = 8

    public static func showName(album: String?, artist: String?) -> String? {
        for candidate in [album, artist] {
            if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    public static func badgeText(stars: Int?, tagCount: Int, hasNote: Bool) -> String {
        if let stars, TrackRatingLog.isValid(stars) { return "★\(stars)" }
        if tagCount > 0 { return "#\(tagCount)" }
        if hasNote { return "Note" }
        return "Review"
    }

    public static func isHighlighted(stars: Int?, tagCount: Int, hasNote: Bool) -> Bool {
        stars != nil || tagCount > 0 || hasNote
    }

    public static func clearsRating(tapping stars: Int, current: Int?) -> Bool {
        current == stars
    }

    public static func ratingText(stars: Int?) -> String {
        guard let stars, TrackRatingLog.isValid(stars) else { return "Not rated" }
        return "Rated \(TrackRatingLog.starsText(stars))"
    }

    public static func tagCountText(_ count: Int) -> String {
        switch count {
        case 0: return "No tags"
        case 1: return "1 tag"
        default: return "\(count) tags"
        }
    }

    public static func suggestions(libraryTags: [String], currentTags: [String], query: String, limit: Int = suggestionLimit) -> [String] {
        let taken = Set(currentTags.map { TrackTagLog.key($0) })
        let needle = TrackTagLog.key(query)
        var seen = Set<String>()
        var result: [String] = []
        for tag in libraryTags {
            guard let name = TrackTagLog.normalizedName(tag) else { continue }
            let key = name.lowercased()
            guard !taken.contains(key), seen.insert(key).inserted else { continue }
            if !needle.isEmpty, !key.contains(needle) { continue }
            result.append(name)
        }
        return Array(result.prefix(max(limit, 0)))
    }

    public static func tagProblem(draft: String, currentTags: [String]) -> String? {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let name = TrackTagLog.normalizedName(draft) else {
            return "Tag names can be up to \(TrackTagLog.maximumNameLength) characters"
        }
        if currentTags.contains(where: { TrackTagLog.key($0) == name.lowercased() }) {
            return "This episode already has \(name)"
        }
        if currentTags.count >= TrackTagLog.maximumTagsPerTrack {
            return "An episode can have up to \(TrackTagLog.maximumTagsPerTrack) tags"
        }
        return nil
    }

    public static func canAdd(draft: String, currentTags: [String]) -> Bool {
        guard TrackTagLog.normalizedName(draft) != nil else { return false }
        return tagProblem(draft: draft, currentTags: currentTags) == nil
    }

    public static func summaryLines(show: String?, episode: String, stars: Int?, tags: [String], note: String) -> [String] {
        var lines: [String] = []
        lines.append("Show: \(show ?? "Unknown")")
        lines.append("Episode: \(episode)")
        if let stars, TrackRatingLog.isValid(stars) {
            lines.append("Rating: \(TrackRatingLog.starsText(stars))")
        } else {
            lines.append("Rating: Not rated")
        }
        lines.append(tags.isEmpty ? "Tags: None" : "Tags: " + tags.joined(separator: ", "))
        let body = EpisodeNote.normalizedText(note)
        if body.isEmpty {
            lines.append("Note: None")
        } else {
            lines.append("Note:")
            lines.append(body)
        }
        return lines
    }

    public static func signature(trackID: UUID?, stars: Int?, tags: [String], savedNote: String) -> String {
        [
            trackID?.uuidString ?? "none",
            stars.map(String.init) ?? "unrated",
            tags.map { TrackTagLog.key($0) }.joined(separator: ","),
            EpisodeNote.normalizedText(savedNote)
        ].joined(separator: "|")
    }
}

public enum MiniPlayerEpisodeReviewText {
    public static let title = "Notes, Tags and Rating"
    public static let idleBadge = "Review"
    public static let noTrack = "Play an episode to rate it, tag it or write a note"
    public static let saveTitle = "Save Note"
    public static let clearTitle = "Clear Note"
    public static let copyTitle = "Copy Summary"
    public static let addTagTitle = "Add Tag"
    public static let tagPlaceholder = "New tag"
    public static let notePlaceholder = "Write a note about this episode"
    public static let savedNote = "Saved your note for this episode"
    public static let nothingToSave = "Your note is already saved"
    public static let clearedNote = "Cleared your note for this episode"
    public static let nothingToClear = "There is no note to clear"
    public static let insertedTimestamp = "Inserted the current time into your note"
    public static let copied = "Copied the episode summary"
    public static let copyFailed = "Could not copy the episode summary"
    public static let ratingCleared = "Cleared the rating for this episode"

    public static func title(for episode: String?) -> String {
        guard let episode else { return title }
        return "\(title) for \(episode)"
    }

    public static func rated(_ stars: Int) -> String {
        "Rated this episode \(TrackRatingLog.starsText(stars))"
    }

    public static func addedTag(_ name: String) -> String {
        "Added the tag \(name)"
    }

    public static func removedTag(_ name: String) -> String {
        "Removed the tag \(name)"
    }

    public static func insertTimestampTitle(at time: TimeInterval) -> String {
        "Insert \(EpisodeNoteTimestamp.stamp(for: time))"
    }

    public static func buttonHelp(stars: Int?, tagCount: Int, hasNote: Bool) -> String {
        guard isHighlighted(stars: stars, tagCount: tagCount, hasNote: hasNote) else { return title }
        var parts: [String] = []
        if let stars, TrackRatingLog.isValid(stars) { parts.append(TrackRatingLog.starsText(stars)) }
        if tagCount > 0 { parts.append(MiniPlayerEpisodeReview.tagCountText(tagCount)) }
        if hasNote { parts.append("note") }
        return "\(title), \(parts.joined(separator: ", "))"
    }

    private static func isHighlighted(stars: Int?, tagCount: Int, hasNote: Bool) -> Bool {
        MiniPlayerEpisodeReview.isHighlighted(stars: stars, tagCount: tagCount, hasNote: hasNote)
    }
}
