import Foundation
import AudioPlayerCore

public struct BookmarkTourChainPlan: Equatable, Sendable {
    public var resolutions: [BookmarkTourRestorationResolution] = []
    public var tours: [BookmarkTourChainTour] = []
    public var recaps: [BookmarkTourChainRecap] = []

    public var isEmpty: Bool {
        tours.isEmpty && recaps.isEmpty && !resolutions.contains { $0.isAmbiguous }
    }

    public var needsChainRepair: Bool {
        if !recaps.isEmpty { return true }
        if resolutions.contains(where: { $0.isAmbiguous }) { return true }
        return resolutions.contains { resolution in
            resolution.paths.contains { $0.steps > 1 }
        }
    }
}

public struct BookmarkTourChainUndo: Equatable, Sendable {
    public var toursBefore: [BookmarkTour]
    public var toursAfter: [BookmarkTour]
    public var recapsBefore: [BookmarkTourSessionRecap]
    public var recapsAfter: [BookmarkTourSessionRecap]
    var recoveredBefore: BookmarkTourRecoveredSession?
    var recoveredAfter: BookmarkTourRecoveredSession?
}

@MainActor
public extension BookmarkTourModel {
    func restorationGraph() -> BookmarkTourRestorationGraph {
        BookmarkTourRestorationGraph(
            stored: recaps.restorationHistory,
            sessions: recaps.allSessions
        )
    }

    func latestRestoredBookmark(for bookmarkID: UUID, player: PlayerViewModel) -> Bookmark? {
        if let live = player.bookmarkStore.bookmark(id: bookmarkID) { return live }
        guard let resolution = restorationGraph().resolve(bookmarkID, bookmark: {
            player.bookmarkStore.bookmark(id: $0)
        }), let path = resolution.selectedPath([:]) else { return nil }
        return player.bookmarkStore.bookmark(id: path.targetID)
    }

    func restorationChainPlan(
        for recap: BookmarkTourSessionRecap,
        choices: [UUID: UUID] = [:],
        player: PlayerViewModel
    ) -> BookmarkTourChainPlan {
        guard !loadFailed, !recaps.loadFailed else { return BookmarkTourChainPlan() }
        return restorationChainPlan(
            for: recap,
            choices: choices,
            player: player,
            graph: restorationGraph(),
            sessions: recaps.allSessions
        )
    }

