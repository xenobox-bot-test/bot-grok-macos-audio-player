import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var knownTracksForCustomNames: [AudioTrack] {
        library + controller.queue
    }

    private func knownTrackForCustomName(_ trackID: UUID) -> AudioTrack? {
        library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID }
    }

    public func customTrackName(for trackID: UUID) -> CustomTrackName? {
        CustomTrackNameLog.entry(for: trackID, in: customTrackNames)
    }

    public func hasCustomTrackName(for trackID: UUID) -> Bool {
        customTrackName(for: trackID) != nil
    }

    public func displayTitle(for track: AudioTrack) -> String {
        CustomTrackNameLog.displayTitle(for: track, in: customTrackNames)
    }

    public func displayTitle(forTrackID trackID: UUID) -> String? {
        guard let track = knownTrackForCustomName(trackID) else { return nil }
        return displayTitle(for: track)
    }

    public func displayArtist(for track: AudioTrack) -> String {
        CustomTrackNameLog.displayArtist(for: track, in: customTrackNames)
    }

    public var currentTrackDisplayTitle: String {
        guard let track = currentTrack else { return "Nothing playing" }
        return displayTitle(for: track)
    }

    public var currentTrackDisplayArtist: String {
        if let chapter = activeChapter { return chapter.title }
        guard let track = currentTrack else { return "" }
        return displayArtist(for: track)
    }

    public func customTrackNameBadgeText(for trackID: UUID) -> String? {
        hasCustomTrackName(for: trackID) ? "Renamed" : nil
    }

    public func customTrackNameHelp(for trackID: UUID) -> String? {
        guard let track = knownTrackForCustomName(trackID), let entry = customTrackName(for: trackID) else { return nil }
        var parts: [String] = []
        if entry.title != nil { parts.append("original title \(track.title)") }
        if entry.artist != nil { parts.append("original artist \(track.displayArtist)") }
        return "Renamed, " + parts.joined(separator: ", ")
    }

    public func customTrackNameMenuTitle(for trackID: UUID) -> String {
        hasCustomTrackName(for: trackID) ? "Edit Custom Name…" : "Rename…"
    }

    private func persistCustomTrackNames() {
        libraryStore?.saveCustomTrackNames(customTrackNames)
    }

    func dropCustomTrackNamesNoLongerPresent() {
        let present = Set(knownTracksForCustomNames.map(\.id))
        let kept = CustomTrackNameLog.keeping(trackIDs: present, in: customTrackNames)
        guard kept != customTrackNames else { return }
        customTrackNames = kept
        persistCustomTrackNames()
        if let editorID = customTrackNameEditorTrackID, !present.contains(editorID) {
            customTrackNameEditorTrackID = nil
        }
    }

    @discardableResult
    public func presentCustomTrackNameEditor(for trackID: UUID) -> Bool {
        guard let track = knownTrackForCustomName(trackID) else {
            customTrackNameErrorText = CustomTrackNameError.trackMissing.message
            touch()
            return false
        }
        let entry = customTrackName(for: trackID)
        customTrackNameTitleDraft = entry?.title ?? track.title
        customTrackNameArtistDraft = entry?.artist ?? track.artist ?? ""
        customTrackNameErrorText = nil
        customTrackNameEditorTrackID = trackID
        touch()
        return true
    }

    public func dismissCustomTrackNameEditor() {
        customTrackNameEditorTrackID = nil
        customTrackNameTitleDraft = ""
        customTrackNameArtistDraft = ""
        customTrackNameErrorText = nil
        touch()
    }

    public var customTrackNameEditorTrack: AudioTrack? {
        guard let id = customTrackNameEditorTrackID else { return nil }
        return knownTrackForCustomName(id)
    }

    public var customTrackNameDraftProblem: String? {
        CustomTrackNameLog.validationError(title: customTrackNameTitleDraft, artist: customTrackNameArtistDraft)?.message
    }

    public var customTrackNameEditorOriginalText: String? {
        guard let track = customTrackNameEditorTrack else { return nil }
        return "Original: \(track.title), \(track.displayArtist)"
    }

    private func customNameValues(title: String, artist: String, for track: AudioTrack) -> (title: String?, artist: String?) {
        let cleanedTitle = CustomTrackNameLog.cleaned(title)
        let cleanedArtist = CustomTrackNameLog.cleaned(artist)
        let customTitle = cleanedTitle == track.title ? nil : cleanedTitle
        let customArtist = cleanedArtist == track.artist ? nil : cleanedArtist
        return (customTitle, customArtist)
    }

    @discardableResult
    public func saveCustomTrackName(for trackID: UUID, title: String, artist: String) -> Bool {
        guard let track = knownTrackForCustomName(trackID) else {
            customTrackNameErrorText = CustomTrackNameError.trackMissing.message
            touch()
            return false
        }
        if let problem = CustomTrackNameLog.validationError(title: title, artist: artist) {
            customTrackNameErrorText = problem.message
            touch()
            return false
        }
        let values = customNameValues(title: title, artist: artist, for: track)
        let existing = customTrackName(for: trackID)
        if values.title == nil, values.artist == nil {
            guard existing != nil else {
                customTrackNameErrorText = CustomTrackNameError.unchanged.message
                touch()
                return false
            }
            customTrackNames = CustomTrackNameLog.removing(trackIDs: [trackID], from: customTrackNames)
            persistCustomTrackNames()
            customTrackNameErrorText = nil
            customTrackNameStatusText = "Restored the original name of \(track.title)"
            customTrackNameEditorTrackID = nil
            touch()
            return true
        }
        if let existing, existing.title == values.title, existing.artist == values.artist {
            customTrackNameErrorText = CustomTrackNameError.unchanged.message
            touch()
            return false
        }
        customTrackNames = CustomTrackNameLog.setting(trackID: trackID, title: values.title, artist: values.artist, at: currentDate(), in: customTrackNames)
        persistCustomTrackNames()
        customTrackNameErrorText = nil
        customTrackNameStatusText = "Renamed \(track.title) to \(values.title ?? track.title)"
        customTrackNameEditorTrackID = nil
        touch()
        return true
    }

    @discardableResult
    public func saveCustomTrackNameDraft() -> Bool {
        guard let id = customTrackNameEditorTrackID else { return false }
        return saveCustomTrackName(for: id, title: customTrackNameTitleDraft, artist: customTrackNameArtistDraft)
    }

    public func canResetCustomTrackName(for trackID: UUID) -> Bool {
        hasCustomTrackName(for: trackID)
    }

    @discardableResult
    public func resetCustomTrackName(for trackID: UUID) -> Bool {
        guard hasCustomTrackName(for: trackID) else {
            customTrackNameErrorText = CustomTrackNameError.nothingToReset.message
            touch()
            return false
        }
        let original = knownTrackForCustomName(trackID)?.title ?? "track"
        customTrackNames = CustomTrackNameLog.removing(trackIDs: [trackID], from: customTrackNames)
        persistCustomTrackNames()
        customTrackNameErrorText = nil
        customTrackNameStatusText = "Restored the original name of \(original)"
        if customTrackNameEditorTrackID == trackID {
            customTrackNameEditorTrackID = nil
        }
        touch()
        return true
    }

    public var renamedTrackCount: Int {
        renamedTracksKnown.count
    }

    private var renamedTracksKnown: [AudioTrack] {
        let renamed = Set(customTrackNames.map(\.trackID))
        var seen = Set<UUID>()
        return knownTracksForCustomNames.filter { renamed.contains($0.id) && seen.insert($0.id).inserted }
    }

    public var renamedTracksSidebarTitle: String {
        renamedTrackCount == 0 ? "Renamed Tracks" : "Renamed Tracks (\(renamedTrackCount))"
    }

    public var canResetAllCustomTrackNames: Bool {
        !customTrackNames.isEmpty
    }

    @discardableResult
    public func resetAllCustomTrackNames() -> Int {
        let count = customTrackNames.count
        guard count > 0 else { return 0 }
        customTrackNames = []
        persistCustomTrackNames()
        customTrackNameErrorText = nil
        customTrackNameStatusText = count == 1 ? "Restored 1 original name" : "Restored \(count) original names"
        touch()
        return count
    }

    @discardableResult
    public func resetVisibleCustomTrackNames() -> Int {
        guard isRenamedTracksSelected else { return 0 }
        let ids = Set(visibleTracks.map(\.id).filter { hasCustomTrackName(for: $0) })
        guard !ids.isEmpty else { return 0 }
        customTrackNames = CustomTrackNameLog.removing(trackIDs: ids, from: customTrackNames)
        persistCustomTrackNames()
        customTrackNameErrorText = nil
        customTrackNameStatusText = ids.count == 1 ? "Restored 1 original name" : "Restored \(ids.count) original names"
        touch()
        return ids.count
    }

    public func setCustomTrackNameSortOrder(_ order: CustomTrackNameSortOrder) {
        customTrackNameSortOrder = order
        touch()
    }

    public func clearCustomTrackNameStatus() {
        customTrackNameStatusText = nil
        customTrackNameErrorText = nil
        touch()
    }

    @discardableResult
    public func selectRenamedTracks() -> Bool {
        isRenamedTracksSelected = true
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        touch()
        return true
    }

    func renamedTracksForVisibleList() -> [AudioTrack] {
        let matching = renamedTracksKnown
            .filter { track in
                if !LibrarySection.filter([track], search: searchText).isEmpty { return true }
                if TrackTagLog.matchesSearch(searchText, trackID: track.id, in: trackTags) { return true }
                if CustomTrackNameLog.matchesSearch(searchText, track: track, in: customTrackNames) { return true }
                guard let note = episodeNote(for: track.id) else { return false }
                return note.matches(search: searchText)
            }
            .filter { !showsOnlyTracksWithNotes || hasEpisodeNote(for: $0.id) }
            .filter { isRenamedTracksSelected || !isTrackHidden($0.id) }
        return CustomTrackNameLog.sorted(matching, by: customTrackNameSortOrder, names: customTrackNames)
    }

    public func customTrackNameDetailText(for trackID: UUID) -> String? {
        guard let track = knownTrackForCustomName(trackID), let entry = customTrackName(for: trackID) else { return nil }
        var parts: [String] = []
        if entry.title != nil { parts.append("was \(track.title)") }
        if let artist = entry.artist { parts.append("artist \(artist), was \(track.displayArtist)") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    public var renamedTracksEmptyText: String {
        if renamedTrackCount == 0 {
            return "No renamed tracks. Use Rename in a track menu to give a track your own title or artist"
        }
        return "No renamed tracks match the current search or filters"
    }

    public var renamedTracksSummaryText: String {
        let count = renamedTrackCount
        let shown = visibleTracks.count
        if shown == count {
            return count == 1 ? "1 renamed track" : "\(count) renamed tracks"
        }
        return "\(shown) of \(count) renamed tracks"
    }
}
