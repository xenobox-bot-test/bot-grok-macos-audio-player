import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isLibraryGroupingAvailable: Bool {
        guard selectedPlaylistID == nil, !isListenLaterSelected else { return false }
        return selectedSection != .queue
    }

    public var isLibraryGroupingActive: Bool {
        groupsLibraryByShow && isLibraryGroupingAvailable
    }

    public var visibleShowGroups: [LibraryShowGroup] {
        guard isLibraryGroupingActive else { return [] }
        let tracks = visibleTracks
        let pinned = tracks.filter { isPinned($0.id) }
        guard !pinned.isEmpty else { return LibraryShowGrouping.groups(from: tracks) }
        let rest = tracks.filter { !isPinned($0.id) }
        let pinnedGroup = LibraryShowGroup(id: LibraryShowGrouping.pinnedGroupID, title: LibraryShowGrouping.pinnedGroupTitle, tracks: pinned)
        return [pinnedGroup] + LibraryShowGrouping.groups(from: rest)
    }

    public var libraryGroupingToggleTitle: String {
        "Group by Show"
    }

    public var libraryGroupingHelp: String {
        if selectedPlaylistID != nil { return "Playlists keep the order you arranged" }
        if selectedSection == .queue { return "Up Next keeps its playback order" }
        return groupsLibraryByShow ? "Shows each show or artist as its own section" : "Groups the tracks shown in this list by show or artist"
    }

    @discardableResult
    public func setLibraryGroupingByShow(_ enabled: Bool) -> Bool {
        guard enabled != groupsLibraryByShow else { return false }
        groupsLibraryByShow = enabled
        if !enabled {
            collapsedShowGroupIDs = []
        }
        persistPlaybackPreferences()
        touch()
        return true
    }

    @discardableResult
    public func toggleLibraryGroupingByShow() -> Bool {
        setLibraryGroupingByShow(!groupsLibraryByShow)
    }

    public var isShowGroupCollapseSuspended: Bool {
        let query = searchText
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !query.isEmpty
            || listeningStatusFilter != .all
            || showsOnlyTracksWithNotes
            || libraryDurationFilter.isActive
            || isFailedTrackFilterActive
    }

    public func isShowGroupCollapsed(_ groupID: String) -> Bool {
        guard !isShowGroupCollapseSuspended else { return false }
        return collapsedShowGroupIDs.contains(groupID)
    }

    public func toggleShowGroupCollapsed(_ groupID: String) {
        guard !isShowGroupCollapseSuspended else { return }
        guard visibleShowGroups.contains(where: { $0.id == groupID }) else { return }
        if collapsedShowGroupIDs.contains(groupID) {
            collapsedShowGroupIDs.remove(groupID)
        } else {
            collapsedShowGroupIDs.insert(groupID)
        }
        touch()
    }

    public var collapsedShowGroupCount: Int {
        visibleShowGroups.filter { collapsedShowGroupIDs.contains($0.id) }.count
    }

    public var areAllShowGroupsCollapsed: Bool {
        let groups = visibleShowGroups
        return !groups.isEmpty && groups.allSatisfy { collapsedShowGroupIDs.contains($0.id) }
    }

    public var canCollapseOrExpandAllShowGroups: Bool {
        !isShowGroupCollapseSuspended && visibleShowGroups.count > 1
    }

    public var collapseOrExpandAllShowGroupsTitle: String {
        areAllShowGroupsCollapsed ? "Expand All" : "Collapse All"
    }

    public func collapseOrExpandAllShowGroups() {
        guard !isShowGroupCollapseSuspended else { return }
        let groups = visibleShowGroups
        guard !groups.isEmpty else { return }
        if areAllShowGroupsCollapsed {
            for group in groups {
                collapsedShowGroupIDs.remove(group.id)
            }
        } else {
            for group in groups {
                collapsedShowGroupIDs.insert(group.id)
            }
        }
        touch()
    }

    public func showGroupSummaryText(_ group: LibraryShowGroup) -> String {
        LibraryShowGrouping.summaryText(for: group)
    }

    public func showGroup(id groupID: String) -> LibraryShowGroup? {
        visibleShowGroups.first { $0.id == groupID }
    }

    public func canPlayShowGroup(_ groupID: String) -> Bool {
        guard let group = showGroup(id: groupID) else { return false }
        return group.tracks.contains { !isFailedTrack($0.id) }
    }

    public func playShowGroupMenuTitle(_ groupID: String) -> String {
        guard let group = showGroup(id: groupID) else { return "Play Show" }
        return "Play \(group.title)"
    }

    @discardableResult
    public func playShowGroup(_ groupID: String) -> Bool {
        guard let group = showGroup(id: groupID) else { return false }
        for track in group.tracks where !controller.queue.contains(where: { $0.id == track.id }) {
            controller.enqueue(track)
        }
        for track in group.tracks where !isFailedTrack(track.id) {
            if playFromLibrary(trackID: track.id) {
                return true
            }
        }
        touch()
        return false
    }

    @discardableResult
    public func addShowGroupToQueue(_ groupID: String) -> Int {
        guard let group = showGroup(id: groupID) else { return 0 }
        var added = 0
        for track in group.tracks where controller.enqueue(track) {
            added += 1
        }
        touch()
        return added
    }

    public func canAddShowGroupToQueue(_ groupID: String) -> Bool {
        guard let group = showGroup(id: groupID) else { return false }
        return group.tracks.contains { track in !controller.queue.contains(where: { $0.id == track.id }) }
    }
}
