import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var showAutoplayEpisodeInputs: [FollowedShowEpisodeInput] {
        let hidden = hiddenTrackIDs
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
                libraryIndex: inputs.count
            ))
        }
        return inputs
    }

    public var showAutoplayRows: [ShowAutoplayRow] {
        ShowAutoplayLog.rows(settings: showAutoplay, followed: followedShows, episodes: showAutoplayEpisodeInputs)
    }

    public var visibleShowAutoplayRows: [ShowAutoplayRow] {
        ShowAutoplayLog.matching(showAutoplayRows, search: showAutoplaySearchText)
    }

    public var showAutoplaySummaryText: String {
        let rows = showAutoplayRows
        let shown = visibleShowAutoplayRows.count
        let summary = ShowAutoplayLog.summaryText(rows: rows)
        guard shown != rows.count else { return summary }
        return "Showing \(shown) of \(summary)"
    }

    public var showAutoplayButtonTitle: String {
        let enabled = showAutoplay.rules.count
        return enabled == 0 ? "Show Autoplay" : "Show Autoplay (\(enabled))"
    }

    public var enabledShowAutoplayCount: Int { showAutoplay.rules.count }

    public func presentShowAutoplay() {
        isShowAutoplayPresented = true
        showAutoplayErrorText = nil
    }

    public func closeShowAutoplay() {
        isShowAutoplayPresented = false
    }

    public func isShowAutoplayEnabled(showKey: String) -> Bool {
        ShowAutoplayLog.isEnabled(showKey, in: showAutoplay)
    }

    public var currentShowAutoplayKey: String? {
        currentTrack.flatMap { ShowIdentity.key(for: $0) }
    }

    public var canToggleCurrentShowAutoplay: Bool {
        currentShowAutoplayKey != nil
    }

    public var currentShowAutoplayToggleTitle: String {
        guard let track = currentTrack, let key = ShowIdentity.key(for: track) else { return "Autoplay This Show" }
        let name = ShowIdentity.name(for: track) ?? "This Show"
        return isShowAutoplayEnabled(showKey: key) ? "Stop Autoplay for \(name)" : "Autoplay \(name)"
    }

    @discardableResult
    public func toggleCurrentShowAutoplay() -> Bool {
        guard let key = currentShowAutoplayKey, let track = currentTrack else {
            showAutoplayErrorText = "Play a track that belongs to a show first"
            return false
        }
        return setShowAutoplay(!isShowAutoplayEnabled(showKey: key), forShow: key, showName: ShowIdentity.name(for: track) ?? key)
    }

    @discardableResult
    public func setShowAutoplay(_ enabled: Bool, forShow showKey: String, showName: String? = nil) -> Bool {
        let row = showAutoplayRows.first { $0.showKey == showKey }
        guard row != nil || ShowAutoplayLog.isEnabled(showKey, in: showAutoplay) else {
            showAutoplayErrorText = "That show is not in the library"
            return false
        }
        let name = showName ?? row?.showName ?? showKey
        if enabled {
            guard !isShowAutoplayEnabled(showKey: showKey) else { return true }
            showAutoplay.rules = ShowAutoplayLog.enabling(
                ShowAutoplayRule(showKey: showKey, showName: name, order: row?.order ?? .series),
                in: showAutoplay.rules
            )
            showAutoplayStatusText = "\(name) continues with its next episode when one finishes"
        } else {
            guard isShowAutoplayEnabled(showKey: showKey) else { return true }
            showAutoplay.rules = ShowAutoplayLog.disabling(showKey, in: showAutoplay.rules)
            showAutoplayStatusText = "\(name) stops after an episode finishes"
        }
        showAutoplayErrorText = nil
        persistShowAutoplay()
        touch()
        return true
    }

    @discardableResult
    public func setShowAutoplayOrder(_ order: ShowAutoplayOrder, forShow showKey: String) -> Bool {
        guard isShowAutoplayEnabled(showKey: showKey) else {
            showAutoplayErrorText = "Turn on autoplay for that show before choosing its order"
            return false
        }
        showAutoplay.rules = ShowAutoplayLog.settingOrder(order, for: showKey, in: showAutoplay.rules)
        showAutoplayErrorText = nil
        persistShowAutoplay()
        touch()
        return true
    }

    public var canEnableShowAutoplayForFollowedShows: Bool {
        followedShows.contains { !isShowAutoplayEnabled(showKey: $0.showKey) }
    }

    @discardableResult
    public func enableShowAutoplayForFollowedShows() -> Int {
        var added = 0
        for show in FollowedShowLog.normalized(followedShows) where !isShowAutoplayEnabled(showKey: show.showKey) {
            showAutoplay.rules = ShowAutoplayLog.enabling(
                ShowAutoplayRule(showKey: show.showKey, showName: show.showName),
                in: showAutoplay.rules
            )
            added += 1
        }
        guard added > 0 else { return 0 }
        showAutoplayStatusText = added == 1 ? "1 followed show now autoplays" : "\(added) followed shows now autoplay"
        showAutoplayErrorText = nil
        persistShowAutoplay()
        touch()
        return added
    }

    public var canDisableAllShowAutoplay: Bool {
        !showAutoplay.rules.isEmpty
    }

    @discardableResult
    public func disableAllShowAutoplay() -> Int {
        let removed = showAutoplay.rules.count
        guard removed > 0 else { return 0 }
        showAutoplay.rules = []
        showAutoplayStatusText = removed == 1 ? "Turned off autoplay for 1 show" : "Turned off autoplay for \(removed) shows"
        showAutoplayErrorText = nil
        persistShowAutoplay()
        touch()
        return removed
    }

    public func setShowAutoplayContinuesAcrossFollowedShows(_ enabled: Bool) {
        guard showAutoplay.continuesAcrossFollowedShows != enabled else { return }
        showAutoplay.continuesAcrossFollowedShows = enabled
        persistShowAutoplay()
        touch()
    }

    public func removeShowAutoplay(forShow showKey: String) {
        guard isShowAutoplayEnabled(showKey: showKey) else { return }
        showAutoplay.rules = ShowAutoplayLog.disabling(showKey, in: showAutoplay.rules)
        persistShowAutoplay()
        touch()
    }

    func persistShowAutoplay() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveShowAutoplay(showAutoplay)
    }

    public var showAutoplayUpNextPreview: ShowAutoplayOutcome? {
        guard let track = currentTrack, let key = ShowIdentity.key(for: track) else { return nil }
        guard isShowAutoplayEnabled(showKey: key) else { return nil }
        var inputs = showAutoplayEpisodeInputs
        if let index = inputs.firstIndex(where: { $0.trackID == track.id }) {
            inputs[index].status = .played
        }
        return ShowAutoplayLog.outcome(
            finishedTrackID: track.id,
            finishedShowKey: key,
            settings: showAutoplay,
            followed: followedShows,
            episodes: inputs
        )
    }

    public var showAutoplayPlayerBarText: String? {
        if let status = showAutoplayLastEventText, !isPlaying || currentTrack?.id == showAutoplayLastStartedTrackID {
            return status
        }
        guard let preview = showAutoplayUpNextPreview else { return nil }
        switch preview {
        case .play(_, let title, _, let showName, let another):
            if !controller.upcomingTrackIDs().isEmpty {
                return "Autoplay waits for Up Next"
            }
            return another ? "Then \(showName): \(title)" : "Then \(title)"
        case .showFinished(let showName):
            return "Autoplay ends after this \(showName) episode"
        case .notEnabled:
            return nil
        }
    }

    func continueShowAutoplayIfNeeded() {
        let finishedCount = controller.finishedPlaybackCount
        guard finishedCount != observedShowAutoplayFinishedCount else { return }
        let sleepStops = controller.sleepStoppedFinishCount
        let stoppedBySleep = sleepStops != observedShowAutoplaySleepStopCount
        observedShowAutoplayFinishedCount = finishedCount
        observedShowAutoplaySleepStopCount = sleepStops
        guard !stoppedBySleep, !controller.isPlaying, controller.state == .stopped else { return }
        guard let finishedID = controller.lastFinishedTrackID, controller.currentTrack?.id == finishedID else { return }
        guard controller.upcomingTrackIDs().isEmpty else { return }
        guard activeAudioClipID == nil else { return }
        let finishedTrack = (library + controller.queue).first { $0.id == finishedID }
        let showKey = finishedTrack.flatMap { ShowIdentity.key(for: $0) }
        var inputs = showAutoplayEpisodeInputs
        if let index = inputs.firstIndex(where: { $0.trackID == finishedID }) {
            inputs[index].status = .played
        }
        let outcome = ShowAutoplayLog.outcome(
            finishedTrackID: finishedID,
            finishedShowKey: showKey,
            settings: showAutoplay,
            followed: followedShows,
            episodes: inputs
        )
        switch outcome {
        case .notEnabled:
            return
        case .showFinished(let showName):
            showAutoplayLastEventText = "Finished \(showName)"
            showAutoplayLastStartedTrackID = nil
            showAutoplayStatusText = "Finished every unplayed episode of \(showName)"
        case .play(let trackID, let title, _, let showName, let another):
            guard playFromLibrary(trackID: trackID), controller.isPlaying else {
                showAutoplayLastEventText = nil
                showAutoplayErrorText = "Could not autoplay \(title)"
                return
            }
            showAutoplayStartedCount += 1
            showAutoplayLastStartedTrackID = trackID
            showAutoplayLastEventText = another ? "Autoplaying \(showName): \(title)" : "Autoplaying \(title)"
            showAutoplayStatusText = showAutoplayLastEventText
            showAutoplayErrorText = nil
        }
    }
}
