import AppKit
import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var canEditMiniPlayerReview: Bool {
        currentTrack != nil
    }

    public var miniPlayerReviewTitle: String {
        MiniPlayerEpisodeReviewText.title(for: currentTrack?.title)
    }

    public var miniPlayerReviewStars: Int? {
        guard let track = currentTrack else { return nil }
        return trackRating(for: track.id)
    }

    public var miniPlayerReviewRatingText: String {
        MiniPlayerEpisodeReview.ratingText(stars: miniPlayerReviewStars)
    }

    public func isMiniPlayerReviewStarFilled(_ stars: Int) -> Bool {
        guard let current = miniPlayerReviewStars else { return false }
        return stars <= current
    }

    public func miniPlayerReviewStarHelp(_ stars: Int) -> String {
        if MiniPlayerEpisodeReview.clearsRating(tapping: stars, current: miniPlayerReviewStars) {
            return "Clear rating"
        }
        return "Rate \(TrackRatingLog.starsText(stars))"
    }

    public var miniPlayerReviewTags: [String] {
        guard let track = currentTrack else { return [] }
        return trackTags(for: track.id)
    }

    public var miniPlayerReviewTagCountText: String {
        MiniPlayerEpisodeReview.tagCountText(miniPlayerReviewTags.count)
    }

    public var miniPlayerReviewTagDraft: String {
        get {
            guard let track = currentTrack, miniPlayerReviewTagDraftTrackID == track.id else { return "" }
            return miniPlayerReviewStoredTagDraft
        }
        set {
            guard let track = currentTrack else { return }
            miniPlayerReviewTagDraftTrackID = track.id
            miniPlayerReviewStoredTagDraft = newValue
        }
    }

    public var miniPlayerReviewTagSuggestions: [String] {
        guard currentTrack != nil else { return [] }
        return MiniPlayerEpisodeReview.suggestions(
            libraryTags: trackTagSummaries.map(\.name),
            currentTags: miniPlayerReviewTags,
            query: miniPlayerReviewTagDraft
        )
    }

    public var miniPlayerReviewTagProblemText: String? {
        guard currentTrack != nil else { return nil }
        return MiniPlayerEpisodeReview.tagProblem(draft: miniPlayerReviewTagDraft, currentTags: miniPlayerReviewTags)
    }

    public var canAddMiniPlayerReviewTag: Bool {
        guard currentTrack != nil else { return false }
        return MiniPlayerEpisodeReview.canAdd(draft: miniPlayerReviewTagDraft, currentTags: miniPlayerReviewTags)
    }

    public var miniPlayerReviewNoteDraft: String {
        get { miniPlayerShowNotesDraft }
        set { miniPlayerShowNotesDraft = newValue }
    }

    public var miniPlayerReviewHasUnsavedNote: Bool {
        miniPlayerShowNotesHasUnsavedChanges
    }

    public var canSaveMiniPlayerReviewNote: Bool {
        canEditMiniPlayerReview && miniPlayerReviewHasUnsavedNote
    }

    public var canClearMiniPlayerReviewNote: Bool {
        canClearMiniPlayerShowNotes
    }

    public var miniPlayerReviewInsertTimestampTitle: String {
        MiniPlayerEpisodeReviewText.insertTimestampTitle(at: controller.currentTime)
    }

    public var miniPlayerReviewHasNote: Bool {
        guard currentTrack != nil else { return false }
        return !EpisodeNote.normalizedText(miniPlayerReviewNoteDraft).isEmpty
    }

    public var canCopyMiniPlayerReviewSummary: Bool {
        currentTrack != nil
    }

    public var miniPlayerReviewSummaryText: String {
        guard let track = currentTrack else { return "" }
        return MiniPlayerEpisodeReview.summaryLines(
            show: MiniPlayerEpisodeReview.showName(album: track.album, artist: track.artist),
            episode: track.title,
            stars: miniPlayerReviewStars,
            tags: miniPlayerReviewTags,
            note: miniPlayerReviewNoteDraft
        ).joined(separator: "\n")
    }

    public var miniPlayerReviewBadgeText: String {
        guard currentTrack != nil else { return MiniPlayerEpisodeReviewText.idleBadge }
        return MiniPlayerEpisodeReview.badgeText(
            stars: miniPlayerReviewStars,
            tagCount: miniPlayerReviewTags.count,
            hasNote: miniPlayerReviewHasNote
        )
    }

    public var miniPlayerReviewIsHighlighted: Bool {
        guard currentTrack != nil else { return false }
        return MiniPlayerEpisodeReview.isHighlighted(
            stars: miniPlayerReviewStars,
            tagCount: miniPlayerReviewTags.count,
            hasNote: miniPlayerReviewHasNote
        )
    }

    public var miniPlayerReviewButtonHelp: String {
        guard currentTrack != nil else { return MiniPlayerEpisodeReviewText.title }
        return MiniPlayerEpisodeReviewText.buttonHelp(
            stars: miniPlayerReviewStars,
            tagCount: miniPlayerReviewTags.count,
            hasNote: miniPlayerReviewHasNote
        )
    }

    var miniPlayerReviewSignature: String {
        MiniPlayerEpisodeReview.signature(
            trackID: currentTrack?.id,
            stars: miniPlayerReviewStars,
            tags: miniPlayerReviewTags,
            savedNote: miniPlayerShowNotesSavedText
        )
    }

    public var miniPlayerReviewStatusText: String? {
        guard let status = storedMiniPlayerReviewStatus else { return nil }
        guard status.signature == miniPlayerReviewSignature else { return nil }
        return status.text
    }

    func recordMiniPlayerReviewStatus(_ text: String) {
        storedMiniPlayerReviewStatus = (miniPlayerReviewSignature, text)
    }

    public func dismissMiniPlayerReviewStatus() {
        guard storedMiniPlayerReviewStatus != nil else { return }
        storedMiniPlayerReviewStatus = nil
        touch()
    }

    @discardableResult
    public func tapMiniPlayerReviewStar(_ stars: Int) -> Bool {
        defer { touch() }
        guard let track = currentTrack else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.noTrack)
            return false
        }
        guard TrackRatingLog.isValid(stars) else { return false }
        if MiniPlayerEpisodeReview.clearsRating(tapping: stars, current: trackRating(for: track.id)) {
            guard clearTrackRating(for: track.id) else { return false }
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.ratingCleared)
            return true
        }
        guard setTrackRating(stars, for: track.id) else { return false }
        recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.rated(stars))
        return true
    }

    @discardableResult
    public func addMiniPlayerReviewTag() -> Bool {
        defer { touch() }
        guard let track = currentTrack else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.noTrack)
            return false
        }
        let draft = miniPlayerReviewTagDraft
        if let problem = MiniPlayerEpisodeReview.tagProblem(draft: draft, currentTags: trackTags(for: track.id)) {
            recordMiniPlayerReviewStatus(problem)
            return false
        }
        guard let name = TrackTagLog.normalizedName(draft) else {
            recordMiniPlayerReviewStatus("Enter a tag name")
            return false
        }
        guard addTrackTag(name, to: track.id) else {
            recordMiniPlayerReviewStatus(trackTagErrorText ?? "Could not add \(name)")
            return false
        }
        miniPlayerReviewTagDraft = ""
        let stored = trackTags(for: track.id).first { TrackTagLog.key($0) == name.lowercased() } ?? name
        recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.addedTag(stored))
        return true
    }

    @discardableResult
    public func toggleMiniPlayerReviewTag(_ name: String) -> Bool {
        defer { touch() }
        guard let track = currentTrack else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.noTrack)
            return false
        }
        let wasTagged = isTrackTagged(name, trackID: track.id)
        guard toggleTrackTag(name, for: track.id) else {
            if let problem = trackTagErrorText {
                recordMiniPlayerReviewStatus(problem)
            }
            return false
        }
        let display = wasTagged ? name : (trackTags(for: track.id).first { TrackTagLog.key($0) == TrackTagLog.key(name) } ?? name)
        recordMiniPlayerReviewStatus(wasTagged ? MiniPlayerEpisodeReviewText.removedTag(display) : MiniPlayerEpisodeReviewText.addedTag(display))
        return true
    }

    @discardableResult
    public func removeMiniPlayerReviewTag(_ name: String) -> Bool {
        defer { touch() }
        guard let track = currentTrack else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.noTrack)
            return false
        }
        guard removeTrackTag(name, from: track.id) else { return false }
        recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.removedTag(name))
        return true
    }

    @discardableResult
    public func saveMiniPlayerReviewNote() -> Bool {
        defer { touch() }
        syncMiniPlayerShowNotesDraftTrack()
        guard let track = currentTrack else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.noTrack)
            return false
        }
        guard miniPlayerShowNotesHasUnsavedChanges else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.nothingToSave)
            return false
        }
        let draft = miniPlayerShowNotesDraft
        _ = setEpisodeNote(draft, for: track.id)
        miniPlayerShowNotesDraftTrackID = nil
        miniPlayerShowNotesStoredDraft = ""
        if episodeNoteEditorTrackID == track.id {
            episodeNoteDraft = episodeNoteText(for: track.id)
        }
        recordMiniPlayerReviewStatus(EpisodeNote.normalizedText(draft).isEmpty ? MiniPlayerEpisodeReviewText.clearedNote : MiniPlayerEpisodeReviewText.savedNote)
        return true
    }

    @discardableResult
    public func clearMiniPlayerReviewNote() -> Bool {
        defer { touch() }
        syncMiniPlayerShowNotesDraftTrack()
        guard let track = currentTrack else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.noTrack)
            return false
        }
        guard canClearMiniPlayerShowNotes else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.nothingToClear)
            return false
        }
        _ = setEpisodeNote("", for: track.id)
        miniPlayerShowNotesDraftTrackID = nil
        miniPlayerShowNotesStoredDraft = ""
        if episodeNoteEditorTrackID == track.id {
            episodeNoteDraft = ""
        }
        recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.clearedNote)
        return true
    }

    @discardableResult
    public func insertCurrentTimeIntoMiniPlayerReviewNote() -> Bool {
        defer { touch() }
        syncMiniPlayerShowNotesDraftTrack()
        guard currentTrack != nil else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.noTrack)
            return false
        }
        miniPlayerShowNotesDraft = EpisodeNoteTimestamp.appending(controller.currentTime, to: miniPlayerShowNotesDraft)
        recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.insertedTimestamp)
        return true
    }

    public func commitMiniPlayerReviewNoteIfNeeded() {
        syncMiniPlayerShowNotesDraftTrack()
        if miniPlayerShowNotesHasUnsavedChanges {
            _ = saveMiniPlayerReviewNote()
        }
    }

    @discardableResult
    public func copyMiniPlayerReviewSummary(to pasteboard: NSPasteboard = .general) -> Bool {
        defer { touch() }
        guard currentTrack != nil else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.noTrack)
            return false
        }
        pasteboard.clearContents()
        guard pasteboard.setString(miniPlayerReviewSummaryText, forType: .string) else {
            recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.copyFailed)
            return false
        }
        recordMiniPlayerReviewStatus(MiniPlayerEpisodeReviewText.copied)
        return true
    }
}
