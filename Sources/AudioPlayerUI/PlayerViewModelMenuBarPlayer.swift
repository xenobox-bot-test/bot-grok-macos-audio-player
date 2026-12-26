import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var menuBarPlayerPreferences: MenuBarPlayerPreferences {
        MenuBarPlayerPreferences(
            showsMenuBarPlayer: showsMenuBarPlayer,
            showsTitleInMenuBar: showsTitleInMenuBar,
            showsUpNext: showsMenuBarUpNext
        )
    }

    public var menuBarPlayerSymbolName: String {
        MenuBarPlayerText.symbolName(hasTrack: currentTrack != nil, isPlaying: isPlaying)
    }

    public var menuBarPlayerLabelTitle: String? {
        MenuBarPlayerText.menuBarTitle(trackTitle: currentTrack.map { displayTitle(for: $0) }, showsTitle: showsTitleInMenuBar)
    }

    public var menuBarPlayerTitle: String {
        currentTrackDisplayTitle
    }

    public var menuBarPlayerSubtitle: String {
        guard let track = currentTrack else { return "Choose a track in the player window" }
        let artist = displayArtist(for: track)
        if let chapter = activeChapter, !chapter.title.isEmpty {
            return artist.isEmpty ? chapter.title : "\(artist) · \(chapter.title)"
        }
        return artist
    }

    public var menuBarPlayerProgress: Double {
        MenuBarPlayerText.progress(currentTime: currentTime, duration: duration)
    }

    public var menuBarPlayerTimeText: String {
        guard currentTrack != nil else { return "0:00 · -0:00" }
        return MenuBarPlayerText.timeSummary(currentTime: currentTime, duration: duration, rate: rate.value)
    }

    public var menuBarPlayerPlayPauseSymbolName: String {
        isPlaying ? "pause.fill" : "play.fill"
    }

    public var menuBarPlayerPlayPauseTitle: String {
        isPlaying ? "Pause" : "Play"
    }

    public var canUseMenuBarTransport: Bool {
        currentTrack != nil
    }

    public var menuBarPlayerRateText: String {
        TimeFormatting.rateLabel(rate)
    }

    public var menuBarPlayerSleepText: String? {
        guard let remaining = sleepTimerRemainingText else { return nil }
        return "Sleep timer: \(remaining)"
    }

    public var menuBarPlayerBookmarkStatusText: String? {
        menuBarBookmarkStatus
    }

    public var menuBarUpNextTracks: [AudioTrack] {
        Array(upNextTracks.prefix(MenuBarPlayerText.maximumUpNextRows))
    }

    public var menuBarUpNextHeaderText: String {
        MenuBarPlayerText.upNextHeader(count: upNextCount)
    }

    public var menuBarHiddenUpNextText: String? {
        MenuBarPlayerText.hiddenUpNextText(count: upNextCount, shown: menuBarUpNextTracks.count)
    }

    public var menuBarPlayerVisibilityMenuTitle: String {
        showsMenuBarPlayer ? "Hide Menu Bar Player" : "Show Menu Bar Player"
    }

    public var menuBarTitleVisibilityMenuTitle: String {
        showsTitleInMenuBar ? "Hide Title in Menu Bar" : "Show Title in Menu Bar"
    }

    public var menuBarUpNextVisibilityMenuTitle: String {
        showsMenuBarUpNext ? "Hide Up Next in Menu Bar Player" : "Show Up Next in Menu Bar Player"
    }

    public func setShowsMenuBarPlayer(_ shows: Bool) {
        guard shows != showsMenuBarPlayer else { return }
        showsMenuBarPlayer = shows
        persistMenuBarPlayerPreferences()
    }

    public func toggleShowsMenuBarPlayer() {
        setShowsMenuBarPlayer(!showsMenuBarPlayer)
    }

    public func setShowsTitleInMenuBar(_ shows: Bool) {
        guard shows != showsTitleInMenuBar else { return }
        showsTitleInMenuBar = shows
        persistMenuBarPlayerPreferences()
    }

    public func toggleShowsTitleInMenuBar() {
        setShowsTitleInMenuBar(!showsTitleInMenuBar)
    }

    public func setShowsMenuBarUpNext(_ shows: Bool) {
        guard shows != showsMenuBarUpNext else { return }
        showsMenuBarUpNext = shows
        persistMenuBarPlayerPreferences()
    }

    public func toggleShowsMenuBarUpNext() {
        setShowsMenuBarUpNext(!showsMenuBarUpNext)
    }

    @discardableResult
    public func menuBarTogglePlayPause() -> Bool {
        menuBarBookmarkStatus = nil
        return togglePlayPause()
    }

    @discardableResult
    public func menuBarSkipBackward() -> Bool {
        skipBackward()
    }

    @discardableResult
    public func menuBarSkipForward() -> Bool {
        skipForward()
    }

    @discardableResult
    public func menuBarPlayUpNextTrack(id: UUID) -> Bool {
        guard upNextTracks.contains(where: { $0.id == id }) else { return false }
        guard selectQueueTrack(id: id) else { return false }
        if !isPlaying {
            _ = togglePlayPause()
        }
        menuBarBookmarkStatus = nil
        return currentTrack?.id == id && isPlaying
    }

    @discardableResult
    public func menuBarAddBookmark() -> Bool {
        guard currentTrack != nil else {
            menuBarBookmarkStatus = "Nothing is playing to bookmark"
            return false
        }
        guard let bookmark = addBookmarkAtCurrentTime() else {
            menuBarBookmarkStatus = "Could not add a bookmark here"
            return false
        }
        menuBarBookmarkStatus = "Bookmarked at \(MenuBarPlayerText.clock(bookmark.time))"
        return true
    }

    public func menuBarSeek(toProgress fraction: Double) -> Bool {
        seek(toProgress: fraction)
    }

    public var menuBarDrivesPlaybackProgress: Bool {
        mainPlayerProgressDriverCount == 0
    }

    public func mainPlayerProgressDriverDidAppear() {
        mainPlayerProgressDriverCount += 1
    }

    public func mainPlayerProgressDriverDidDisappear() {
        mainPlayerProgressDriverCount = max(0, mainPlayerProgressDriverCount - 1)
    }

    @discardableResult
    public func refreshPlaybackProgressFromMenuBar(elapsed: TimeInterval) -> Bool {
        guard menuBarDrivesPlaybackProgress else { return false }
        return refreshPlaybackProgress(elapsed: elapsed)
    }

    private func persistMenuBarPlayerPreferences() {
        menuBarPlayerPreferencesStore?.saveMenuBarPlayerPreferences(menuBarPlayerPreferences)
    }
}