    @discardableResult
    func applyRestorationChainPlan(
        _ shown: BookmarkTourChainPlan,
        tours selectedTours: [BookmarkTourChainTour],
        recaps selectedRecaps: [BookmarkTourChainRecap],
        from recap: BookmarkTourSessionRecap,
        choices: [UUID: UUID] = [:],
        player: PlayerViewModel
    ) throws -> BookmarkTourChainUndo {
        guard !selectedTours.isEmpty || !selectedRecaps.isEmpty else {
            throw BookmarkTourError.invalid("Choose at least one tour or session recap to reconnect")
        }
        guard !autoplay.isActive else {
            throw BookmarkTourError.invalid("Stop the current autoplay before reconnecting restored bookmarks")
        }
        guard !loadFailed else {
            throw BookmarkTourError.invalid("Recover saved bookmark tours before reconnecting restored bookmarks")
        }
        if !recaps.unsaved.isEmpty {
            guard recaps.retrySaving() else {
                throw BookmarkTourError.invalid(recaps.errorText ?? "Session recaps could not be saved")
            }
        }
        guard !recaps.loadFailed else {
            throw BookmarkTourError.invalid("Recover saved session recaps first")
        }
        var history = try recaps.readDiskForRecoveredDraft()
        guard let stored = history.sessions.first(where: { $0.id == recap.id }) else {
            throw BookmarkTourError.invalid("This session recap no longer exists")
        }
        let graph = BookmarkTourRestorationGraph(
            stored: history.restorationHistory ?? [],
            sessions: history.sessions
        )
        let current = restorationChainPlan(
            for: stored,
            choices: choices,
            player: player,
            graph: graph,
            sessions: history.sessions
        )
        guard Set(selectedTours.map { $0.id }).count == selectedTours.count,
              Set(selectedRecaps.map { $0.id }).count == selectedRecaps.count else {
            throw BookmarkTourError.invalid("Choose each tour and session recap only once")
        }

        var updatedTours: [BookmarkTour] = []
        for selected in selectedTours {
            guard let latest = current.tours.first(where: { $0.id == selected.id }),
                  selected.representsSameChange(as: latest) else {
                throw BookmarkTourError.invalid(
                    "\(selected.before.name) changed. Review the latest details before reconnecting"
                )
            }
            updatedTours.append(try selected.applied())
        }

        var updatedRecaps: [BookmarkTourSessionRecap] = []
        for selected in selectedRecaps {
            guard let latest = current.recaps.first(where: { $0.id == selected.id }),
                  selected.representsSameChange(as: latest) else {
                throw BookmarkTourError.invalid(
                    "The session recap for \(selected.before.tourName) changed. Review the latest details before reconnecting"
                )
            }
            updatedRecaps.append(try selected.applied())
        }

        let recoveredBefore = recoveredSession
        var recoveredAfter = recoveredSession
        if var recovered = recoveredSession,
           let index = selectedRecaps.firstIndex(where: { $0.id == recovered.id }) {
            let selected = selectedRecaps[index]
            let updated = updatedRecaps[index]
            if let draft = recovered.noteDraft, draft != selected.before.recapNoteDraft {
                throw BookmarkTourError.invalid(
                    "The recovery banner has an unsaved note. Save or keep that draft in the session recap before reconnecting"
                )
            }
            for group in selected.groups {
                let sources = Set(group.paths.map { $0.originalID })
                if sources.contains(recovered.currentStopID) {
                    let target = group.destination.bookmark
                    let previous = selected.before.stops.first { $0.id == recovered.currentStopID }
                    recovered.currentStopID = target.id
                    if let previous, !recovered.wasOnBreak {
                        let relocated = previous.bookmarkTime != target.time
                            || (previous.trackID != nil && previous.trackID != target.trackID)
                            || (previous.trackID == nil && !previous.episode.isEmpty
                                && previous.episode != group.destination.episode)
                        if relocated {
                            recovered.audioPosition = max(0, target.time - Double(updated.leadIn))
                            recovered.remainingSeconds = Double(
                                updated.stops.first(where: { $0.id == target.id })?.autoplaySeconds
                                    ?? updated.autoplay?.defaultSeconds ?? 30
                            )
                        }
                    }
                }
            }
            if recovered.noteDraft != nil {
                recovered.noteDraft = updated.recapNoteDraft
            }
            recovered.recap = updated
            recoveredAfter = recovered
        }

        let toursBefore = selectedTours.map { $0.before }
        let date = now()
        if !updatedTours.isEmpty {
            let success = change("Reconnected tours to the latest restored bookmarks") { state in
                for tour in updatedTours {
                    try state.update(tour.id, at: date) { value in
                        value = tour
                    }
                }
            }
            guard success else {
                throw BookmarkTourError.invalid(errorText ?? "The selected tours could not be updated")
            }
        }

        if !updatedRecaps.isEmpty {
            do {
                for updated in updatedRecaps {
                    guard let index = history.sessions.firstIndex(where: { $0.id == updated.id }) else {
                        throw BookmarkTourError.invalid("This session recap no longer exists")
                    }
                    history.sessions[index] = updated
                }
                try recaps.writeRecoveredDraftHistory(history)
            } catch {
                if !toursBefore.isEmpty {
                    let rolledBack = change(nil) { state in
                        for previous in toursBefore {
                            guard let index = state.tours.firstIndex(where: { $0.id == previous.id }) else {
                                throw BookmarkTourError.invalid("This bookmark tour no longer exists")
                            }
                            state.tours[index] = previous
                        }
                    }
                    if !rolledBack {
                        throw BookmarkTourError.invalid(
                            "Session recaps could not be saved, and the tours could not be restored: \(errorText ?? error.localizedDescription)"
                        )
                    }
                }
                throw error
            }
        }

        setRecoveredSession(recoveredAfter)
        for index in selectedRecaps.indices {
            let previous = selectedRecaps[index].before
            let updated = updatedRecaps[index]
            autoplay.synchronizeRecapNote(
                updated,
                bookmarkID: previous.recapNoteDraft?.bookmarkID ?? UUID(),
                resolved: false
            )
        }

        return BookmarkTourChainUndo(
            toursBefore: toursBefore,
            toursAfter: updatedTours.compactMap { saved.tour($0.id) },
            recapsBefore: selectedRecaps.map { $0.before },
            recapsAfter: updatedRecaps,
            recoveredBefore: recoveredBefore,
            recoveredAfter: recoveredAfter
        )
    }

    func canUndoRestorationChains(_ undo: BookmarkTourChainUndo) -> Bool {
        guard !loadFailed, !recaps.loadFailed, !autoplay.isActive,
              !undo.toursAfter.isEmpty || !undo.recapsAfter.isEmpty else { return false }
        guard undo.toursAfter.allSatisfy({ saved.tour($0.id) == $0 }) else { return false }
        guard undo.recapsAfter.allSatisfy({ after in
            recaps.allSessions.first(where: { $0.id == after.id }) == after
        }) else { return false }
        if undo.recoveredBefore != undo.recoveredAfter {
            return recoveredSession == undo.recoveredAfter
        }
        return true
    }

