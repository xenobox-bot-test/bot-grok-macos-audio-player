import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public func attachMiniPlayerFlashcardStore(_ store: MiniPlayerJSONFileStore<MiniPlayerFlashcardDeck>) {
        miniPlayerFlashcardStore = store
        miniPlayerFlashcardUndoDeck = nil
        miniPlayerFlashcardRevealedID = nil
        do {
            miniPlayerFlashcardDeck = try store.load() ?? MiniPlayerFlashcardDeck()
            miniPlayerFlashcardLoadFailed = false
            miniPlayerFlashcardErrorText = nil
        } catch {
            miniPlayerFlashcardDeck = MiniPlayerFlashcardDeck()
            miniPlayerFlashcardLoadFailed = true
            miniPlayerFlashcardErrorText = "Could not read saved flashcards: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recoverMiniPlayerFlashcards() -> Bool {
        guard miniPlayerFlashcardLoadFailed, let store = miniPlayerFlashcardStore else { return false }
        do {
            if let loaded = try? store.load() {
                miniPlayerFlashcardDeck = loaded
            } else {
                try store.save(MiniPlayerFlashcardDeck())
                miniPlayerFlashcardDeck = MiniPlayerFlashcardDeck()
            }
            miniPlayerFlashcardLoadFailed = false
            miniPlayerFlashcardErrorText = nil
            miniPlayerFlashcardStatusText = "Flashcards are available again"
            return true
        } catch {
            miniPlayerFlashcardErrorText = "Could not recover flashcards: \(error.localizedDescription)"
            return false
        }
    }

    private func commitMiniPlayerFlashcards(_ deck: MiniPlayerFlashcardDeck, status: String?, undoable: Bool = true) -> Bool {
        guard !miniPlayerFlashcardLoadFailed else {
            miniPlayerFlashcardErrorText = "Recover the saved flashcards before making changes"
            return false
        }
        do {
            try miniPlayerFlashcardStore?.save(deck)
        } catch {
            miniPlayerFlashcardErrorText = "Could not save flashcards: \(error.localizedDescription)"
            return false
        }
        if undoable {
            miniPlayerFlashcardUndoDeck = miniPlayerFlashcardDeck
        } else if var undo = miniPlayerFlashcardUndoDeck {
            undo.scope = deck.scope
            miniPlayerFlashcardUndoDeck = undo
        }
        miniPlayerFlashcardDeck = deck
        miniPlayerFlashcardErrorText = nil
        miniPlayerFlashcardStatusText = status
        return true
    }

    public var miniPlayerScopedFlashcards: [MiniPlayerFlashcard] {
        MiniPlayerFlashcards.scoped(miniPlayerFlashcardDeck, currentTrackID: currentTrack?.id)
    }

    public var miniPlayerVisibleFlashcards: [MiniPlayerFlashcard] {
        MiniPlayerFlashcards.matching(miniPlayerScopedFlashcards, search: miniPlayerFlashcardSearchText)
    }

    public var miniPlayerDueFlashcards: [MiniPlayerFlashcard] {
        MiniPlayerFlashcards.due(miniPlayerScopedFlashcards, now: currentDate())
    }

    public var miniPlayerReviewFlashcard: MiniPlayerFlashcard? {
        let due = miniPlayerDueFlashcards
        if let selected = miniPlayerFlashcardSkippedID, let card = due.first(where: { $0.id == selected }) {
            return card
        }
        return due.first
    }

    public var miniPlayerFlashcardButtonHelp: String {
        let count = MiniPlayerFlashcards.due(miniPlayerFlashcardDeck.cards, now: currentDate()).count
        if count == 0 { return "Flashcards: create and review study cards" }
        return count == 1 ? "Flashcards: 1 card due for review" : "Flashcards: \(count) cards due for review"
    }

    public var canUndoMiniPlayerFlashcardChange: Bool {
        miniPlayerFlashcardUndoDeck != nil && !miniPlayerFlashcardLoadFailed
    }

    public func setMiniPlayerFlashcardScope(_ scope: MiniPlayerFlashcardScope) {
        guard scope != miniPlayerFlashcardDeck.scope else { return }
        var deck = miniPlayerFlashcardDeck
        deck.scope = scope
        if commitMiniPlayerFlashcards(deck, status: nil, undoable: false) {
            miniPlayerFlashcardRevealedID = nil
            miniPlayerFlashcardSkippedID = nil
        }
    }

    @discardableResult
    public func beginMiniPlayerFlashcard(from row: MiniPlayerTranscriptRow? = nil) -> Bool {
        guard let track = currentTrack else {
            miniPlayerFlashcardErrorText = "Choose an episode to make a flashcard from its transcript"
            return false
        }
        let line = row ?? miniPlayerTranscriptCurrentLine
        guard let line else {
            miniPlayerFlashcardErrorText = MiniPlayerTranscriptText.noCurrentLine
            return false
        }
        guard let cue = currentTrackTranscriptCues.first(where: { $0.id == line.cueID }),
              MiniPlayerTranscriptList.singleLine(cue.text) == MiniPlayerTranscriptList.singleLine(line.text) else {
            miniPlayerFlashcardErrorText = "That transcript line is no longer available"
            return false
        }
        do {
            miniPlayerFlashcardDraft = try MiniPlayerFlashcards.draft(from: cue, trackID: track.id, episodeTitle: displayTitle(for: track))
            miniPlayerFlashcardErrorText = nil
            miniPlayerFlashcardStatusText = nil
            return true
        } catch {
            miniPlayerFlashcardErrorText = error.localizedDescription
            return false
        }
    }

    public func beginNewMiniPlayerFlashcard() {
        if let track = currentTrack {
            let time = miniPlayerTranscriptPlaybackTime
            let transcriptTime = TranscriptTimingOffset.transcriptTime(playbackTime: time, offset: currentTranscriptTimingOffset)
            miniPlayerFlashcardDraft = MiniPlayerFlashcardDraft(
                trackID: track.id,
                episodeTitle: displayTitle(for: track),
                position: transcriptTime.isFinite ? max(0, transcriptTime) : 0
            )
        } else {
            miniPlayerFlashcardDraft = MiniPlayerFlashcardDraft()
        }
        if !miniPlayerFlashcardLoadFailed {
            miniPlayerFlashcardErrorText = nil
        }
        miniPlayerFlashcardStatusText = nil
    }

    @discardableResult
    public func editMiniPlayerFlashcard(id: UUID) -> Bool {
        guard let card = miniPlayerFlashcardDeck.cards.first(where: { $0.id == id }) else {
            miniPlayerFlashcardErrorText = MiniPlayerFlashcardError.missingCard.localizedDescription
            return false
        }
        miniPlayerFlashcardDraft = card.draft
        miniPlayerFlashcardErrorText = nil
        miniPlayerFlashcardStatusText = nil
        return true
    }

    public func cancelMiniPlayerFlashcardDraft() {
        miniPlayerFlashcardDraft = nil
        if !miniPlayerFlashcardLoadFailed {
            miniPlayerFlashcardErrorText = nil
        }
    }

    @discardableResult
    public func saveMiniPlayerFlashcardDraft() -> Bool {
        guard let draft = miniPlayerFlashcardDraft else { return false }
        do {
            let deck = try MiniPlayerFlashcards.saving(draft, in: miniPlayerFlashcardDeck, now: currentDate())
            let status = draft.editingID == nil ? "Saved a new flashcard" : "Updated the flashcard"
            guard commitMiniPlayerFlashcards(deck, status: status) else { return false }
            miniPlayerFlashcardDraft = nil
            miniPlayerFlashcardRevealedID = nil
            miniPlayerFlashcardSkippedID = nil
            return true
        } catch {
            miniPlayerFlashcardErrorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func deleteMiniPlayerFlashcard(id: UUID) -> Bool {
        guard miniPlayerFlashcardDeck.cards.contains(where: { $0.id == id }) else {
            miniPlayerFlashcardErrorText = MiniPlayerFlashcardError.missingCard.localizedDescription
            return false
        }
        var deck = miniPlayerFlashcardDeck
        deck.cards.removeAll { $0.id == id }
        guard commitMiniPlayerFlashcards(deck, status: "Deleted the flashcard") else { return false }
        if miniPlayerFlashcardDraft?.editingID == id {
            miniPlayerFlashcardDraft = nil
        }
        if miniPlayerFlashcardRevealedID == id {
            miniPlayerFlashcardRevealedID = nil
        }
        return true
    }

    public func revealMiniPlayerFlashcard(id: UUID) {
        guard miniPlayerReviewFlashcard?.id == id else {
            miniPlayerFlashcardErrorText = MiniPlayerFlashcardError.notDue.localizedDescription
            return
        }
        miniPlayerFlashcardRevealedID = id
        miniPlayerFlashcardErrorText = nil
    }

    @discardableResult
    public func rateMiniPlayerFlashcard(id: UUID, rating: MiniPlayerFlashcardRating) -> Bool {
        guard let index = miniPlayerFlashcardDeck.cards.firstIndex(where: { $0.id == id }) else {
            miniPlayerFlashcardErrorText = MiniPlayerFlashcardError.missingCard.localizedDescription
            return false
        }
        let now = currentDate()
        guard miniPlayerFlashcardDeck.cards[index].dueAt <= now else {
            miniPlayerFlashcardErrorText = MiniPlayerFlashcardError.notDue.localizedDescription
            return false
        }
        guard miniPlayerFlashcardRevealedID == id else {
            miniPlayerFlashcardErrorText = MiniPlayerFlashcardError.answerHidden.localizedDescription
            return false
        }
        var deck = miniPlayerFlashcardDeck
        deck.cards[index] = deck.cards[index].rated(rating, now: now)
        let title = miniPlayerFlashcardDeck.cards[index].ratingTitle(rating, now: now)
        guard commitMiniPlayerFlashcards(deck, status: "Reviewed the flashcard: \(title)") else { return false }
        miniPlayerFlashcardRevealedID = nil
        miniPlayerFlashcardSkippedID = nil
        return true
    }

    public func skipMiniPlayerFlashcard() {
        let due = miniPlayerDueFlashcards
        guard due.count > 1, let card = miniPlayerReviewFlashcard,
              let index = due.firstIndex(where: { $0.id == card.id }) else { return }
        miniPlayerFlashcardSkippedID = due[(index + 1) % due.count].id
        miniPlayerFlashcardRevealedID = nil
    }

    @discardableResult
    public func undoMiniPlayerFlashcardChange() -> Bool {
        guard let previous = miniPlayerFlashcardUndoDeck else { return false }
        do {
            try miniPlayerFlashcardStore?.save(previous)
        } catch {
            miniPlayerFlashcardErrorText = "Could not undo the flashcard change: \(error.localizedDescription)"
            return false
        }
        miniPlayerFlashcardDeck = previous
        miniPlayerFlashcardUndoDeck = nil
        miniPlayerFlashcardRevealedID = nil
        miniPlayerFlashcardSkippedID = nil
        miniPlayerFlashcardErrorText = nil
        miniPlayerFlashcardStatusText = "Undid the last flashcard change"
        return true
    }

    public func canOpenMiniPlayerFlashcardSource(_ card: MiniPlayerFlashcard) -> Bool {
        guard let id = card.trackID, card.position != nil else { return false }
        return library.contains { $0.id == id } || controller.queue.contains { $0.id == id }
    }

    @discardableResult
    public func openMiniPlayerFlashcardSource(id: UUID) -> Bool {
        guard let card = miniPlayerFlashcardDeck.cards.first(where: { $0.id == id }),
              let trackID = card.trackID,
              let position = card.position,
              let track = library.first(where: { $0.id == trackID }) ?? controller.queue.first(where: { $0.id == trackID }) else {
            miniPlayerFlashcardErrorText = "The episode for this flashcard is no longer in the library"
            return false
        }
        if currentTrack?.id != trackID {
            if !controller.queue.contains(where: { $0.id == trackID }) {
                controller.enqueue(track)
            }
            guard selectQueueTrack(id: trackID) else {
                miniPlayerFlashcardErrorText = "Could not open the episode for this flashcard"
                return false
            }
        }
        let offset = TranscriptTimingOffset.offset(for: track.url, in: transcriptTimingOffsetSettings)
        guard seek(to: TranscriptTimingOffset.playbackTime(forCueTime: position, offset: offset)) else {
            miniPlayerFlashcardErrorText = "Could not jump to the flashcard position"
            return false
        }
        miniPlayerFlashcardErrorText = nil
        miniPlayerFlashcardStatusText = "Opened \(displayTitle(for: track)) at \(MiniPlayerTimeText.clock(currentTime))"
        return true
    }

    public func dismissMiniPlayerFlashcardMessage() {
        miniPlayerFlashcardStatusText = nil
        if !miniPlayerFlashcardLoadFailed {
            miniPlayerFlashcardErrorText = nil
        }
    }
}
