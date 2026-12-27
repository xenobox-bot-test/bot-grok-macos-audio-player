import Foundation
import AudioPlayerCore

@MainActor
public extension BookmarkTourModel {
    func recreationEpisodes(player: PlayerViewModel) -> [AudioTrack] {
        var seen = Set<UUID>()
        return (player.library + player.controller.queue).filter { seen.insert($0.id).inserted }
    }

    func suggestedRecreationEpisode(
        for recap: BookmarkTourSessionRecap,
        draft: BookmarkTourCheckpointNoteDraft,
        player: PlayerViewModel
    ) -> UUID? {
        guard let stop = recap.stops.first(where: { $0.id == draft.stopID }),
              !stop.episode.isEmpty else { return nil }
        let matches = recreationEpisodes(player: player).filter {
            player.displayTitle(for: $0) == stop.episode
        }
        return matches.count == 1 ? matches[0].id : nil
    }

    func bookmarkRecreation(
        for recap: BookmarkTourSessionRecap,
        draft: BookmarkTourCheckpointNoteDraft,
        player: PlayerViewModel,
        selectedTrackID: UUID? = nil,
        selectedTime: TimeInterval? = nil
    ) -> BookmarkTourBookmarkRecreation? {
        guard player.bookmarkStore.bookmark(id: draft.bookmarkID) == nil,
              let stop = recap.stops.first(where: {
                  $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID
              }) else { return nil }

        var knownTrackID = stop.trackID
        if knownTrackID == nil {
            outer: for session in recaps.allSessions {
                for other in session.stops {
                    let restoredHere = session.restoredBookmark?.originalBookmarkID == stop.bookmarkID
                        && session.restoredBookmark?.bookmarkID == other.bookmarkID
                    if (other.bookmarkID == stop.bookmarkID || restoredHere), let id = other.trackID {
                        knownTrackID = id
                        break outer
                    }
                }
            }
        }

        let requiresSelection = knownTrackID == nil
        let trackID = knownTrackID ?? selectedTrackID
        let time = requiresSelection ? (selectedTime ?? stop.bookmarkTime) : stop.bookmarkTime
        let track = trackID.flatMap { id in
            recreationEpisodes(player: player).first { $0.id == id }
        }
        var problem: String?
        if trackID == nil {
            problem = "Choose the episode where this note should be saved."
        } else if let track {
            if !time.isFinite || time < 0 {
                problem = "Enter a valid time for the new bookmark."
            } else if track.duration > 0 && time >= track.duration {
                problem = "This time is at or beyond the end of \(player.displayTitle(for: track))."
            }
        } else {
            problem = "The original episode is no longer in the library. Add it back to recreate this bookmark, or copy the draft."
        }

        var existing: Bookmark?
        if let track, time.isFinite, time >= 0 {
            existing = player.bookmarkStore.bookmark(for: track.id, at: time)
        }
        let tour = loadFailed ? nil : saved.tour(recap.tourID)
        return BookmarkTourBookmarkRecreation(
            sessionID: recap.id,
            draft: draft,
            trackID: trackID,
            episode: track.map { player.displayTitle(for: $0) } ?? stop.episode,
            time: time,
            originalTitle: stop.title,
            requiresEpisodeSelection: requiresSelection,
            existingBookmark: existing,
            problem: problem,
            tourName: tour?.name,
            tourContainsOriginalStop: tour?.items.contains(where: { $0.id == stop.id }) ?? false
        )
    }

