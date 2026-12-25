import Foundation
import AudioPlayerCore

enum SavedLibrarySearchNameEditorTarget: Identifiable, Equatable {
    case saveCurrent
    case rename(UUID)

    var id: String {
        switch self {
        case .saveCurrent: return "saveCurrent"
        case .rename(let searchID): return "rename-" + searchID.uuidString
        }
    }
}

extension PlayerViewModel {
    public var currentSavedLibrarySearchCriteria: SavedLibrarySearchCriteria {
        SavedLibrarySearchCriteria(
            searchText: searchText,
            section: selectedSection,
            listeningStatusFilter: listeningStatusFilter,
            durationFilter: libraryDurationFilter,
            ratingFilter: libraryRatingFilter,
            showsOnlyTracksWithNotes: showsOnlyTracksWithNotes
        )
    }

    public var canSaveCurrentLibrarySearch: Bool {
        currentSavedLibrarySearchCriteria.hasAnyCondition
    }

    public var suggestedSavedLibrarySearchName: String {
        SavedLibrarySearchCollection.suggestedName(for: currentSavedLibrarySearchCriteria, existing: savedLibrarySearches)
    }

    public func savedLibrarySearch(id: UUID) -> SavedLibrarySearch? {
        savedLibrarySearches.first { $0.id == id }
    }

    public var selectedSavedLibrarySearch: SavedLibrarySearch? {
        guard let selectedSavedLibrarySearchID else { return nil }
        return savedLibrarySearch(id: selectedSavedLibrarySearchID)
    }

    public var isSavedLibrarySearchSelectionActive: Bool {
        selectedSavedLibrarySearch != nil
    }

    public var isSelectedSavedLibrarySearchModified: Bool {
        guard let selected = selectedSavedLibrarySearch else { return false }
        return selected.criteria != currentSavedLibrarySearchCriteria
    }

    func clearSelectedSavedLibrarySearchIfMissing() {
        guard let selectedSavedLibrarySearchID else { return }
        if savedLibrarySearch(id: selectedSavedLibrarySearchID) == nil {
            self.selectedSavedLibrarySearchID = nil
        }
    }

    private func persistSavedLibrarySearches() {
        libraryStore?.saveSavedLibrarySearches(savedLibrarySearches)
    }

    public func clearSavedLibrarySearchError() {
        savedLibrarySearchErrorText = nil
        touch()
    }

    public func clearSavedLibrarySearchStatus() {
        savedLibrarySearchStatusText = nil
        touch()
    }

    public func savedLibrarySearchNameProblem(name: String, renaming searchID: UUID? = nil) -> String? {
        let criteria: SavedLibrarySearchCriteria
        if let searchID {
            guard let search = savedLibrarySearch(id: searchID) else { return SavedLibrarySearchError.notFound.errorDescription }
            criteria = search.criteria
        } else {
            criteria = currentSavedLibrarySearchCriteria
        }
        return SavedLibrarySearchCollection.validationError(
            name: name,
            criteria: criteria,
            existing: savedLibrarySearches,
            excluding: searchID
        )?.errorDescription
    }

    @discardableResult
    public func saveCurrentLibrarySearch(named name: String) -> UUID? {
        let criteria = currentSavedLibrarySearchCriteria
        if let error = SavedLibrarySearchCollection.validationError(name: name, criteria: criteria, existing: savedLibrarySearches) {
            savedLibrarySearchErrorText = error.errorDescription
            savedLibrarySearchStatusText = nil
            touch()
            return nil
        }
        let search = SavedLibrarySearch(name: name, criteria: criteria)
        savedLibrarySearches.append(search)
        savedLibrarySearches = SavedLibrarySearchCollection.normalized(savedLibrarySearches)
        persistSavedLibrarySearches()
        savedLibrarySearchErrorText = nil
        savedLibrarySearchStatusText = "Saved search \(search.name)"
        selectedSavedLibrarySearchID = search.id
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        touch()
        return search.id
    }

    private func applyCriteria(_ criteria: SavedLibrarySearchCriteria) {
        selectedSection = criteria.section
        searchText = criteria.searchText
        listeningStatusFilter = criteria.listeningStatusFilter
        libraryDurationFilter = criteria.durationFilter
        libraryRatingFilter = criteria.ratingFilter
        showsOnlyTracksWithNotes = criteria.showsOnlyTracksWithNotes
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
    }

