import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var followedShowEpisodeInputs: [FollowedShowEpisodeInput] {
        let hidden = hiddenTrackIDs
        var lastPlayed: [UUID: Date] = [:]
        for entry in listeningHistory where lastPlayed[entry.trackID] == nil {
            lastPlayed[entry.trackID] = entry.lastPlayedAt
        }
        var seen = Set<UUID>()
        var inputs: [FollowedShowEpisodeInput] = []
        for track in library + controller.queue where seen.insert(track.id).inserted {
            guard !hidden.contains(track.id) else { continue }
            inputs.append(FollowedShowEpisodeInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track),
                showName: ShowIdentity.name(for: track),
                duration: track.duration,
                status: listeningStatus(for: track.id),
                resumePosition: controller.resumeStore?.position(for: track.id) ?? 0,
                libraryIndex: inputs.count,
                lastPlayedAt: lastPlayed[track.id]
            ))
        }
        return inputs
    }

    public var followedShowRows: [FollowedShowRow] {
        FollowedShowLog.rows(followed: followedShows, episodes: followedShowEpisodeInputs)
    }

    public var visibleFollowedShowRows: [FollowedShowRow] {
        FollowedShowLog.visible(followedShowRows, search: followedShowsSearchText, preferences: followedShowsPreferences)
    }

    public var followedShowCandidates: [FollowedShowCandidate] {
        FollowedShowLog.matching(
            search: followedShowsSearchText,
            in: FollowedShowLog.candidates(followed: followedShows, episodes: followedShowEpisodeInputs)
        )
    }

    public var followedShowsSummaryText: String {
        let rows = followedShowRows
        let shown = visibleFollowedShowRows.count
        let summary = FollowedShowLog.summaryText(rows: rows)
        guard shown != rows.count else { return summary }
        return "Showing \(shown) of \(summary)"
    }

    public var followedShowsEmptyText: String {
        if followedShows.isEmpty {
            return "No followed shows yet. Follow a show from the list below or from a track in the library"
        }
        if followedShowsPreferences.showsOnlyWithUnfinished, followedShowRows.allSatisfy({ $0.unfinishedCount == 0 }) {
            return "You are caught up on every followed show"
        }
        return "No followed shows match the search"
    }

    public var followedShowsButtonTitle: String {
        FollowedShowLog.sidebarTitle(count: followedShows.count)
    }

    public var followedShowsSidebarRows: [FollowedShowRow] {
        FollowedShowLog.sorted(followedShowRows, by: followedShowsPreferences.sort)
    }

    public func presentFollowedShows() {
        isFollowedShowsPresented = true
        followedShowErrorText = nil
        followedShowStatusText = nil
    }

    public func closeFollowedShows() {
        isFollowedShowsPresented = false
    }

    public func isShowFollowed(showKey: String) -> Bool {
        FollowedShowLog.isFollowed(showKey, in: followedShows)
    }

    public func showKey(forTrackID trackID: UUID) -> String? {
        followedShowTrack(trackID).flatMap { ShowIdentity.key(for: $0) }
    }

    public func followShowToggleTitle(forTrackID trackID: UUID) -> String? {
        guard let track = followedShowTrack(trackID), let key = ShowIdentity.key(for: track) else { return nil }
        let name = ShowIdentity.name(for: track) ?? "this show"
        return isShowFollowed(showKey: key) ? "Unfollow \(name)" : "Follow \(name)"
    }

    public func followShowToggleTitle(forShowGroup groupID: String) -> String? {
        guard let group = showGroup(id: groupID), groupID != LibraryShowGrouping.unknownShowID,
              groupID != LibraryShowGrouping.pinnedGroupID else { return nil }
        return isShowFollowed(showKey: groupID) ? "Unfollow \(group.title)" : "Follow \(group.title)"
    }

    public var currentShowFollowToggleTitle: String? {
        guard let track = currentTrack else { return nil }
        return followShowToggleTitle(forTrackID: track.id)
    }

    public var canFollowCurrentShow: Bool {
        guard let track = currentTrack else { return false }
        return ShowIdentity.key(for: track) != nil
    }

    @discardableResult
    public func toggleFollowShow(forTrackID trackID: UUID) -> Bool {
        guard let track = followedShowTrack(trackID) else {
            return failFollowedShow(.showMissing)
        }
        guard let key = ShowIdentity.key(for: track), let name = ShowIdentity.name(for: track) else {
            return failFollowedShow(.trackHasNoShow)
        }
        if isShowFollowed(showKey: key) {
            return unfollowShow(showKey: key)
        }
        return followShow(showKey: key, showName: name)
    }

    @discardableResult
    public func toggleFollowCurrentShow() -> Bool {
        guard let track = currentTrack else { return failFollowedShow(.noTrackLoaded) }
        return toggleFollowShow(forTrackID: track.id)
    }

    @discardableResult
    public func toggleFollowShowGroup(_ groupID: String) -> Bool {
        guard let group = showGroup(id: groupID), groupID != LibraryShowGrouping.unknownShowID,
              groupID != LibraryShowGrouping.pinnedGroupID else {
            return failFollowedShow(.trackHasNoShow)
        }
        if isShowFollowed(showKey: groupID) {
            return unfollowShow(showKey: groupID)
        }
        return followShow(showKey: groupID, showName: group.title)
    }

    @discardableResult
    public func followShow(showKey: String, showName: String) -> Bool {
        guard !isShowFollowed(showKey: showKey) else { return failFollowedShow(.alreadyFollowed) }
        followedShows = FollowedShowLog.following(FollowedShow(showKey: showKey, showName: showName), in: followedShows)
        persistFollowedShows()
        followedShowErrorText = nil
        followedShowStatusText = "Following \(showName)"
        touch()
        return true
    }

    @discardableResult
    public func followShowCandidate(_ showKey: String) -> Bool {
        guard let candidate = FollowedShowLog.candidates(followed: followedShows, episodes: followedShowEpisodeInputs)
            .first(where: { $0.showKey == showKey }) else {
            return failFollowedShow(isShowFollowed(showKey: showKey) ? .alreadyFollowed : .showMissing)
        }
        return followShow(showKey: candidate.showKey, showName: candidate.showName)
    }

    @discardableResult
    public func unfollowShow(showKey: String) -> Bool {
        guard let show = followedShows.first(where: { $0.showKey == showKey }) else {
            return failFollowedShow(.notFollowed)
        }
        let name = followedShowRows.first(where: { $0.showKey == showKey })?.showName ?? show.showName
        followedShows = FollowedShowLog.unfollowing(showKey, in: followedShows)
        persistFollowedShows()
        followedShowErrorText = nil
        followedShowStatusText = "Unfollowed \(name)"
        touch()
        return true
    }

    public var canFollowShowsWithUnfinishedEpisodes: Bool {
        FollowedShowLog.candidates(followed: followedShows, episodes: followedShowEpisodeInputs)
            .contains { $0.unfinishedCount > 0 }
    }

    @discardableResult
    public func followShowsWithUnfinishedEpisodes() -> Bool {
        let candidates = FollowedShowLog.candidates(followed: followedShows, episodes: followedShowEpisodeInputs)
            .filter { $0.unfinishedCount > 0 }
        guard !candidates.isEmpty else { return failFollowedShow(.nothingToFollow) }
        for candidate in candidates {
            followedShows = FollowedShowLog.following(
                FollowedShow(showKey: candidate.showKey, showName: candidate.showName),
                in: followedShows
            )
        }
        persistFollowedShows()
        followedShowErrorText = nil
        followedShowStatusText = "Followed \(FollowedShowLog.countText(candidates.count, singular: "show", plural: "shows")) with unplayed episodes"
        touch()
        return true
    }

    @discardableResult
    public func unfollowAllShows() -> Bool {
        guard !followedShows.isEmpty else { return failFollowedShow(.nothingToUnfollow) }
        let count = followedShows.count
        followedShows = []
        persistFollowedShows()
        followedShowErrorText = nil
        followedShowStatusText = "Unfollowed \(FollowedShowLog.countText(count, singular: "show", plural: "shows"))"
        touch()
        return true
    }

    public func canPlayNextEpisode(ofShow showKey: String) -> Bool {
        followedShowRows.first { $0.showKey == showKey }?.nextEpisodeID != nil
    }

    public func nextEpisodeButtonTitle(forShow showKey: String) -> String {
        guard let row = followedShowRows.first(where: { $0.showKey == showKey }), row.nextEpisodeID != nil else {
            return "Caught Up"
        }
        return row.nextEpisodeIsInProgress ? "Continue" : "Play Next"
    }

    @discardableResult
    public func playNextEpisode(ofShow showKey: String) -> Bool {
        guard isShowFollowed(showKey: showKey) else { return failFollowedShow(.notFollowed) }
        guard let row = followedShowRows.first(where: { $0.showKey == showKey }) else {
            return failFollowedShow(.notFollowed)
        }
        guard !row.isMissingFromLibrary else { return failFollowedShow(.showMissing) }
        guard let nextID = row.nextEpisodeID else { return failFollowedShow(.nothingUnfinished) }
        guard playFromLibrary(trackID: nextID) else {
            followedShowErrorText = "Could not play \(row.nextEpisodeTitle ?? "that episode")"
            followedShowStatusText = nil
            touch()
            return false
        }
        followedShowErrorText = nil
        followedShowStatusText = "Playing \(row.nextEpisodeTitle ?? row.showName)"
        touch()
        return true
    }

    public func unfinishedEpisodeCount(ofShow showKey: String) -> Int {
        followedShowEpisodes(ofShow: showKey).filter { $0.status != .played }.count
    }

    @discardableResult
    public func addUnfinishedEpisodesToQueue(ofShow showKey: String) -> Int {
        guard isShowFollowed(showKey: showKey) else {
            failFollowedShow(.notFollowed)
            return 0
        }
        let episodes = FollowedShowLog.unfinishedEpisodes(in: followedShowEpisodes(ofShow: showKey))
        guard !episodes.isEmpty else {
            failFollowedShow(.nothingUnfinished)
            return 0
        }
        var added = 0
        for episode in episodes where !controller.queue.contains(where: { $0.id == episode.trackID }) {
            if enqueueFromLibrary(trackID: episode.trackID) {
                added += 1
            }
        }
        followedShowErrorText = nil
        let name = followedShowRows.first(where: { $0.showKey == showKey })?.showName ?? "this show"
        followedShowStatusText = added == 0
            ? "Unplayed episodes of \(name) are already in Up Next"
            : "Added \(FollowedShowLog.countText(added, singular: "episode", plural: "episodes")) of \(name) to Up Next"
        touch()
        return added
    }

    @discardableResult
    public func playAllUnfinishedFollowedEpisodes() -> Bool {
        let rows = FollowedShowLog.sorted(followedShowRows, by: followedShowsPreferences.sort)
        var queueIDs: [UUID] = []
        for row in rows {
            queueIDs += FollowedShowLog.unfinishedEpisodes(in: followedShowEpisodes(ofShow: row.showKey)).map(\.trackID)
        }
        guard let first = queueIDs.first else { return failFollowedShow(.nothingUnfinished) }
        for id in queueIDs where !controller.queue.contains(where: { $0.id == id }) {
            _ = enqueueFromLibrary(trackID: id)
        }
        guard playFromLibrary(trackID: first) else {
            followedShowErrorText = "Could not play the next followed episode"
            followedShowStatusText = nil
            touch()
            return false
        }
        followedShowErrorText = nil
        followedShowStatusText = "Playing \(FollowedShowLog.countText(queueIDs.count, singular: "unplayed episode", plural: "unplayed episodes")) from followed shows"
        touch()
        return true
    }

    public var canPlayAllUnfinishedFollowedEpisodes: Bool {
        followedShowRows.contains { $0.unfinishedCount > 0 }
    }

    public func setFollowedShowsSort(_ sort: FollowedShowSort) {
        guard sort != followedShowsPreferences.sort else { return }
        followedShowsPreferences.sort = sort
        libraryStore?.saveFollowedShowsPreferences(followedShowsPreferences)
        touch()
    }

    public func setFollowedShowsOnlyWithUnfinished(_ value: Bool) {
        guard value != followedShowsPreferences.showsOnlyWithUnfinished else { return }
        followedShowsPreferences.showsOnlyWithUnfinished = value
        libraryStore?.saveFollowedShowsPreferences(followedShowsPreferences)
        touch()
    }

    public func followedShowBadgeText(forShow showKey: String) -> String? {
        guard let row = followedShowRows.first(where: { $0.showKey == showKey }) else { return nil }
        if row.isMissingFromLibrary { return nil }
        return row.unfinishedCount == 0 ? "✓" : "\(row.unfinishedCount)"
    }

    private func followedShowEpisodes(ofShow showKey: String) -> [FollowedShowEpisodeInput] {
        followedShowEpisodeInputs.filter { $0.showKey == showKey }
    }

    private func followedShowTrack(_ trackID: UUID) -> AudioTrack? {
        library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID }
    }

    @discardableResult
    private func failFollowedShow(_ error: FollowedShowError) -> Bool {
        followedShowErrorText = error.message
        followedShowStatusText = nil
        touch()
        return false
    }

    private func persistFollowedShows() {
        libraryStore?.saveFollowedShows(followedShows)
    }
}
