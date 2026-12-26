import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    private func miniPlayerHistoryKnownTracks() -> [UUID: AudioTrack] {
        var known: [UUID: AudioTrack] = [:]
        for track in library + controller.queue where known[track.id] == nil {
            known[track.id] = track
        }
        return known
    }

    private func miniPlayerHistoryDuration(of track: AudioTrack) -> TimeInterval {
        if currentTrack?.id == track.id, controller.duration > 0 { return controller.duration }
        return track.duration
    }

    public var miniPlayerHistoryRows: [MiniPlayerHistoryRow] {
        let known = miniPlayerHistoryKnownTracks()
        return listeningHistory.compactMap { entry -> MiniPlayerHistoryRow? in
            guard let track = known[entry.trackID] else { return nil }
            let isCurrent = isMiniPlayerHistoryTrackLoaded(track.id)
            let duration = miniPlayerHistoryDuration(of: track)
            let progress = MiniPlayerListeningHistory.progress(
                status: listeningStatus(for: track.id),
                savedPosition: controller.resumeStore?.position(for: track.id),
                currentPosition: miniPlayerHistoryCurrentPosition(isCurrent: isCurrent),
                duration: duration
            )
            return MiniPlayerHistoryRow(
                trackID: track.id,
                title: track.title,
                show: MiniPlayerListeningHistory.showName(album: track.album, artist: track.artist),
                playCount: entry.playCount,
                lastPlayedAt: entry.lastPlayedAt,
                duration: duration,
                progress: progress,
                isCurrent: isCurrent
            )
        }
    }

    private func miniPlayerHistoryCurrentPosition(isCurrent: Bool) -> TimeInterval? {
        guard isCurrent else { return nil }
        guard state == .stopped, controller.currentTime <= 0, let trackID = currentTrack?.id else {
            return controller.currentTime
        }
        return controller.resumeStore?.position(for: trackID) ?? controller.currentTime
    }

    private func isMiniPlayerHistoryTrackLoaded(_ trackID: UUID) -> Bool {
        currentTrack?.id == trackID && (isPlaying || controller.currentTime > 0 || controller.duration > 0)
    }

    public var miniPlayerHistoryVisibleRows: [MiniPlayerHistoryRow] {
        MiniPlayerListeningHistory.visibleRows(miniPlayerHistoryRows, filter: miniPlayerHistoryFilter, query: miniPlayerHistoryQuery)
    }

    public var miniPlayerHistoryFilters: [MiniPlayerHistoryFilter] {
        MiniPlayerHistoryFilter.allCases
    }

    public var miniPlayerHistoryUnfinishedCount: Int {
        MiniPlayerListeningHistory.unfinishedCount(miniPlayerHistoryRows)
    }

    public var miniPlayerHistoryBadgeText: String {
        MiniPlayerListeningHistory.badgeText(total: miniPlayerHistoryRows.count, unfinished: miniPlayerHistoryUnfinishedCount)
    }

    public var miniPlayerHistoryIsHighlighted: Bool {
        miniPlayerHistoryUnfinishedCount > 0
    }

    public var miniPlayerHistoryButtonHelp: String {
        let rows = miniPlayerHistoryRows
        guard !rows.isEmpty else { return MiniPlayerListeningHistoryText.title }
        return "\(MiniPlayerListeningHistoryText.title), \(miniPlayerHistorySummaryText)"
    }

    public var miniPlayerHistorySummaryText: String {
        MiniPlayerListeningHistory.summaryText(
            total: miniPlayerHistoryRows.count,
            unfinished: miniPlayerHistoryUnfinishedCount,
            visible: miniPlayerHistoryVisibleRows.count,
            filter: miniPlayerHistoryFilter,
            query: miniPlayerHistoryQuery
        )
    }

    public var miniPlayerHistoryCanClear: Bool {
        !listeningHistory.isEmpty
    }

    public func isMiniPlayerHistoryFilterSelected(_ filter: MiniPlayerHistoryFilter) -> Bool {
        miniPlayerHistoryFilter == filter
    }

    public func miniPlayerHistoryFilterTitle(_ filter: MiniPlayerHistoryFilter) -> String {
        switch filter {
        case .all: return "\(filter.title) (\(miniPlayerHistoryRows.count))"
        case .unfinished: return "\(filter.title) (\(miniPlayerHistoryUnfinishedCount))"
        }
    }

    public func miniPlayerHistoryTitle(_ row: MiniPlayerHistoryRow) -> String {
        MiniPlayerListeningHistory.displayTitle(show: row.show, title: row.title)
    }

    public func miniPlayerHistoryProgressText(_ row: MiniPlayerHistoryRow) -> String {
        MiniPlayerListeningHistory.progressText(row)
    }

    public func miniPlayerHistoryRecencyText(_ row: MiniPlayerHistoryRow) -> String {
        MiniPlayerListeningHistory.recencyText(row, now: currentDate())
    }

    public func miniPlayerHistoryFraction(_ row: MiniPlayerHistoryRow) -> Double {
        MiniPlayerListeningHistory.fraction(row)
    }

    public func miniPlayerHistoryResumeTitle(_ row: MiniPlayerHistoryRow) -> String {
        MiniPlayerListeningHistory.resumeActionTitle(row, isPlaying: isPlaying)
    }

    public func canStartOverMiniPlayerHistoryRow(_ row: MiniPlayerHistoryRow) -> Bool {
        row.resumePosition != nil || (row.isCurrent && controller.currentTime > 0)
    }

    var miniPlayerHistorySignature: String {
        MiniPlayerListeningHistory.signature(
            currentTrackID: currentTrack?.id,
            filter: miniPlayerHistoryFilter,
            query: miniPlayerHistoryQuery,
            rows: miniPlayerHistoryRows
        )
    }

    public var miniPlayerHistoryStatusText: String? {
        guard let status = storedMiniPlayerHistoryStatus else { return nil }
        guard status.signature == miniPlayerHistorySignature else { return nil }
        return status.text
    }

    func recordMiniPlayerHistoryStatus(_ text: String) {
        storedMiniPlayerHistoryStatus = (miniPlayerHistorySignature, text)
    }

    public func dismissMiniPlayerHistoryStatus() {
        guard storedMiniPlayerHistoryStatus != nil else { return }
        storedMiniPlayerHistoryStatus = nil
        touch()
    }

    @discardableResult
    public func selectMiniPlayerHistoryFilter(_ filter: MiniPlayerHistoryFilter) -> Bool {
        defer { touch() }
        guard miniPlayerHistoryFilter != filter else { return false }
        miniPlayerHistoryFilter = filter
        storedMiniPlayerHistoryStatus = nil
        return true
    }

    private func miniPlayerHistoryRow(for trackID: UUID) -> MiniPlayerHistoryRow? {
        miniPlayerHistoryRows.first { $0.trackID == trackID }
    }

    @discardableResult
    public func resumeMiniPlayerHistoryTrack(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerHistoryRow(for: trackID) else { return false }
        let name = miniPlayerHistoryTitle(row)
        if row.isCurrent {
            if isPlaying {
                recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.alreadyPlaying(name))
                return true
            }
            let stoppedPosition: TimeInterval? = state == .stopped && controller.currentTime <= 0 ? row.resumePosition : nil
            _ = togglePlayPause()
            guard isPlaying else {
                recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.couldNotPlay(name))
                return false
            }
            if let position = stoppedPosition, abs(controller.currentTime - position) > 0.5 {
                _ = seek(to: position)
            }
            if let position = stoppedPosition {
                recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.resumed(name, at: controller.currentTime > 0 ? controller.currentTime : position))
            } else if controller.currentTime > 0 {
                recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.resumed(name, at: controller.currentTime))
            } else {
                recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.started(name))
            }
            return true
        }
        guard playFromLibrary(trackID: trackID) else {
            recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.couldNotPlay(name))
            return false
        }
        if let position = row.resumePosition, abs(controller.currentTime - position) > 1, seek(to: position) {
            recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.resumed(name, at: position))
        } else if controller.currentTime > 0 {
            recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.resumed(name, at: controller.currentTime))
        } else {
            recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.started(name))
        }
        return true
    }

    @discardableResult
    public func startOverMiniPlayerHistoryTrack(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerHistoryRow(for: trackID) else { return false }
        let name = miniPlayerHistoryTitle(row)
        if !row.isCurrent {
            guard playFromLibrary(trackID: trackID) else {
                recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.couldNotPlay(name))
                return false
            }
        }
        guard seek(to: 0) else {
            recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.couldNotPlay(name))
            return false
        }
        controller.resumeStore?.remove(trackID: trackID)
        if !isPlaying {
            _ = togglePlayPause()
        }
        recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.startedOver(name))
        return true
    }

    @discardableResult
    public func removeMiniPlayerHistoryTrack(_ trackID: UUID) -> Bool {
        defer { touch() }
        guard let row = miniPlayerHistoryRow(for: trackID) else { return false }
        let name = miniPlayerHistoryTitle(row)
        guard removeFromListeningHistory(trackID: trackID) else { return false }
        recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.removed(name))
        return true
    }

    @discardableResult
    public func clearMiniPlayerHistory() -> Int {
        defer { touch() }
        let removed = clearListeningHistory()
        guard removed > 0 else { return 0 }
        recordMiniPlayerHistoryStatus(MiniPlayerListeningHistoryText.cleared(removed))
        return removed
    }
}