    @discardableResult
    func recreateRecoveredBookmark(
        _ shown: BookmarkTourBookmarkRecreation,
        action: BookmarkTourRecreationAction = .createNew,
        title: String? = nil,
        restoreToTour: Bool = true,
        otherTours: [BookmarkTourLinkCandidate] = [],
        player: PlayerViewModel
    ) -> Bool {
        guard var recovered = recoveredSession, let draft = recovered.noteDraft,
              recovered.id == shown.sessionID else {
            setRecoveredNoteError("There is no recovered note draft to save")
            return false
        }
        setRecoveredNoteError(nil)
        do {
            let stored = try recreationStoredRecap(recovered.id)
            guard stored.recapNoteDraft?.bookmarkID == draft.bookmarkID,
                  stored.recapNoteDraft?.stopID == draft.stopID else {
                throw BookmarkTourError.invalid("This session recap no longer has the same unsaved note")
            }
            let updated = try performBookmarkRecreation(
                shown,
                stored: stored,
                draft: draft,
                action: action,
                title: title,
                restoreToTour: restoreToTour,
                otherTours: otherTours,
                player: player,
                verify: { value in
                    guard value.recapNoteDraft?.bookmarkID == draft.bookmarkID else {
                        throw BookmarkTourError.invalid("This session recap no longer has the same unsaved note")
                    }
                }
            )
            recovered.applyRestoredBookmark(from: updated, tour: saved.tour(updated.tourID))
            setRecoveredSession(recovered)
            autoplay.synchronizeRecapNote(updated, bookmarkID: draft.bookmarkID, resolved: true)
            return true
        } catch {
            setRecoveredNoteError(
                "Could not recreate the bookmark: \(error.localizedDescription). The draft was kept."
            )
            return false
        }
    }
}

@MainActor
extension BookmarkTourModel {
    func recreationStoredRecap(_ id: UUID) throws -> BookmarkTourSessionRecap {
        if recaps.unsaved.contains(where: { $0.id == id }) {
            guard recaps.retrySaving() else {
                throw BookmarkTourError.invalid(recaps.errorText ?? "The session recap could not be saved")
            }
        }
        guard !recaps.loadFailed else {
            throw BookmarkTourError.invalid("Recover saved session recaps first")
        }
        guard let stored = try recaps.persistedSession(id) else {
            throw BookmarkTourError.invalid("This session recap no longer exists")
        }
        return stored
    }

