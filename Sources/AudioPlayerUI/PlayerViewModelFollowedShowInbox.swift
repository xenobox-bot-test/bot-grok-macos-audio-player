import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var followedShowInboxEpisodes: [FollowedShowInboxEpisode] {
        let hidden = hiddenTrackIDs
        var seen = Set<UUID>()
        var inputs: [FollowedShowInboxEpisode] = []
        for track in library + controller.queue where seen.insert(track.id).inserted {
            inputs.append(FollowedShowInboxEpisode(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track),
                showName: ShowIdentity.name(for: track),
                duration: track.duration,
                status: listeningStatus(for: track.id),
                libraryIndex: inputs.count,
                isHidden: hidden.contains(track.id)
            ))
        }
        return inputs
    }

    func reconcileFollowedShowInbox(now: Date = Date()) {
        let next = FollowedShowInboxLog.reconciled(
            followedShowInbox,
            followed: followedShows,
            episodes: followedShowInboxEpisodes,
            now: now
        )
        guard next != followedShowInbox else { return }
        followedShowInbox = next
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveFollowedShowInbox(next)
    }

    public var followedShowInboxRows: [FollowedShowInboxRow] {
        FollowedShowInboxLog.rows(state: followedShowInbox, followed: followedShows, episodes: followedShowInboxEpisodes)
    }

    public var visibleFollowedShowInboxRows: [FollowedShowInboxRow] {
        FollowedShowInboxLog.visible(followedShowInboxRows, search: followedShowInboxSearchText, preferences: followedShowInbox.preferences)
    }

    public var followedShowInboxShowFilters: [FollowedShowInboxShowFilter] {
        FollowedShowInboxLog.showFilters(rows: followedShowInboxRows)
    }

    public var followedShowInboxSelectedShowFilter: String? {
        FollowedShowInboxLog.effectiveShowFilter(followedShowInbox.preferences.showFilter, rows: followedShowInboxRows)
    }

    public var followedShowInboxCount: Int {
        followedShowInboxRows.count
    }

    public var followedShowInboxSidebarTitle: String {
        FollowedShowInboxLog.sidebarTitle(count: followedShowInboxCount)
    }

    public var followedShowInboxSummaryText: String {
        let rows = followedShowInboxRows
        let summary = FollowedShowInboxLog.summaryText(rows: rows, followedShowCount: followedShows.count)
        let shown = visibleFollowedShowInboxRows.count
        guard shown != rows.count else { return summary }
        return "Showing \(shown) of \(summary)"
    }

    public var followedShowInboxEmptyText: String {
        if followedShows.isEmpty { return FollowedShowInboxError.noFollowedShows.message }
        if followedShowInboxRows.isEmpty { return "No new episodes. Episodes added to shows you follow appear here" }
        return "No new episodes match the search or show filter"
    }

    public func followedShowInboxNewCount(forShow showKey: String) -> Int {
        followedShowInboxRows.filter { $0.showKey == showKey }.count
    }

    public func followedShowInboxDiscoveredText(for row: FollowedShowInboxRow, now: Date = Date()) -> String {
        FollowedShowInboxLog.discoveredText(for: row, now: now)
    }

    public func presentFollowedShowInbox() {
        reconcileFollowedShowInbox()
        isFollowedShowInboxPresented = true
        followedShowInboxErrorText = nil
        followedShowInboxStatusText = nil
    }

    public func closeFollowedShowInbox() {
        isFollowedShowInboxPresented = false
    }

    public func setFollowedShowInboxSort(_ sort: FollowedShowInboxSort) {
        guard sort != followedShowInbox.preferences.sort else { return }
        followedShowInbox.preferences.sort = sort
        persistFollowedShowInbox()
        touch()
    }

    public func setFollowedShowInboxShowFilter(_ showKey: String?) {
        let value = showKey.flatMap { $0.isEmpty ? nil : $0 }
        guard value != followedShowInbox.preferences.showFilter else { return }
        followedShowInbox.preferences.showFilter = value
        persistFollowedShowInbox()
        touch()
    }

    public var canPlayNextNewFollowedEpisode: Bool {
        !visibleFollowedShowInboxRows.isEmpty
    }

    @discardableResult
    public func playNewFollowedEpisode(trackID: UUID) -> Bool {
        guard let row = followedShowInboxRows.first(where: { $0.trackID == trackID }) else {
            return failFollowedShowInbox(.episodeNotNew)
        }
        guard playFromLibrary(trackID: trackID) else {
            return failFollowedShowInbox(.couldNotPlay)
        }
        followedShowInbox = FollowedShowInboxLog.markingSeen([trackID], in: followedShowInbox)
        persistFollowedShowInbox()
        followedShowInboxErrorText = nil
        followedShowInboxStatusText = "Playing \(row.title)"
        touch()
        return true
    }

    @discardableResult
    public func playNextNewFollowedEpisode() -> Bool {
        guard let row = visibleFollowedShowInboxRows.first else {
            return failFollowedShowInbox(followedShows.isEmpty ? .noFollowedShows : .nothingNew)
        }
        return playNewFollowedEpisode(trackID: row.trackID)
    }

    @discardableResult
    public func markNewFollowedEpisodeSeen(trackID: UUID) -> Bool {
        guard let row = followedShowInboxRows.first(where: { $0.trackID == trackID }) else {
            return failFollowedShowInbox(.episodeNotNew)
        }
        followedShowInbox = FollowedShowInboxLog.markingSeen([trackID], in: followedShowInbox)
        persistFollowedShowInbox()
        followedShowInboxErrorText = nil
        followedShowInboxStatusText = "Marked \(row.title) as seen"
        touch()
        return true
    }

    public var canMarkVisibleNewFollowedEpisodesSeen: Bool {
        !visibleFollowedShowInboxRows.isEmpty
    }

    @discardableResult
    public func markVisibleNewFollowedEpisodesSeen() -> Int {
        let rows = visibleFollowedShowInboxRows
        guard !rows.isEmpty else {
            failFollowedShowInbox(followedShows.isEmpty ? .noFollowedShows : .nothingNew)
            return 0
        }
        followedShowInbox = FollowedShowInboxLog.markingSeen(Set(rows.map(\.trackID)), in: followedShowInbox)
        persistFollowedShowInbox()
        followedShowInboxErrorText = nil
        followedShowInboxStatusText = "Marked \(FollowedShowInboxLog.countText(rows.count)) as seen"
        touch()
        return rows.count
    }

    @discardableResult
    public func markNewFollowedEpisodesSeen(ofShow showKey: String) -> Int {
        let ids = Set(followedShowInboxRows.filter { $0.showKey == showKey }.map(\.trackID))
        guard !ids.isEmpty else {
            failFollowedShowInbox(.nothingNew)
            return 0
        }
        followedShowInbox = FollowedShowInboxLog.markingSeen(ids, in: followedShowInbox)
        persistFollowedShowInbox()
        followedShowInboxErrorText = nil
        followedShowInboxStatusText = "Marked \(FollowedShowInboxLog.countText(ids.count)) as seen"
        touch()
        return ids.count
    }

    public var canAddVisibleNewFollowedEpisodesToQueue: Bool {
        visibleFollowedShowInboxRows.contains { row in !controller.queue.contains { $0.id == row.trackID } }
    }

    @discardableResult
    public func addVisibleNewFollowedEpisodesToQueue() -> Int {
        let rows = visibleFollowedShowInboxRows
        guard !rows.isEmpty else {
            failFollowedShowInbox(followedShows.isEmpty ? .noFollowedShows : .nothingNew)
            return 0
        }
        var added = 0
        for row in rows where !controller.queue.contains(where: { $0.id == row.trackID }) {
            if enqueueFromLibrary(trackID: row.trackID) {
                added += 1
            }
        }
        followedShowInboxErrorText = nil
        followedShowInboxStatusText = added == 0
            ? "These new episodes are already in Up Next"
            : "Added \(FollowedShowInboxLog.countText(added)) to Up Next"
        touch()
        return added
    }

    @discardableResult
    public func addNewFollowedEpisodeToQueue(trackID: UUID) -> Bool {
        guard followedShowInboxRows.contains(where: { $0.trackID == trackID }) else {
            return failFollowedShowInbox(.episodeNotNew)
        }
        guard !controller.queue.contains(where: { $0.id == trackID }) else {
            followedShowInboxErrorText = nil
            followedShowInboxStatusText = "Already in Up Next"
            touch()
            return false
        }
        guard enqueueFromLibrary(trackID: trackID) else {
            return failFollowedShowInbox(.episodeNotNew)
        }
        followedShowInboxErrorText = nil
        followedShowInboxStatusText = "Added to Up Next"
        touch()
        return true
    }

    @discardableResult
    private func failFollowedShowInbox(_ error: FollowedShowInboxError) -> Bool {
        followedShowInboxErrorText = error.message
        followedShowInboxStatusText = nil
        touch()
        return false
    }
}

extension PlayerViewModel {
    func persistFollowedShowInbox() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveFollowedShowInbox(followedShowInbox)
    }
}
