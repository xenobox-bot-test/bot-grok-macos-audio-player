import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var knownTracksForListenLater: [AudioTrack] {
        library + controller.queue
    }

    private var presentTrackIDsForListenLater: Set<UUID> {
        Set(knownTracksForListenLater.map(\.id))
    }

    private func knownTrackForListenLater(_ trackID: UUID) -> AudioTrack? {
        library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID }
    }

    public var listenLaterTracks: [AudioTrack] {
        ListenLaterLog.tracks(for: listenLater, known: knownTracksForListenLater)
    }

    public var listenLaterCount: Int {
        listenLaterTracks.count
    }

    public var listenLaterSidebarTitle: String {
        listenLaterCount == 0 ? "Listen Later" : "Listen Later (\(listenLaterCount))"
    }

    public func isInListenLater(_ trackID: UUID) -> Bool {
        ListenLaterLog.contains(trackID, in: listenLater)
    }

    public func listenLaterToggleTitle(for trackID: UUID) -> String {
        isInListenLater(trackID) ? "Remove from Listen Later" : "Add to Listen Later"
    }

    private func persistListenLater() {
        libraryStore?.saveListenLater(listenLater)
    }

    func dropListenLaterTracksNoLongerPresent() {
        let kept = ListenLaterLog.keeping(trackIDs: presentTrackIDsForListenLater, in: listenLater)
        guard kept != listenLater else { return }
        listenLater = kept
        persistListenLater()
    }

    public func clearListenLaterStatus() {
        listenLaterStatusText = nil
        listenLaterErrorText = nil
        touch()
    }

    @discardableResult
    public func selectListenLater() -> Bool {
        isListenLaterSelected = true
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        touch()
        return true
    }

    @discardableResult
    public func addToListenLater(_ trackID: UUID) -> Bool {
        guard presentTrackIDsForListenLater.contains(trackID) else {
            listenLaterErrorText = ListenLaterError.trackMissing.message
            touch()
            return false
        }
        guard !isInListenLater(trackID) else {
            listenLaterErrorText = ListenLaterError.alreadyListed.message
            touch()
            return false
        }
        guard listenLater.count < ListenLaterLog.maximumCount else {
            listenLaterErrorText = ListenLaterError.listFull.message
            touch()
            return false
        }
        listenLater = ListenLaterLog.adding([trackID], at: currentDate(), to: listenLater)
        persistListenLater()
        listenLaterErrorText = nil
        listenLaterStatusText = "Added \(knownTrackForListenLater(trackID)?.title ?? "track") to Listen Later"
        touch()
        return true
    }

    @discardableResult
    public func removeFromListenLater(_ trackID: UUID) -> Bool {
        guard isInListenLater(trackID) else {
            listenLaterErrorText = ListenLaterError.notListed.message
            touch()
            return false
        }
        listenLater = ListenLaterLog.removing([trackID], from: listenLater)
        persistListenLater()
        listenLaterErrorText = nil
        listenLaterStatusText = "Removed \(knownTrackForListenLater(trackID)?.title ?? "track") from Listen Later"
        touch()
        return true
    }

    @discardableResult
    public func toggleListenLater(_ trackID: UUID) -> Bool {
        isInListenLater(trackID) ? removeFromListenLater(trackID) : addToListenLater(trackID)
    }

    public var visibleTracksNotInListenLater: [AudioTrack] {
        visibleTracks.filter { !isInListenLater($0.id) }
    }

    public var canAddVisibleTracksToListenLater: Bool {
        !isListenLaterSelected && !visibleTracksNotInListenLater.isEmpty && listenLater.count < ListenLaterLog.maximumCount
    }

    @discardableResult
    public func addVisibleTracksToListenLater() -> Int {
        guard !isListenLaterSelected else { return 0 }
        let ids = visibleTracksNotInListenLater.map(\.id)
        guard !ids.isEmpty else { return 0 }
        let before = listenLater.count
        listenLater = ListenLaterLog.adding(ids, at: currentDate(), to: listenLater)
        let added = listenLater.count - before
        guard added > 0 else {
            listenLaterErrorText = ListenLaterError.listFull.message
            touch()
            return 0
        }
        persistListenLater()
        listenLaterErrorText = added < ids.count ? ListenLaterError.listFull.message : nil
        listenLaterStatusText = ListenLaterLog.addedStatusText(count: added)
        touch()
        return added
    }

    @discardableResult
    public func removeVisibleTracksFromListenLater() -> Int {
        guard isListenLaterSelected else { return 0 }
        let ids = Set(visibleTracks.map(\.id))
        guard !ids.isEmpty else { return 0 }
        listenLater = ListenLaterLog.removing(ids, from: listenLater)
        persistListenLater()
        listenLaterErrorText = nil
        listenLaterStatusText = ListenLaterLog.removedStatusText(count: ids.count)
        touch()
        return ids.count
    }

    public var playedListenLaterTrackIDs: [UUID] {
        listenLaterTracks.filter { listeningStatus(for: $0.id) == .played }.map(\.id)
    }

    public var canRemovePlayedTracksFromListenLater: Bool {
        !playedListenLaterTrackIDs.isEmpty
    }

    @discardableResult
    public func removePlayedTracksFromListenLater() -> Int {
        let ids = playedListenLaterTrackIDs
        guard !ids.isEmpty else {
            listenLaterStatusText = "There are no played tracks in Listen Later"
            touch()
            return 0
        }
        listenLater = ListenLaterLog.removing(Set(ids), from: listenLater)
        persistListenLater()
        listenLaterErrorText = nil
        listenLaterStatusText = ids.count == 1 ? "Removed 1 played track from Listen Later" : "Removed \(ids.count) played tracks from Listen Later"
        touch()
        return ids.count
    }

    @discardableResult
    public func clearListenLater() -> Int {
        let count = listenLater.count
        guard count > 0 else { return 0 }
        listenLater = []
        persistListenLater()
        listenLaterErrorText = nil
        listenLaterStatusText = "Cleared Listen Later"
        touch()
        return count
    }

    public func canMoveInListenLater(trackID: UUID, _ move: ListenLaterMove) -> Bool {
        ListenLaterLog.canMove(trackID, move, in: listenLater)
    }

    @discardableResult
    public func moveInListenLater(trackID: UUID, _ move: ListenLaterMove) -> Bool {
        guard canMoveInListenLater(trackID: trackID, move) else {
            listenLaterErrorText = ListenLaterError.cannotMove.message
            touch()
            return false
        }
        listenLater = ListenLaterLog.moving(trackID, move, in: listenLater)
        persistListenLater()
        listenLaterErrorText = nil
        touch()
        return true
    }

    public var canReorderListenLaterByDragging: Bool {
        isListenLaterSelected
            && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && listeningStatusFilter == .all
            && !libraryDurationFilter.isActive
            && !libraryRatingFilter.isActive
            && !showsOnlyTracksWithNotes
    }

    public func moveListenLater(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard canReorderListenLaterByDragging else { return }
        let moved = ListenLaterLog.moving(fromOffsets: offsets, toOffset: destination, in: listenLater)
        guard moved != listenLater else { return }
        listenLater = moved
        persistListenLater()
        touch()
    }

    @discardableResult
    public func playListenLater() -> Bool {
        for track in listenLaterTracks where playFromLibrary(trackID: track.id) {
            return true
        }
        listenLaterStatusText = "Listen Later is empty"
        touch()
        return false
    }

    @discardableResult
    public func addListenLaterToQueue() -> Int {
        var added = 0
        for track in listenLaterTracks where !controller.queue.contains(where: { $0.id == track.id }) && controller.enqueue(track) {
            added += 1
        }
        listenLaterStatusText = added == 0 ? "Every Listen Later track is already in Up Next" : (added == 1 ? "Added 1 track to Up Next" : "Added \(added) tracks to Up Next")
        touch()
        return added
    }

    public func listenLaterPositionText(for trackID: UUID) -> String? {
        guard isListenLaterSelected, let index = listenLater.firstIndex(where: { $0.trackID == trackID }) else { return nil }
        return "\(index + 1)"
    }

    public func listenLaterAddedText(for trackID: UUID) -> String? {
        guard let entry = listenLater.first(where: { $0.trackID == trackID }) else { return nil }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "Added \(formatter.string(from: entry.addedAt))"
    }

    func listenLaterForVisibleList() -> [AudioTrack] {
        listenLaterTracks
            .filter { track in
                if !LibrarySection.filter([track], search: searchText).isEmpty { return true }
                if TrackTagLog.matchesSearch(searchText, trackID: track.id, in: trackTags) { return true }
                if CustomTrackNameLog.matchesSearch(searchText, track: track, in: customTrackNames) { return true }
                guard let note = episodeNote(for: track.id) else { return false }
                return note.matches(search: searchText)
            }
            .filter { !showsOnlyTracksWithNotes || hasEpisodeNote(for: $0.id) }
    }

    public var listenLaterEmptyText: String {
        if listenLaterCount == 0 {
            return "Listen Later is empty. Use Add to Listen Later in a track menu to save tracks for later"
        }
        return "No Listen Later tracks match the current search or filters"
    }

    public var listenLaterSummaryText: String {
        let tracks = listenLaterTracks
        let count = tracks.count
        let base = count == 1 ? "1 track" : "\(count) tracks"
        let shown = visibleTracks.count
        let prefix = shown == count ? base : "\(shown) of \(base)"
        guard count > 0 else { return prefix }
        return "\(prefix), \(ListenLaterLog.totalDurationText(tracks))"
    }
}