    @discardableResult
    public func applySavedLibrarySearch(id: UUID) -> Bool {
        guard let search = savedLibrarySearch(id: id) else {
            savedLibrarySearchErrorText = SavedLibrarySearchError.notFound.errorDescription
            touch()
            return false
        }
        applyCriteria(search.criteria)
        selectedSavedLibrarySearchID = id
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        savedLibrarySearchErrorText = nil
        touch()
        return true
    }

    @discardableResult
    public func updateSavedLibrarySearchWithCurrentCriteria(id: UUID) -> Bool {
        guard let index = savedLibrarySearches.firstIndex(where: { $0.id == id }) else {
            savedLibrarySearchErrorText = SavedLibrarySearchError.notFound.errorDescription
            touch()
            return false
        }
        let criteria = currentSavedLibrarySearchCriteria
        guard criteria.hasAnyCondition else {
            savedLibrarySearchErrorText = SavedLibrarySearchError.noConditions.errorDescription
            touch()
            return false
        }
        savedLibrarySearches[index].criteria = criteria
        persistSavedLibrarySearches()
        selectedSavedLibrarySearchID = id
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        savedLibrarySearchErrorText = nil
        savedLibrarySearchStatusText = "Updated \(savedLibrarySearches[index].name) with the current search"
        touch()
        return true
    }

    @discardableResult
    public func renameSavedLibrarySearch(id: UUID, to name: String) -> Bool {
        guard let index = savedLibrarySearches.firstIndex(where: { $0.id == id }) else {
            savedLibrarySearchErrorText = SavedLibrarySearchError.notFound.errorDescription
            touch()
            return false
        }
        if let error = SavedLibrarySearchCollection.validationError(
            name: name,
            criteria: savedLibrarySearches[index].criteria,
            existing: savedLibrarySearches,
            excluding: id
        ) {
            savedLibrarySearchErrorText = error.errorDescription
            touch()
            return false
        }
        let oldName = savedLibrarySearches[index].name
        savedLibrarySearches[index].name = SavedLibrarySearchCollection.normalizedName(name) ?? oldName
        persistSavedLibrarySearches()
        savedLibrarySearchErrorText = nil
        savedLibrarySearchStatusText = "Renamed \(oldName) to \(savedLibrarySearches[index].name)"
        touch()
        return true
    }

    @discardableResult
    public func duplicateSavedLibrarySearch(id: UUID) -> UUID? {
        guard let index = savedLibrarySearches.firstIndex(where: { $0.id == id }) else {
            savedLibrarySearchErrorText = SavedLibrarySearchError.notFound.errorDescription
            touch()
            return nil
        }
        guard savedLibrarySearches.count < SavedLibrarySearchCollection.maximumSavedSearches else {
            savedLibrarySearchErrorText = SavedLibrarySearchError.tooManySavedSearches(SavedLibrarySearchCollection.maximumSavedSearches).errorDescription
            touch()
            return nil
        }
        let source = savedLibrarySearches[index]
        let copy = SavedLibrarySearch(
            name: SavedLibrarySearchCollection.duplicateName(for: source.name, existing: savedLibrarySearches),
            criteria: source.criteria
        )
        savedLibrarySearches.insert(copy, at: index + 1)
        persistSavedLibrarySearches()
        savedLibrarySearchErrorText = nil
        savedLibrarySearchStatusText = "Duplicated \(source.name) as \(copy.name)"
        touch()
        return copy.id
    }

    public func canMoveSavedLibrarySearch(id: UUID, _ direction: UserPlaylistMoveDirection) -> Bool {
        guard let index = savedLibrarySearches.firstIndex(where: { $0.id == id }) else { return false }
        return direction == .up ? index > 0 : index < savedLibrarySearches.count - 1
    }

    @discardableResult
    public func moveSavedLibrarySearch(id: UUID, _ direction: UserPlaylistMoveDirection) -> Bool {
        guard canMoveSavedLibrarySearch(id: id, direction), let index = savedLibrarySearches.firstIndex(where: { $0.id == id }) else { return false }
        let target = direction == .up ? index - 1 : index + 1
        savedLibrarySearches.swapAt(index, target)
        persistSavedLibrarySearches()
        touch()
        return true
    }

