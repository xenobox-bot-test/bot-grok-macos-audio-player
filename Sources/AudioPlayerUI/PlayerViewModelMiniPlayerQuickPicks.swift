import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    private var miniPlayerQuickPickCandidates: [AudioTrack] {
        let hidden = hiddenTrackIDs
        var seen = Set<UUID>()
        return (library + controller.queue).filter { track in
            guard !hidden.contains(track.id) else { return false }
            return seen.insert(track.id).inserted
        }
    }

    private func miniPlayerQuickPickTracks(for source: MiniPlayerQuickPickSource) -> [AudioTrack] {
        let candidates = miniPlayerQuickPickCandidates
        let candidateIDs = Set(candidates.map(\.id))
        switch source {
        case .unplayed:
            return candidates.filter { listeningStatus(for: $0.id) == .unplayed }
        case .inProgress:
            return candidates.filter { listeningStatus(for: $0.id) == .inProgress }
        case .shortUnplayed:
            return candidates.filter {
                MiniPlayerQuickPicks.isShortUnplayed(duration: $0.duration, status: listeningStatus(for: $0.id))
            }
        case .favorites:
            return favoriteTracks.filter { candidateIDs.contains($0.id) }
        case .listenLater:
            return listenLaterTracks.filter { candidateIDs.contains($0.id) }
        case .smartPlaylist(let id):
            guard let playlist = smartPlaylist(id: id) else { return [] }
            return smartPlaylistTracks(playlist).filter { candidateIDs.contains($0.id) }
        }
    }

    public var miniPlayerQuickPickEffectiveSource: MiniPlayerQuickPickSource {
        if case .smartPlaylist(let id) = miniPlayerQuickPickSource, smartPlaylist(id: id) == nil {
            return .unplayed
        }
        return miniPlayerQuickPickSource
    }

    public func miniPlayerQuickPickSourceTitle(_ source: MiniPlayerQuickPickSource) -> String {
        if case .smartPlaylist(let id) = source {
            return smartPlaylist(id: id)?.name ?? source.builtInTitle
        }
        return source.builtInTitle
    }

    public var miniPlayerQuickPickSources: [MiniPlayerQuickPickSourceItem] {
        let builtIn = MiniPlayerQuickPickSource.builtIn.map { source in
            MiniPlayerQuickPickSourceItem(
                source: source,
                title: source.builtInTitle,
                count: miniPlayerQuickPickTracks(for: source).count
            )
        }
        let smart = smartPlaylists.map { playlist in
            let source = MiniPlayerQuickPickSource.smartPlaylist(playlist.id)
            return MiniPlayerQuickPickSourceItem(
                source: source,
                title: playlist.name,
                count: miniPlayerQuickPickTracks(for: source).count
            )
        }
        return builtIn + smart
    }

    public func isMiniPlayerQuickPickSourceSelected(_ source: MiniPlayerQuickPickSource) -> Bool {
        miniPlayerQuickPickEffectiveSource == source
    }

    @discardableResult
    public func selectMiniPlayerQuickPickSource(_ source: MiniPlayerQuickPickSource) -> Bool {
        defer { touch() }
        guard miniPlayerQuickPickEffectiveSource != source else { return false }
        miniPlayerQuickPickSource = source
        storedMiniPlayerQuickPickStatus = nil
        return true
    }

    private var miniPlayerQuickPickName: String {
        miniPlayerQuickPickSourceTitle(miniPlayerQuickPickEffectiveSource)
    }

    public var miniPlayerQuickPickRows: [MiniPlayerQuickPickRow] {
        let upcoming = Set(controller.upcomingTrackIDs())
        return miniPlayerQuickPickTracks(for: miniPlayerQuickPickEffectiveSource).map { track in
            let isCurrent = currentTrack?.id == track.id
            let saved = controller.resumeStore?.position(for: track.id)
            return MiniPlayerQuickPickRow(
                trackID: track.id,
                title: track.title,
                show: MiniPlayerQuickPicks.showName(album: track.album, artist: track.artist),
                duration: isCurrent && controller.duration > 0 ? controller.duration : track.duration,
                status: listeningStatus(for: track.id),
                isFavorite: isFavorite(track.id),
                isListenLater: isInListenLater(track.id),
                isCurrent: isCurrent,
                isPlaying: isCurrent && isPlaying,
                isUpNext: upcoming.contains(track.id),
                resumePosition: saved.flatMap { $0 > 0 ? $0 : nil }
            )
        }
    }

    public var miniPlayerQuickPickVisibleRows: [MiniPlayerQuickPickRow] {
        MiniPlayerQuickPicks.visibleRows(miniPlayerQuickPickRows, query: miniPlayerQuickPickQuery)
    }

    public var miniPlayerQuickPickSummaryText: String {
        MiniPlayerQuickPicks.summaryText(
            pick: miniPlayerQuickPickName,
            total: miniPlayerQuickPickRows.count,
            visible: miniPlayerQuickPickVisibleRows.count,
            query: miniPlayerQuickPickQuery,
            totalDuration: miniPlayerQuickPickVisibleRows.reduce(0) { $0 + max(0, $1.duration) }
        )
    }

    private var miniPlayerQuickPickUnplayedCount: Int {
        miniPlayerQuickPickTracks(for: .unplayed).count
    }

    public var miniPlayerQuickPickBadgeText: String {
        MiniPlayerQuickPicks.badgeText(unplayedCount: miniPlayerQuickPickUnplayedCount)
    }

    public var miniPlayerQuickPickIsHighlighted: Bool {
        miniPlayerQuickPickUnplayedCount > 0
    }

    public var miniPlayerQuickPickButtonHelp: String {
        MiniPlayerQuickPicks.buttonHelp(
            unplayedCount: miniPlayerQuickPickUnplayedCount,
            inProgressCount: miniPlayerQuickPickTracks(for: .inProgress).count,
            smartPlaylistCount: smartPlaylists.count
        )
    }

    public func miniPlayerQuickPickTitle(_ row: MiniPlayerQuickPickRow) -> String {
        MiniPlayerQuickPicks.displayTitle(show: row.show, title: row.title)
    }

    public func miniPlayerQuickPickDetailText(_ row: MiniPlayerQuickPickRow) -> String {
        MiniPlayerQuickPicks.detailText(row)
    }

    public func miniPlayerQuickPickPlayTitle(_ row: MiniPlayerQuickPickRow) -> String {
        if row.isCurrent { return row.isPlaying ? "Playing" : "Resume" }
        return row.resumePosition != nil ? "Resume" : "Play"
    }

    public func canPlayNextMiniPlayerQuickPickRow(_ row: MiniPlayerQuickPickRow) -> Bool {
        !row.isCurrent && !controller.isNextInPlaybackOrder(row.trackID)
    }

    private var miniPlayerQuickPickSignature: String {
        MiniPlayerQuickPicks.signature(
            sourceID: miniPlayerQuickPickEffectiveSource.id,
            query: miniPlayerQuickPickQuery,
            currentTrackID: currentTrack?.id,
            rowIDs: miniPlayerQuickPickRows.map(\.trackID)
        )
    }

    public var miniPlayerQuickPickStatusText: String? {
        guard let status = storedMiniPlayerQuickPickStatus else { return nil }
        guard status.signature == miniPlayerQuickPickSignature else { return nil }
        return status.text
    }

    func recordMiniPlayerQuickPickStatus(_ text: String) {
        storedMiniPlayerQuickPickStatus = (miniPlayerQuickPickSignature, text)
    }

    public func dismissMiniPlayerQuickPickStatus() {
        guard storedMiniPlayerQuickPickStatus != nil else { return }
        storedMiniPlayerQuickPickStatus = nil
        touch()
    }

    private func miniPlayerQuickPickRow(for trackID: UUID) -> MiniPlayerQuickPickRow? {
        miniPlayerQuickPickRows.first { $0.trackID == trackID }
    }

    private func miniPlayerQuickPickTrack(_ trackID: UUID) -> AudioTrack? {
        library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID }
    }

    private func resumeCurrentMiniPlayerQuickPickTrack() -> Bool {
        if controller.state == .stopped, let currentID = currentTrack?.id {
            guard controller.load(trackID: currentID) else { return false }
        }
        _ = togglePlayPause()
        return isPlaying
    }

    @discardableResult
    public func playMiniPlayerQuickPickTrack(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerQuickPickRow(for: trackID) else { return false }
        let name = miniPlayerQuickPickTitle(row)
        if row.isCurrent {
            if isPlaying {
                recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.alreadyPlaying(name))
                return true
            }
            guard resumeCurrentMiniPlayerQuickPickTrack() else {
                recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.couldNotPlay(name))
                return false
            }
            recordMiniPlayerQuickPickStatus(controller.currentTime > 0
                ? MiniPlayerQuickPicksText.resumed(name, at: controller.currentTime)
                : MiniPlayerQuickPicksText.started(name))
            return true
        }
        guard playFromLibrary(trackID: trackID) else {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.couldNotPlay(name))
            return false
        }
        recordMiniPlayerQuickPickStatus(controller.currentTime > 0
            ? MiniPlayerQuickPicksText.resumed(name, at: controller.currentTime)
            : MiniPlayerQuickPicksText.started(name))
        return true
    }

    @discardableResult
    public func playNextMiniPlayerQuickPickTrack(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerQuickPickRow(for: trackID) else { return false }
        let name = miniPlayerQuickPickTitle(row)
        guard !row.isCurrent else {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.cannotQueueCurrent(name))
            return false
        }
        guard !controller.isNextInPlaybackOrder(trackID) else {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.alreadyNext(name))
            return false
        }
        guard let track = miniPlayerQuickPickTrack(trackID), controller.playNext(track) else {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.couldNotPlay(name))
            return false
        }
        recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.queuedNext(name))
        return true
    }

    private func miniPlayerQuickPickQueueNeed(_ trackID: UUID) -> MiniPlayerQuickPickQueueNeed {
        MiniPlayerQuickPicks.queueNeed(
            isCurrent: currentTrack?.id == trackID,
            isInQueue: controller.queue.contains { $0.id == trackID },
            isUpNext: controller.upcomingTrackIDs().contains(trackID)
        )
    }

    private func miniPlayerQuickPickAddToEnd(_ trackID: UUID) -> Bool {
        guard let track = miniPlayerQuickPickTrack(trackID) else { return false }
        switch miniPlayerQuickPickQueueNeed(trackID) {
        case .append:
            return controller.enqueue(track)
        case .moveToEnd:
            return controller.playLast(track)
        case .none:
            return false
        }
    }

    public var canAddMiniPlayerQuickPickToUpNext: Bool {
        miniPlayerQuickPickVisibleRows.contains { miniPlayerQuickPickQueueNeed($0.trackID) != .none }
    }

    @discardableResult
    public func addMiniPlayerQuickPickToUpNext() -> Int {
        defer { touch() }
        let pick = miniPlayerQuickPickName
        var added = 0
        for row in miniPlayerQuickPickVisibleRows where miniPlayerQuickPickAddToEnd(row.trackID) {
            added += 1
        }
        recordMiniPlayerQuickPickStatus(added > 0
            ? MiniPlayerQuickPicksText.addedPick(pick, count: added)
            : MiniPlayerQuickPicksText.nothingToAdd(pick))
        return added
    }

    public var canPlayMiniPlayerQuickPick: Bool {
        !miniPlayerQuickPickVisibleRows.isEmpty
    }

    @discardableResult
    public func playMiniPlayerQuickPick() -> Bool {
        defer { touch() }
        let pick = miniPlayerQuickPickName
        let rows = miniPlayerQuickPickVisibleRows
        guard let startIndex = MiniPlayerQuickPicks.playStartIndex(rows) else {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.emptyPick(pick))
            return false
        }
        let start = rows[startIndex]
        let startName = miniPlayerQuickPickTitle(start)
        let followers = Array(rows[(startIndex + 1)...])
        if start.isCurrent {
            if !isPlaying {
                guard resumeCurrentMiniPlayerQuickPickTrack() else {
                    recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.couldNotPlay(startName))
                    return false
                }
            }
        } else {
            guard playFromLibrary(trackID: start.trackID) else {
                recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.couldNotPlay(startName))
                return false
            }
        }
        var queued = 0
        for row in followers.reversed() {
            guard let track = miniPlayerQuickPickTrack(row.trackID) else { continue }
            if controller.playNext(track) { queued += 1 }
        }
        if start.isCurrent {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.continuedPick(pick, current: startName, queued: queued))
        } else {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.playingPick(pick, first: startName, queued: queued))
        }
        return true
    }

    public var canReplaceQueueWithMiniPlayerQuickPick: Bool {
        !miniPlayerQuickPickVisibleRows.isEmpty
    }

    private func clearMiniPlayerQuickPickReplaceUndo() {
        miniPlayerQuickPickQueueBeforeReplace = nil
        miniPlayerQuickPickQueueAfterReplace = nil
        miniPlayerQuickPickStateBeforeReplace = nil
        miniPlayerQuickPickReplacePickName = nil
    }

    private func restoreMiniPlayerQuickPickQueue(_ before: PlaybackController.QueueArrangement, previousState: PlaybackState?) -> Bool {
        let restored: Bool
        if before.currentTrackID == controller.currentTrack?.id {
            restored = controller.restoreQueueArrangement(before)
        } else {
            restored = controller.restoreQueueArrangementSwitchingCurrent(before)
            if restored {
                switch previousState {
                case .playing?:
                    controller.play()
                case .stopped?:
                    _ = controller.stop()
                default:
                    break
                }
            }
        }
        return restored
    }

    @discardableResult
    public func replaceQueueWithMiniPlayerQuickPick() -> Bool {
        defer { touch() }
        let pick = miniPlayerQuickPickName
        let rows = miniPlayerQuickPickVisibleRows
        guard let start = rows.first else {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.emptyPick(pick))
            return false
        }
        let tracks = rows.compactMap { miniPlayerQuickPickTrack($0.trackID) }
        guard tracks.count == rows.count else {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.couldNotPlay(miniPlayerQuickPickTitle(start)))
            return false
        }
        let startName = miniPlayerQuickPickTitle(start)
        let alreadyQueue = MiniPlayerQuickPicks.queueMatchesReplacement(
            queueIDs: controller.queue.map(\.id),
            currentID: currentTrack?.id,
            pickIDs: tracks.map(\.id)
        )
        if alreadyQueue && isPlaying {
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.queueAlreadyPick(pick))
            return false
        }
        let before = controller.queueArrangement()
        let previousState = controller.state
        let replaced = controller.replaceQueue(with: tracks, keepingCurrent: start.trackID)
        let started: Bool
        if start.isCurrent {
            started = isPlaying || resumeCurrentMiniPlayerQuickPickTrack()
        } else {
            started = playFromLibrary(trackID: start.trackID)
        }
        guard started else {
            if replaced {
                _ = restoreMiniPlayerQuickPickQueue(before, previousState: previousState)
            }
            recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.couldNotPlay(startName))
            return false
        }
        if replaced {
            miniPlayerQuickPickQueueBeforeReplace = before
            miniPlayerQuickPickQueueAfterReplace = controller.queueArrangement()
            miniPlayerQuickPickStateBeforeReplace = previousState
            miniPlayerQuickPickReplacePickName = pick
        }
        let resumedAt: TimeInterval? = start.isCurrent && previousState != .playing && controller.currentTime > 0 ? controller.currentTime : nil
        recordMiniPlayerQuickPickStatus(MiniPlayerQuickPicksText.replacedQueue(
            pick,
            start: startName,
            queued: tracks.count - 1,
            resumedAt: resumedAt
        ))
        return true
    }

    public var canUndoMiniPlayerQuickPickReplaceQueue: Bool {
        guard let before = miniPlayerQuickPickQueueBeforeReplace,
              let after = miniPlayerQuickPickQueueAfterReplace else { return false }
        return controller.queueArrangement() == after && before != after
    }

    @discardableResult
    public func undoMiniPlayerQuickPickReplaceQueue() -> Bool {
        defer { touch() }
        guard canUndoMiniPlayerQuickPickReplaceQueue, let before = miniPlayerQuickPickQueueBeforeReplace else { return false }
        let pick = miniPlayerQuickPickReplacePickName ?? miniPlayerQuickPickName
        let restored = restoreMiniPlayerQuickPickQueue(before, previousState: miniPlayerQuickPickStateBeforeReplace)
        clearMiniPlayerQuickPickReplaceUndo()
        recordMiniPlayerQuickPickStatus(restored
            ? MiniPlayerQuickPicksText.restoredQueueBeforeReplace(pick)
            : MiniPlayerQuickPicksText.couldNotRestoreQueueBeforeReplace)
        return restored
    }
}