    func performBookmarkRecreation(
        _ shown: BookmarkTourBookmarkRecreation,
        stored: BookmarkTourSessionRecap,
        draft: BookmarkTourCheckpointNoteDraft,
        action: BookmarkTourRecreationAction,
        title: String?,
        restoreToTour: Bool,
        otherTours: [BookmarkTourLinkCandidate] = [],
        player: PlayerViewModel,
        verify: (BookmarkTourSessionRecap) throws -> Void
    ) throws -> BookmarkTourSessionRecap {
        guard player.bookmarkStore.bookmark(id: draft.bookmarkID) == nil else {
            throw BookmarkTourError.invalid("The original bookmark exists again. Save the note to that bookmark")
        }
        guard !autoplay.isActive else {
            throw BookmarkTourError.invalid("Stop the current autoplay before saving this note")
        }
        guard shown.sessionID == stored.id,
              let current = bookmarkRecreation(
                  for: stored,
                  draft: draft,
                  player: player,
                  selectedTrackID: shown.requiresEpisodeSelection ? shown.trackID : nil,
                  selectedTime: shown.requiresEpisodeSelection ? shown.time : nil
              ) else {
            throw BookmarkTourError.invalid("This stop is no longer in the session recap")
        }
        guard current == shown else {
            throw BookmarkTourError.invalid("The episode, bookmark, or draft changed. Review the latest details before saving")
        }
        if let problem = current.problem {
            throw BookmarkTourError.invalid(problem)
        }
        guard let trackID = current.trackID,
              let stop = stored.stops.first(where: { $0.id == draft.stopID }) else {
            throw BookmarkTourError.invalid("Choose the episode where this note should be saved")
        }

        let note: String
        switch action {
        case .createNew:
            guard current.existingBookmark == nil else {
                throw BookmarkTourError.invalid("Another bookmark already exists at this time")
            }
            note = current.trimmedDraft
        case .combineWithExisting:
            guard current.existingBookmark != nil else {
                throw BookmarkTourError.invalid("The bookmark at this time no longer exists")
            }
            guard current.canCombine else {
                throw BookmarkTourError.invalid("Combining these notes would exceed 1,000 characters. Shorten the draft or choose another option")
            }
            note = current.combinedNote
        case .keepExisting:
            guard let existing = current.existingBookmark else {
                throw BookmarkTourError.invalid("The bookmark at this time no longer exists")
            }
            note = existing.note ?? ""
        case .replaceExistingNote:
            guard current.existingBookmark != nil else {
                throw BookmarkTourError.invalid("The bookmark at this time no longer exists")
            }
            note = current.trimmedDraft
        }
        guard action == .keepExisting || note.count <= 1000 else {
            throw BookmarkTourError.invalid("A note can contain up to 1,000 characters. Shorten the draft before saving")
        }

        let bookmark: Bookmark
        if let existing = current.existingBookmark {
            bookmark = Bookmark(
                id: existing.id,
                trackID: existing.trackID,
                title: existing.title,
                time: existing.time,
                note: action == .keepExisting ? existing.note : note
            )
        } else {
            let chosenTitle = (title ?? current.originalTitle).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !chosenTitle.isEmpty else {
                throw BookmarkTourError.invalid("Enter a title for the new bookmark")
            }
            guard chosenTitle.count <= 200 else {
                throw BookmarkTourError.invalid("A bookmark title can contain up to 200 characters")
            }
            bookmark = Bookmark(trackID: trackID, title: chosenTitle, time: current.time, note: note)
        }

        let previousTour = saved.tour(stored.tourID)
        if !otherTours.isEmpty {
            guard !loadFailed else {
                throw BookmarkTourError.invalid("Recover saved bookmark tours before linking other tours")
            }
            var preview = saved
            try preview.linkRestoredBookmark(
                otherTours,
                originalBookmarkID: draft.bookmarkID,
                to: bookmark,
                targetAlreadyExisted: current.existingBookmark != nil,
                excludingTourID: stored.tourID,
                at: now()
            )
        }
        var changedTour = false
        var changedOtherTours: [BookmarkTour] = []
        var savedTourNote: String?
        if restoreToTour {
            guard !loadFailed else {
                throw BookmarkTourError.invalid("Recover saved bookmark tours before restoring this stop")
            }
            guard let previousTour else {
                throw BookmarkTourError.invalid("The original tour no longer exists. Save the bookmark without restoring it to a tour")
            }
            let originalIndex = previousTour.items.firstIndex { $0.id == draft.stopID }
            let targetIndex = previousTour.items.firstIndex { $0.id == bookmark.id }
            var nextItem: BookmarkTourItem
            if let originalIndex {
                nextItem = previousTour.items[originalIndex]
            } else {
                nextItem = BookmarkTourItem(bookmark: bookmark)
                nextItem.status = stop.status
                nextItem.reflection = stop.note
                nextItem.listenAgain = stop.listenAgain ? true : nil
                nextItem.autoplaySeconds = stop.autoplaySeconds
            }
            nextItem.bookmarkID = bookmark.id
            nextItem.savedTitle = bookmark.title
            if action != .keepExisting {
                if originalIndex != nil {
                    if nextItem.reflection == draft.originalTourNote {
                        nextItem.reflection = action == .combineWithExisting ? note : current.trimmedDraft
                    }
                } else {
                    nextItem.reflection = action == .combineWithExisting ? note : current.trimmedDraft
                }
            }

            let replacement = nextItem
            let success = update(stored.tourID, status: "Restored bookmark from session recap") { tour in
                if let targetIndex {
                    var target = tour.items[targetIndex]
                    if action != .keepExisting && target.reflection.isEmpty {
                        target.reflection = replacement.reflection
                    }
                    tour.items[targetIndex] = target
                    if let originalIndex {
                        tour.items.remove(at: originalIndex)
                        if tour.currentBookmarkID == draft.stopID {
                            tour.currentBookmarkID = bookmark.id
                        }
                    }
                } else if let originalIndex {
                    tour.items[originalIndex] = replacement
                    if tour.currentBookmarkID == draft.stopID {
                        tour.currentBookmarkID = bookmark.id
                    }
                } else {
                    var insertion = tour.items.count
                    if let stopIndex = stored.stops.firstIndex(where: { $0.id == stop.id }) {
                        for following in stored.stops.dropFirst(stopIndex + 1) {
                            if let index = tour.items.firstIndex(where: { $0.id == following.id }) {
                                insertion = index
                                break
                            }
                        }
                    }
                    tour.items.insert(replacement, at: insertion)
                    if tour.currentBookmarkID == nil {
                        tour.currentBookmarkID = bookmark.id
                    }
                }
            }
            guard success else {
                throw BookmarkTourError.invalid(errorText ?? "The bookmark tour could not be updated")
            }
            changedTour = saved.tour(stored.tourID) != previousTour
            savedTourNote = saved.tour(stored.tourID)?.items.first(where: { $0.id == bookmark.id })?.reflection
        }

        if !otherTours.isEmpty {
            let before = otherTours.compactMap { saved.tour($0.tourID) }
            let date = now()
            let status = otherTours.count == 1
                ? "Restored bookmark and linked it in 1 other tour"
                : "Restored bookmark and linked it in \(otherTours.count) other tours"
            let success = change(status) { state in
                try state.linkRestoredBookmark(
                    otherTours,
                    originalBookmarkID: draft.bookmarkID,
                    to: bookmark,
                    targetAlreadyExisted: current.existingBookmark != nil,
                    excludingTourID: stored.tourID,
                    at: date
                )
            }
            guard success else {
                let message = errorText ?? "The selected tours could not be updated"
                if changedTour, let previousTour {
                    _ = update(stored.tourID) { tour in
                        tour = previousTour
                    }
                }
                throw BookmarkTourError.invalid(message)
            }
            changedOtherTours = before
        }

        func rollbackTour() {
            var previous: [BookmarkTour] = changedOtherTours
            if changedTour, let previousTour {
                previous.append(previousTour)
            }
            guard !previous.isEmpty else { return }
            if changedOtherTours.isEmpty, let previousTour {
                _ = update(stored.tourID) { tour in
                    tour = previousTour
                }
                return
            }
            _ = change(nil) { state in
                for old in previous {
                    guard let index = state.tours.firstIndex(where: { $0.id == old.id }) else {
                        throw BookmarkTourError.invalid("This bookmark tour no longer exists")
                    }
                    state.tours[index] = old
                }
            }
        }

        let bookmarkSaved: Bool
        if let existing = current.existingBookmark {
            if action == .keepExisting || existing.note == bookmark.note {
                bookmarkSaved = player.bookmarkStore.bookmark(id: existing.id) != nil
            } else {
                bookmarkSaved = player.updateBookmarkNote(id: existing.id, note: bookmark.note) != nil
            }
        } else {
            bookmarkSaved = player.addRecreatedTourBookmark(bookmark)
        }
        guard bookmarkSaved else {
            rollbackTour()
            throw BookmarkTourError.invalid("The bookmark could not be created")
        }

        do {
            return try recaps.updateRecoveredDraftRecap(stored.id) { value in
                try verify(value)
                guard let index = value.stops.firstIndex(where: {
                    $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID
                }) else {
                    throw BookmarkTourError.invalid("This stop is no longer in the session recap")
                }
                let alreadyRecorded = value.stops.contains { $0.bookmarkID == bookmark.id }
                if !alreadyRecorded {
                    let previous = value.stops[index]
                    let relocated = current.requiresEpisodeSelection && (
                        previous.bookmarkTime != bookmark.time || previous.episode != current.episode
                    )
                    value.stops[index].bookmarkID = bookmark.id
                    value.stops[index].title = bookmark.title
                    value.stops[index].episode = current.episode
                    value.stops[index].bookmarkTime = bookmark.time
                    value.stops[index].trackID = bookmark.trackID
                    value.stops[index].bookmarkNote = bookmark.note ?? ""
                    if let savedTourNote {
                        value.stops[index].note = savedTourNote
                    }
                    if relocated {
                        value.stops[index].pausedAtTime = nil
                        value.stops[index].remainingSeconds = nil
                        value.stops[index].playbackStartTime = nil
                    }
                }
                var restored = BookmarkTourRestoredBookmark(
                    originalBookmarkID: draft.bookmarkID,
                    bookmarkID: bookmark.id
                )
                restored.originalTitle = stop.title
                restored.restoredTitle = bookmark.title
                value.restoredBookmark = restored
                value.clearRecapNoteDraft()
            }
        } catch {
            if let existing = current.existingBookmark {
                if player.bookmarkStore.bookmark(id: existing.id)?.note != existing.note {
                    _ = player.updateBookmarkNote(id: existing.id, note: existing.note)
                }
            } else {
                _ = player.removeBookmark(id: bookmark.id)
            }
            rollbackTour()
            throw error
        }
    }
}