    @discardableResult
    public func deleteSavedLibrarySearch(id: UUID) -> Bool {
        guard let index = savedLibrarySearches.firstIndex(where: { $0.id == id }) else {
            savedLibrarySearchErrorText = SavedLibrarySearchError.notFound.errorDescription
            touch()
            return false
        }
        let removed = savedLibrarySearches.remove(at: index)
        persistSavedLibrarySearches()
        if selectedSavedLibrarySearchID == id {
            selectedSavedLibrarySearchID = nil
        }
        savedLibrarySearchErrorText = nil
        savedLibrarySearchStatusText = "Deleted saved search \(removed.name)"
        touch()
        return true
    }

    @discardableResult
    public func deleteAllSavedLibrarySearches() -> Int {
        let count = savedLibrarySearches.count
        guard count > 0 else { return 0 }
        savedLibrarySearches = []
        selectedSavedLibrarySearchID = nil
        persistSavedLibrarySearches()
        savedLibrarySearchStatusText = count == 1 ? "Deleted 1 saved search" : "Deleted \(count) saved searches"
        touch()
        return count
    }

    private func tracksForSavedSearchSection(_ section: LibrarySection) -> [AudioTrack] {
        var seen = Set(library.map(\.id))
        let queueOnly = controller.queue.filter { seen.insert($0.id).inserted }
        let libraryAndQueueOnly = library + queueOnly
        switch section {
        case .recentlyPlayed:
            return recentlyPlayedTracks
        case .unplayed:
            return libraryAndQueueOnly.filter { listeningStatus(for: $0.id) == .unplayed }
        case .inProgress:
            return libraryAndQueueOnly.filter { listeningStatus(for: $0.id) == .inProgress }
        case .failed:
            return libraryAndQueueOnly.filter { isFailedTrack($0.id) }
        default:
            return section.tracks(
                library: library,
                queue: controller.queue,
                search: "",
                favoriteIDs: Set(favoriteTrackIDs)
            )
        }
    }

    private func savedSearchTrackMatchesText(_ track: AudioTrack, search: String) -> Bool {
        if !LibrarySection.filter([track], search: search).isEmpty { return true }
        if TrackTagLog.matchesSearch(search, trackID: track.id, in: trackTags) { return true }
        guard let note = episodeNote(for: track.id) else { return false }
        return note.matches(search: search)
    }

    public func savedLibrarySearchTracks(_ search: SavedLibrarySearch) -> [AudioTrack] {
        let criteria = search.criteria
        return tracksForSavedSearchSection(criteria.section)
            .filter { savedSearchTrackMatchesText($0, search: criteria.searchText) }
            .filter { !criteria.showsOnlyTracksWithNotes || hasEpisodeNote(for: $0.id) }
            .filter { criteria.listeningStatusFilter.includes(listeningStatus(for: $0.id)) }
            .filter { criteria.durationFilter.includes(duration: $0.duration) }
            .filter { criteria.ratingFilter.includes(stars: ratingStars(for: $0.id)) }
    }

    public func savedLibrarySearchTrackCount(_ search: SavedLibrarySearch) -> Int {
        savedLibrarySearchTracks(search).count
    }

    public func savedLibrarySearchSidebarTitle(_ search: SavedLibrarySearch) -> String {
        "\(search.name) (\(savedLibrarySearchTrackCount(search)))"
    }

    @discardableResult
    public func playSavedLibrarySearch(id: UUID) -> Bool {
        guard let search = savedLibrarySearch(id: id) else { return false }
        guard let first = savedLibrarySearchTracks(search).first else {
            savedLibrarySearchStatusText = "No tracks match \(search.name)"
            touch()
            return false
        }
        applySavedLibrarySearch(id: id)
        return playFromLibrary(trackID: first.id)
    }

    @discardableResult
    public func addSavedLibrarySearchToQueue(id: UUID) -> Int {
        guard let search = savedLibrarySearch(id: id) else { return 0 }
        var added = 0
        for track in savedLibrarySearchTracks(search) where controller.enqueue(track) {
            added += 1
        }
        savedLibrarySearchStatusText = added == 1 ? "Added 1 track from \(search.name) to Up Next" : "Added \(added) tracks from \(search.name) to Up Next"
        touch()
        return added
    }

    public var savedLibrarySearchActionBarText: String? {
        guard let search = selectedSavedLibrarySearch else { return nil }
        if isSelectedSavedLibrarySearchModified {
            return "\(search.name): \(search.criteria.summaryText). The current search differs from what is saved"
        }
        return "\(search.name): \(search.criteria.summaryText)"
    }
}