    func undoRestorationChains(_ undo: BookmarkTourChainUndo) throws {
        guard canUndoRestorationChains(undo) else {
            throw BookmarkTourError.invalid(
                "These tours or session recaps changed, or autoplay is running, so reconnecting cannot be undone"
            )
        }
        var history = try recaps.readDiskForRecoveredDraft()
        for index in undo.recapsAfter.indices {
            let after = undo.recapsAfter[index]
            guard let diskIndex = history.sessions.firstIndex(where: { $0.id == after.id }),
                  history.sessions[diskIndex] == after else {
                throw BookmarkTourError.invalid("A session recap changed, so reconnecting cannot be undone")
            }
            history.sessions[diskIndex] = undo.recapsBefore[index]
        }

        if !undo.toursBefore.isEmpty {
            let success = change("Undid reconnecting restored bookmarks") { state in
                for previous in undo.toursBefore {
                    guard let index = state.tours.firstIndex(where: { $0.id == previous.id }) else {
                        throw BookmarkTourError.invalid("This bookmark tour no longer exists")
                    }
                    state.tours[index] = previous
                }
            }
            guard success else {
                throw BookmarkTourError.invalid(errorText ?? "Reconnecting could not be undone")
            }
        }

        if !undo.recapsBefore.isEmpty {
            do {
                try recaps.writeRecoveredDraftHistory(history)
            } catch {
                if !undo.toursAfter.isEmpty {
                    let rolledBack = change(nil) { state in
                        for after in undo.toursAfter {
                            guard let index = state.tours.firstIndex(where: { $0.id == after.id }) else {
                                throw BookmarkTourError.invalid("This bookmark tour no longer exists")
                            }
                            state.tours[index] = after
                        }
                    }
                    if !rolledBack {
                        throw BookmarkTourError.invalid(
                            "Reconnecting could not be undone, and the tours could not be restored: \(errorText ?? error.localizedDescription)"
                        )
                    }
                }
                throw error
            }
        }
        if undo.recoveredBefore != undo.recoveredAfter {
            setRecoveredSession(undo.recoveredBefore)
        }
        for recap in undo.recapsBefore {
            autoplay.synchronizeRecapNote(
                recap,
                bookmarkID: recap.recapNoteDraft?.bookmarkID ?? UUID(),
                resolved: false
            )
        }
    }
}

@MainActor
extension BookmarkTourModel {
    func restorationChainPlan(
        for recap: BookmarkTourSessionRecap,
        choices: [UUID: UUID],
        player: PlayerViewModel,
        graph: BookmarkTourRestorationGraph,
        sessions: [BookmarkTourSessionRecap]
    ) -> BookmarkTourChainPlan {
        var seeds = recap.stops.map { $0.bookmarkID }
        if let restored = recap.restoredBookmark {
            seeds.append(restored.originalBookmarkID)
            seeds.append(restored.bookmarkID)
        }
        if let tour = saved.tour(recap.tourID) {
            seeds.append(contentsOf: tour.items.map { $0.bookmarkID })
        }
        let related = graph.relatedBookmarks(to: seeds)
        var referenced: [UUID] = []
        var seen = Set<UUID>()
        func include(_ id: UUID) {
            if related.contains(id), seen.insert(id).inserted {
                referenced.append(id)
            }
        }
        for id in seeds { include(id) }
        for tour in saved.tours {
            for item in tour.items { include(item.bookmarkID) }
        }
        for session in sessions {
            for stop in session.stops { include(stop.bookmarkID) }
        }

        var plan = BookmarkTourChainPlan()
        var destinations: [UUID: BookmarkTourChainDestination] = [:]
        for id in referenced {
            guard var resolution = graph.resolve(id, bookmark: {
                player.bookmarkStore.bookmark(id: $0)
            }) else { continue }
            var available: [BookmarkTourRestorationPath] = []
            var unavailable: String?
            for path in resolution.paths {
                guard let bookmark = player.bookmarkStore.bookmark(id: path.targetID) else { continue }
                if let problem = recapPlaybackProblem(bookmark.id, player: player) {
                    unavailable = "\(bookmark.title): \(problem)"
                } else {
                    available.append(path)
                }
            }
            if available.isEmpty && resolution.problem == nil {
                resolution.problem = unavailable ?? "The restored bookmark is unavailable"
            }
            resolution.paths = available
            plan.resolutions.append(resolution)
            if let path = resolution.selectedPath(choices),
               let bookmark = player.bookmarkStore.bookmark(id: path.targetID),
               let track = recreationEpisodes(player: player).first(where: { $0.id == bookmark.trackID }) {
                destinations[id] = BookmarkTourChainDestination(
                    path: path,
                    bookmark: bookmark,
                    episode: player.displayTitle(for: track)
                )
            }
        }
        plan.tours = saved.tours.compactMap {
            BookmarkTourChainTour.make(tour: $0, destinations: destinations)
        }
        plan.recaps = sessions.compactMap {
            BookmarkTourChainRecap.make(recap: $0, destinations: destinations)
        }
        return plan
    }
}
