import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var hiddenTrackIDs: Set<UUID> {
        HiddenTrackLog.ids(hiddenTracks)
    }

    private var presentTrackIDsForHiding: Set<UUID> {
        Set(library.map(\.id) + controller.queue.map(\.id))
    }

    public func isTrackHidden(_ trackID: UUID) -> Bool {
        hiddenTrackIDs.contains(trackID)
    }

    public func hiddenTrackToggleTitle(for trackID: UUID) -> String {
        isTrackHidden(trackID) ? "Unhide Track" : "Hide Track"
    }

    private var knownHiddenTracks: [AudioTrack] {
        let hidden = hiddenTrackIDs
        var seen = Set<UUID>()
        return (library + controller.queue).filter { hidden.contains($0.id) && seen.insert($0.id).inserted }
    }

    public var hiddenTrackCount: Int {
        knownHiddenTracks.count
    }

    public var hiddenTracksSidebarTitle: String {
        hiddenTrackCount == 0 ? "Hidden Tracks" : "Hidden Tracks (\(hiddenTrackCount))"
    }

    private func persistHiddenTracks() {
        libraryStore?.saveHiddenTracks(hiddenTracks)
    }

    func dropHiddenTracksNoLongerPresent() {
        let kept = HiddenTrackLog.keeping(trackIDs: presentTrackIDsForHiding, in: hiddenTracks)
        guard kept != hiddenTracks else { return }
        hiddenTracks = kept
        persistHiddenTracks()
    }

    public func clearHiddenTrackStatus() {
        hiddenTrackStatusText = nil
        touch()
    }

    @discardableResult
    public func selectHiddenTracks() -> Bool {
        isHiddenTracksSelected = true
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        touch()
        return true
    }

    @discardableResult
    public func hideTrack(_ trackID: UUID) -> Bool {
        guard presentTrackIDsForHiding.contains(trackID) else {
            hiddenTrackStatusText = "That track is no longer in the library"
            touch()
            return false
        }
        guard !isTrackHidden(trackID) else { return false }
        hiddenTracks = HiddenTrackLog.hiding([trackID], at: currentDate(), in: hiddenTracks)
        persistHiddenTracks()
        let title = (library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID })?.title ?? "track"
        hiddenTrackStatusText = "Hid \(title)"
        touch()
        return true
    }

    @discardableResult
    public func unhideTrack(_ trackID: UUID) -> Bool {
        guard isTrackHidden(trackID) else { return false }
        hiddenTracks = HiddenTrackLog.unhiding([trackID], in: hiddenTracks)
        persistHiddenTracks()
        let title = (library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID })?.title ?? "track"
        hiddenTrackStatusText = "Unhid \(title)"
        touch()
        return true
    }

    @discardableResult
    public func toggleTrackHidden(_ trackID: UUID) -> Bool {
        isTrackHidden(trackID) ? unhideTrack(trackID) : hideTrack(trackID)
    }

    public var visibleTracksThatCanBeHidden: [AudioTrack] {
        visibleTracks.filter { !isTrackHidden($0.id) }
    }

    public var canHideVisibleTracks: Bool {
        !isHiddenTracksSelected && !visibleTracksThatCanBeHidden.isEmpty
    }

    @discardableResult
    public func hideVisibleTracks() -> Int {
        guard !isHiddenTracksSelected else { return 0 }
        let ids = visibleTracksThatCanBeHidden.map(\.id)
        guard !ids.isEmpty else { return 0 }
        hiddenTracks = HiddenTrackLog.hiding(ids, at: currentDate(), in: hiddenTracks)
        persistHiddenTracks()
        hiddenTrackStatusText = HiddenTrackLog.hiddenStatusText(count: ids.count)
        touch()
        return ids.count
    }

    @discardableResult
    public func hidePlayedTracks() -> Int {
        let hidden = hiddenTrackIDs
        var seen = Set<UUID>()
        let ids = (library + controller.queue)
            .filter { seen.insert($0.id).inserted && !hidden.contains($0.id) && listeningStatus(for: $0.id) == .played }
            .map(\.id)
        guard !ids.isEmpty else {
            hiddenTrackStatusText = "There are no played tracks to hide"
            touch()
            return 0
        }
        hiddenTracks = HiddenTrackLog.hiding(ids, at: currentDate(), in: hiddenTracks)
        persistHiddenTracks()
        hiddenTrackStatusText = ids.count == 1 ? "Hid 1 played track" : "Hid \(ids.count) played tracks"
        touch()
        return ids.count
    }

    public var canHidePlayedTracks: Bool {
        let hidden = hiddenTrackIDs
        return (library + controller.queue).contains { !hidden.contains($0.id) && listeningStatus(for: $0.id) == .played }
    }

    @discardableResult
    public func unhideTracks(_ trackIDs: [UUID]) -> Int {
        let hidden = hiddenTrackIDs
        let ids = Set(trackIDs.filter { hidden.contains($0) })
        guard !ids.isEmpty else { return 0 }
        hiddenTracks = HiddenTrackLog.unhiding(ids, in: hiddenTracks)
        persistHiddenTracks()
        hiddenTrackStatusText = HiddenTrackLog.unhiddenStatusText(count: ids.count)
        touch()
        return ids.count
    }

    @discardableResult
    public func unhideVisibleHiddenTracks() -> Int {
        guard isHiddenTracksSelected else { return 0 }
        return unhideTracks(visibleTracks.map(\.id))
    }

    @discardableResult
    public func unhideAllTracks() -> Int {
        let count = hiddenTrackCount
        guard !hiddenTracks.isEmpty else { return 0 }
        hiddenTracks = []
        persistHiddenTracks()
        hiddenTrackStatusText = HiddenTrackLog.unhiddenStatusText(count: count)
        touch()
        return count
    }

    public func setHiddenTrackSortOrder(_ order: HiddenTrackSortOrder) {
        hiddenTrackSortOrder = order
        touch()
    }

    func hiddenTracksForVisibleList() -> [AudioTrack] {
        let matching = knownHiddenTracks
            .filter { track in
                if !LibrarySection.filter([track], search: searchText).isEmpty { return true }
                if TrackTagLog.matchesSearch(searchText, trackID: track.id, in: trackTags) { return true }
                if CustomTrackNameLog.matchesSearch(searchText, track: track, in: customTrackNames) { return true }
                guard let note = episodeNote(for: track.id) else { return false }
                return note.matches(search: searchText)
            }
            .filter { !showsOnlyTracksWithNotes || hasEpisodeNote(for: $0.id) }
        return HiddenTrackLog.sorted(matching, by: hiddenTrackSortOrder, records: hiddenTracks)
    }

    public func hiddenTrackDateText(for trackID: UUID) -> String? {
        guard let record = hiddenTracks.first(where: { $0.trackID == trackID }) else { return nil }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "Hidden \(formatter.string(from: record.hiddenAt))"
    }

    public var hiddenTracksEmptyText: String {
        if hiddenTrackCount == 0 {
            return "No hidden tracks. Use Hide Track in a track menu to keep a track out of the library lists"
        }
        return "No hidden tracks match the current search"
    }

    public var hiddenTracksSummaryText: String {
        let count = hiddenTrackCount
        let shown = visibleTracks.count
        if shown == count {
            return count == 1 ? "1 hidden track" : "\(count) hidden tracks"
        }
        return "\(shown) of \(count) hidden tracks"
    }
}
