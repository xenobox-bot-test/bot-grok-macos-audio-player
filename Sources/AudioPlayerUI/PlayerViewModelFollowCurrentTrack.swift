import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isFollowCurrentTrackEnabled: Bool {
        followCurrentTrackSettings.isEnabled
    }

    public var followCurrentTrackButtonTitle: String {
        followCurrentTrackSettings.isEnabled ? "Following Track" : "Follow Track"
    }

    public var followCurrentTrackToggleTitle: String {
        followCurrentTrackSettings.isEnabled ? "Stop Following Current Track" : "Follow Current Track"
    }

    public var followCurrentTrackSummaryText: String {
        followCurrentTrackSettings.summary
    }

    public var followCurrentTrackLibraryToken: String {
        "\(currentTrack?.id.uuidString ?? "none")-\(isPlaying)-\(followCurrentTrackSettings.isEnabled)-\(followCurrentTrackManualRequestCount)"
    }

    public var followCurrentTrackQueueToken: String {
        followCurrentTrackLibraryToken
    }

    public var followCurrentTrackCollapsedLibraryTrackIDs: Set<UUID> {
        guard isLibraryGroupingActive else { return [] }
        var ids: Set<UUID> = []
        for group in visibleShowGroups where isShowGroupCollapsed(group.id) {
            ids.formUnion(group.tracks.map(\.id))
        }
        return ids
    }

    public var followCurrentTrackVisibleLibraryTrackIDs: [UUID] {
        let collapsed = followCurrentTrackCollapsedLibraryTrackIDs
        return visibleTracks.map(\.id).filter { !collapsed.contains($0) }
    }

    public func followCurrentTrackOutcome(for list: FollowCurrentTrackList, manual: Bool = false) -> FollowCurrentTrackOutcome {
        let visible: [UUID]
        let collapsed: Set<UUID>
        switch list {
        case .library:
            visible = followCurrentTrackVisibleLibraryTrackIDs
            collapsed = followCurrentTrackCollapsedLibraryTrackIDs
        case .queue:
            visible = queue.map(\.id)
            collapsed = []
        }
        return FollowCurrentTrackPlanner.outcome(
            settings: followCurrentTrackSettings,
            list: list,
            currentTrackID: currentTrack?.id,
            isPlaying: isPlaying,
            visibleTrackIDs: visible,
            collapsedTrackIDs: collapsed,
            manual: manual
        )
    }

    public func followCurrentTrackScrollTarget(for list: FollowCurrentTrackList) -> UUID? {
        if case .scroll(let id) = followCurrentTrackOutcome(for: list) { return id }
        return nil
    }

    public var followCurrentTrackLibraryStatusText: String {
        FollowCurrentTrackPlanner.statusText(for: followCurrentTrackOutcome(for: .library), list: .library)
    }

    public var followCurrentTrackQueueStatusText: String {
        FollowCurrentTrackPlanner.statusText(for: followCurrentTrackOutcome(for: .queue), list: .queue)
    }

    public func presentFollowCurrentTrack() {
        isFollowCurrentTrackPresented = true
    }

    public func closeFollowCurrentTrack() {
        isFollowCurrentTrackPresented = false
    }

    @discardableResult
    public func setFollowCurrentTrackEnabled(_ enabled: Bool) -> Bool {
        guard followCurrentTrackSettings.isEnabled != enabled else { return false }
        followCurrentTrackSettings.isEnabled = enabled
        followCurrentTrackErrorText = nil
        followCurrentTrackStatusText = enabled ? "Lists follow the current track" : "Lists no longer follow the current track"
        persistFollowCurrentTrackSettings()
        touch()
        return true
    }

    @discardableResult
    public func toggleFollowCurrentTrack() -> Bool {
        setFollowCurrentTrackEnabled(!followCurrentTrackSettings.isEnabled)
    }

    @discardableResult
    public func setFollowCurrentTrackFollowsLibrary(_ follows: Bool) -> Bool {
        guard followCurrentTrackSettings.followsLibrary != follows else { return false }
        followCurrentTrackSettings.followsLibrary = follows
        followCurrentTrackStatusText = follows ? "The library follows the current track" : "The library stays where you scrolled"
        persistFollowCurrentTrackSettings()
        touch()
        return true
    }

    @discardableResult
    public func setFollowCurrentTrackFollowsQueue(_ follows: Bool) -> Bool {
        guard followCurrentTrackSettings.followsQueue != follows else { return false }
        followCurrentTrackSettings.followsQueue = follows
        followCurrentTrackStatusText = follows ? "The queue follows the current track" : "The queue stays where you scrolled"
        persistFollowCurrentTrackSettings()
        touch()
        return true
    }

    @discardableResult
    public func setFollowCurrentTrackOnlyWhilePlaying(_ onlyWhilePlaying: Bool) -> Bool {
        guard followCurrentTrackSettings.onlyWhilePlaying != onlyWhilePlaying else { return false }
        followCurrentTrackSettings.onlyWhilePlaying = onlyWhilePlaying
        followCurrentTrackStatusText = onlyWhilePlaying ? "Lists follow only while playing" : "Lists follow whenever the current track changes"
        persistFollowCurrentTrackSettings()
        touch()
        return true
    }

    @discardableResult
    public func setFollowCurrentTrackAnimatesScrolling(_ animates: Bool) -> Bool {
        guard followCurrentTrackSettings.animatesScrolling != animates else { return false }
        followCurrentTrackSettings.animatesScrolling = animates
        followCurrentTrackStatusText = animates ? "Following scrolls with animation" : "Following jumps without animation"
        persistFollowCurrentTrackSettings()
        touch()
        return true
    }

    @discardableResult
    public func setFollowCurrentTrackAnchor(_ anchor: FollowCurrentTrackAnchor) -> Bool {
        guard followCurrentTrackSettings.anchor != anchor else { return false }
        followCurrentTrackSettings.anchor = anchor
        followCurrentTrackStatusText = "Current track is placed at the \(anchor.title.lowercased()) of the list"
        persistFollowCurrentTrackSettings()
        touch()
        return true
    }

    @discardableResult
    public func requestFollowCurrentTrackNow() -> Bool {
        followCurrentTrackManualRequestCount += 1
        let libraryOutcome = followCurrentTrackOutcome(for: .library, manual: true)
        let queueOutcome = followCurrentTrackOutcome(for: .queue, manual: true)
        let libraryScrolled: Bool
        if case .scroll = libraryOutcome { libraryScrolled = true } else { libraryScrolled = false }
        let queueScrolled: Bool
        if case .scroll = queueOutcome { queueScrolled = true } else { queueScrolled = false }
        touch()
        if libraryOutcome == .hiddenByFilter {
            followCurrentTrackErrorText = FollowCurrentTrackPlanner.statusText(for: libraryOutcome, list: .library)
            followCurrentTrackStatusText = nil
            return false
        }
        guard libraryScrolled || queueScrolled else {
            followCurrentTrackErrorText = FollowCurrentTrackPlanner.statusText(for: libraryOutcome, list: .library)
            followCurrentTrackStatusText = nil
            return false
        }
        followCurrentTrackErrorText = nil
        followCurrentTrackStatusText = libraryScrolled
            ? FollowCurrentTrackPlanner.statusText(for: libraryOutcome, list: .library)
            : FollowCurrentTrackPlanner.statusText(for: queueOutcome, list: .queue)
        return true
    }

    @discardableResult
    public func resetFollowCurrentTrackSettings() -> Bool {
        guard followCurrentTrackSettings != .standard || (followCurrentTrackStatusText != nil && followCurrentTrackStatusText != "Follow Current Track settings reset to defaults") || followCurrentTrackErrorText != nil else { return false }
        followCurrentTrackSettings = .standard
        followCurrentTrackErrorText = nil
        followCurrentTrackStatusText = "Follow Current Track settings reset to defaults"
        persistFollowCurrentTrackSettings()
        touch()
        return true
    }

    public func dismissFollowCurrentTrackRecoveryWarning() {
        followCurrentTrackRecoveryWarningText = nil
    }

    private func persistFollowCurrentTrackSettings() {
        followCurrentTrackStore?.saveFollowCurrentTrackSettings(followCurrentTrackSettings)
    }
}
