import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    private func miniPlayerSavedKnownTracks() -> [UUID: AudioTrack] {
        var known: [UUID: AudioTrack] = [:]
        for track in library + controller.queue where known[track.id] == nil {
            known[track.id] = track
        }
        return known
    }

    private var miniPlayerSavedListenLaterIDs: [UUID] {
        listenLaterTracks.map(\.id)
    }

    private var miniPlayerSavedFavoriteIDs: [UUID] {
        favoriteTracks.map(\.id)
    }

    public var miniPlayerSavedFilters: [MiniPlayerSavedFilter] {
        MiniPlayerSavedFilter.allCases
    }

    public var miniPlayerSavedRows: [MiniPlayerSavedRow] {
        let known = miniPlayerSavedKnownTracks()
        let ids = MiniPlayerSavedEpisodes.orderedTrackIDs(
            filter: miniPlayerSavedFilter,
            listenLaterIDs: miniPlayerSavedListenLaterIDs,
            favoriteIDs: miniPlayerSavedFavoriteIDs
        )
        return ids.compactMap { trackID -> MiniPlayerSavedRow? in
            guard let track = known[trackID] else { return nil }
            let isCurrent = currentTrack?.id == trackID
            let saved = controller.resumeStore?.position(for: trackID)
            return MiniPlayerSavedRow(
                trackID: trackID,
                title: track.title,
                show: MiniPlayerSavedEpisodes.showName(album: track.album, artist: track.artist),
                duration: isCurrent && controller.duration > 0 ? controller.duration : track.duration,
                isFavorite: isFavorite(trackID),
                isListenLater: isInListenLater(trackID),
                isCurrent: isCurrent,
                isPlaying: isCurrent && isPlaying,
                resumePosition: saved.flatMap { $0 > 0 ? $0 : nil }
            )
        }
    }

    public var miniPlayerSavedVisibleRows: [MiniPlayerSavedRow] {
        MiniPlayerSavedEpisodes.visibleRows(miniPlayerSavedRows, query: miniPlayerSavedQuery)
    }

    public var miniPlayerSavedListenLaterCount: Int {
        listenLaterTracks.count
    }

    public var miniPlayerSavedFavoriteCount: Int {
        favoriteTracks.count
    }

    public var miniPlayerSavedCount: Int {
        MiniPlayerSavedEpisodes.savedCount(
            listenLaterIDs: miniPlayerSavedListenLaterIDs,
            favoriteIDs: miniPlayerSavedFavoriteIDs
        )
    }

    public func miniPlayerSavedFilterCount(_ filter: MiniPlayerSavedFilter) -> Int {
        MiniPlayerSavedEpisodes.orderedTrackIDs(
            filter: filter,
            listenLaterIDs: miniPlayerSavedListenLaterIDs,
            favoriteIDs: miniPlayerSavedFavoriteIDs
        ).filter { miniPlayerSavedKnownTracks()[$0] != nil }.count
    }

    public func miniPlayerSavedFilterTitle(_ filter: MiniPlayerSavedFilter) -> String {
        "\(filter.title) (\(miniPlayerSavedFilterCount(filter)))"
    }

    public func isMiniPlayerSavedFilterSelected(_ filter: MiniPlayerSavedFilter) -> Bool {
        miniPlayerSavedFilter == filter
    }

    public var miniPlayerSavedBadgeText: String {
        MiniPlayerSavedEpisodes.badgeText(
            listenLaterCount: miniPlayerSavedListenLaterCount,
            savedCount: miniPlayerSavedCount,
            currentIsFavorite: isCurrentTrackFavorite
        )
    }

    public var miniPlayerSavedIsHighlighted: Bool {
        MiniPlayerSavedEpisodes.isHighlighted(
            savedCount: miniPlayerSavedCount,
            currentIsFavorite: isCurrentTrackFavorite,
            currentIsListenLater: currentTrack.map { isInListenLater($0.id) } ?? false
        )
    }

    public var miniPlayerSavedCurrentIsFavorite: Bool {
        isCurrentTrackFavorite
    }

    public var miniPlayerSavedButtonHelp: String {
        MiniPlayerSavedEpisodesText.buttonHelp(
            listenLaterCount: miniPlayerSavedListenLaterCount,
            favoriteCount: miniPlayerSavedFavoriteCount,
            currentIsFavorite: isCurrentTrackFavorite
        )
    }

    public var miniPlayerSavedSummaryText: String {
        MiniPlayerSavedEpisodes.summaryText(
            filter: miniPlayerSavedFilter,
            total: miniPlayerSavedRows.count,
            visible: miniPlayerSavedVisibleRows.count,
            query: miniPlayerSavedQuery,
            totalDuration: miniPlayerSavedRows.reduce(0) { $0 + max(0, $1.duration) }
        )
    }

    public var miniPlayerSavedCurrentFavoriteTitle: String {
        guard let track = currentTrack else { return "Favorite" }
        return isFavorite(track.id) ? "Remove Favorite" : "Add Favorite"
    }

    public var miniPlayerSavedCurrentListenLaterTitle: String {
        guard let track = currentTrack else { return "Listen Later" }
        return isInListenLater(track.id) ? "Remove from Listen Later" : "Add to Listen Later"
    }

    public var miniPlayerSavedCurrentIsListenLater: Bool {
        guard let track = currentTrack else { return false }
        return isInListenLater(track.id)
    }

    public var canEditMiniPlayerSavedCurrent: Bool {
        currentTrack != nil
    }

    public var miniPlayerSavedCurrentTitle: String {
        guard let track = currentTrack else { return MiniPlayerSavedEpisodesText.noTrack }
        return MiniPlayerSavedEpisodes.displayTitle(
            show: MiniPlayerSavedEpisodes.showName(album: track.album, artist: track.artist),
            title: track.title
        )
    }

    public var canClearMiniPlayerSavedListenLater: Bool {
        !listenLater.isEmpty
    }

    private func miniPlayerSavedListenLaterNeedsQueue(_ track: AudioTrack) -> Bool {
        guard currentTrack?.id != track.id else { return false }
        guard controller.queue.contains(where: { $0.id == track.id }) else { return true }
        return !controller.upcomingTrackIDs().contains(track.id)
    }

    public var canQueueAllMiniPlayerSavedListenLater: Bool {
        listenLaterTracks.contains { miniPlayerSavedListenLaterNeedsQueue($0) }
    }

    public func miniPlayerSavedTitle(_ row: MiniPlayerSavedRow) -> String {
        MiniPlayerSavedEpisodes.displayTitle(show: row.show, title: row.title)
    }

    public func miniPlayerSavedDetailText(_ row: MiniPlayerSavedRow) -> String {
        MiniPlayerSavedEpisodes.detailText(row)
    }

    public func miniPlayerSavedPlayTitle(_ row: MiniPlayerSavedRow) -> String {
        MiniPlayerSavedEpisodes.playTitle(row)
    }

    public func canPlayNextMiniPlayerSavedRow(_ row: MiniPlayerSavedRow) -> Bool {
        !row.isCurrent
    }

    public func miniPlayerSavedRemoveHelp(_ row: MiniPlayerSavedRow) -> String {
        switch miniPlayerSavedFilter {
        case .listenLater: return "Remove \(miniPlayerSavedTitle(row)) from Listen Later"
        case .favorites: return "Remove \(miniPlayerSavedTitle(row)) from Favorites"
        case .allSaved: return "Remove \(miniPlayerSavedTitle(row)) from saved episodes"
        }
    }

    var miniPlayerSavedSignature: String {
        MiniPlayerSavedEpisodes.signature(
            currentTrackID: currentTrack?.id,
            filter: miniPlayerSavedFilter,
            query: miniPlayerSavedQuery,
            listenLaterIDs: listenLater.map(\.trackID),
            favoriteIDs: favoriteTrackIDs
        )
    }

    public var miniPlayerSavedStatusText: String? {
        guard let status = storedMiniPlayerSavedStatus else { return nil }
        guard status.signature == miniPlayerSavedSignature else { return nil }
        return status.text
    }

    func recordMiniPlayerSavedStatus(_ text: String) {
        storedMiniPlayerSavedStatus = (miniPlayerSavedSignature, text)
    }

    public func dismissMiniPlayerSavedStatus() {
        guard storedMiniPlayerSavedStatus != nil else { return }
        storedMiniPlayerSavedStatus = nil
        touch()
    }

    @discardableResult
    public func selectMiniPlayerSavedFilter(_ filter: MiniPlayerSavedFilter) -> Bool {
        defer { touch() }
        guard miniPlayerSavedFilter != filter else { return false }
        miniPlayerSavedFilter = filter
        storedMiniPlayerSavedStatus = nil
        return true
    }

    @discardableResult
    public func toggleMiniPlayerSavedCurrentFavorite() -> Bool {
        defer { touch() }
        guard let track = currentTrack else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.noTrack)
            return false
        }
        let wasFavorite = isFavorite(track.id)
        guard toggleFavorite(trackID: track.id) else { return false }
        recordMiniPlayerSavedStatus(wasFavorite ? MiniPlayerSavedEpisodesText.removedFavorite : MiniPlayerSavedEpisodesText.addedFavorite)
        return true
    }

    @discardableResult
    public func toggleMiniPlayerSavedCurrentListenLater() -> Bool {
        defer { touch() }
        guard let track = currentTrack else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.noTrack)
            return false
        }
        let wasListed = isInListenLater(track.id)
        guard toggleListenLater(track.id) else {
            if let error = listenLaterErrorText {
                recordMiniPlayerSavedStatus(error)
            }
            return false
        }
        recordMiniPlayerSavedStatus(wasListed ? MiniPlayerSavedEpisodesText.removedListenLater : MiniPlayerSavedEpisodesText.addedListenLater)
        return true
    }

    private func miniPlayerSavedRow(for trackID: UUID) -> MiniPlayerSavedRow? {
        miniPlayerSavedRows.first { $0.trackID == trackID }
    }

    @discardableResult
    public func playMiniPlayerSavedTrack(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerSavedRow(for: trackID) else { return false }
        let name = miniPlayerSavedTitle(row)
        if row.isCurrent {
            if isPlaying {
                recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.alreadyPlaying(name))
                return true
            }
            _ = togglePlayPause()
            guard isPlaying else {
                recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.couldNotPlay(name))
                return false
            }
            if let position = row.resumePosition, state != .playing || abs(controller.currentTime - position) > 0.5 {
                if controller.currentTime <= 0 {
                    _ = seek(to: position)
                }
            }
            recordMiniPlayerSavedStatus(controller.currentTime > 0
                ? MiniPlayerSavedEpisodesText.resumed(name, at: controller.currentTime)
                : MiniPlayerSavedEpisodesText.started(name))
            return true
        }
        guard playFromLibrary(trackID: trackID) else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.couldNotPlay(name))
            return false
        }
        if controller.currentTime > 0 {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.resumed(name, at: controller.currentTime))
        } else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.started(name))
        }
        return true
    }

    @discardableResult
    public func playNextMiniPlayerSavedTrack(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerSavedRow(for: trackID) else { return false }
        let name = miniPlayerSavedTitle(row)
        guard !row.isCurrent else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.cannotQueueCurrent(name))
            return false
        }
        guard playNextFromLibrary(trackID: trackID) else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.queuedNext(name))
            return true
        }
        recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.queuedNext(name))
        return true
    }

    @discardableResult
    public func removeMiniPlayerSavedTrack(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerSavedRow(for: trackID) else { return false }
        let name = miniPlayerSavedTitle(row)
        let filter = miniPlayerSavedFilter
        switch filter {
        case .listenLater:
            guard removeFromListenLater(trackID) else { return false }
        case .favorites:
            guard setFavorite(false, trackID: trackID) else { return false }
        case .allSaved:
            var changed = false
            if row.isListenLater, removeFromListenLater(trackID) { changed = true }
            if row.isFavorite, setFavorite(false, trackID: trackID) { changed = true }
            guard changed else { return false }
        }
        recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.removed(name, from: filter))
        return true
    }

    @discardableResult
    public func clearMiniPlayerSavedListenLater() -> Int {
        defer { touch() }
        let removed = clearListenLater()
        guard removed > 0 else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.nothingToClear)
            return 0
        }
        recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.clearedListenLater)
        return removed
    }

    @discardableResult
    public func queueAllMiniPlayerSavedListenLater() -> Int {
        defer { touch() }
        var added = 0
        for track in listenLaterTracks where miniPlayerSavedListenLaterNeedsQueue(track) {
            let queued = controller.queue.contains(where: { $0.id == track.id })
                ? controller.playLast(track)
                : controller.enqueue(track)
            if queued { added += 1 }
        }
        recordMiniPlayerSavedStatus(added > 0
            ? MiniPlayerSavedEpisodesText.queuedAll(added)
            : MiniPlayerSavedEpisodesText.nothingToQueue)
        return added
    }

    public var showsMiniPlayerSavedReorderControls: Bool {
        MiniPlayerSavedEpisodes.showsListenLaterReorder(filter: miniPlayerSavedFilter, query: miniPlayerSavedQuery)
    }

    public func miniPlayerSavedListenLaterPositionText(_ row: MiniPlayerSavedRow) -> String? {
        guard showsMiniPlayerSavedReorderControls else { return nil }
        return MiniPlayerSavedEpisodes.listenLaterPosition(of: row.trackID, in: listenLaterTracks.map(\.id)).map(String.init)
    }

    public func canMoveMiniPlayerSavedListenLaterRow(_ row: MiniPlayerSavedRow, _ move: ListenLaterMove) -> Bool {
        showsMiniPlayerSavedReorderControls && canMoveInListenLater(trackID: row.trackID, move)
    }

    public func miniPlayerSavedMoveHelp(_ row: MiniPlayerSavedRow, _ move: ListenLaterMove) -> String {
        MiniPlayerSavedEpisodes.moveHelp(move, name: miniPlayerSavedTitle(row))
    }

    public func miniPlayerSavedRowFavoriteHelp(_ row: MiniPlayerSavedRow) -> String {
        MiniPlayerSavedEpisodes.favoriteHelp(for: row, name: miniPlayerSavedTitle(row))
    }

    public func miniPlayerSavedRowListenLaterHelp(_ row: MiniPlayerSavedRow) -> String {
        MiniPlayerSavedEpisodes.listenLaterHelp(for: row, name: miniPlayerSavedTitle(row))
    }

    @discardableResult
    public func toggleMiniPlayerSavedRowFavorite(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerSavedRow(for: trackID) else { return false }
        let name = miniPlayerSavedTitle(row)
        guard setFavorite(!row.isFavorite, trackID: trackID) else { return false }
        recordMiniPlayerSavedStatus(row.isFavorite
            ? MiniPlayerSavedEpisodesText.removedFavorite(name)
            : MiniPlayerSavedEpisodesText.addedFavorite(name))
        return true
    }

    @discardableResult
    public func toggleMiniPlayerSavedRowListenLater(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerSavedRow(for: trackID) else { return false }
        let name = miniPlayerSavedTitle(row)
        guard toggleListenLater(trackID) else {
            if let error = listenLaterErrorText {
                recordMiniPlayerSavedStatus(error)
            }
            return false
        }
        recordMiniPlayerSavedStatus(row.isListenLater
            ? MiniPlayerSavedEpisodesText.removedListenLater(name)
            : MiniPlayerSavedEpisodesText.addedListenLater(name))
        return true
    }

    @discardableResult
    public func moveMiniPlayerSavedListenLaterRow(_ trackID: UUID, _ move: ListenLaterMove) -> Bool {
        defer { touch() }
        guard let row = miniPlayerSavedRow(for: trackID) else { return false }
        let name = miniPlayerSavedTitle(row)
        guard row.isListenLater else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.notInListenLater(name))
            return false
        }
        guard miniPlayerSavedFilter == .listenLater else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.reorderOnlyInListenLater)
            return false
        }
        guard showsMiniPlayerSavedReorderControls else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.reorderWhileSearching)
            return false
        }
        guard moveInListenLater(trackID: trackID, move) else {
            recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.cannotMove(name, move))
            return false
        }
        let ids = listenLaterTracks.map(\.id)
        let position = MiniPlayerSavedEpisodes.listenLaterPosition(of: trackID, in: ids) ?? 1
        recordMiniPlayerSavedStatus(MiniPlayerSavedEpisodesText.moved(name, move, to: position, of: ids.count))
        return true
    }
}
