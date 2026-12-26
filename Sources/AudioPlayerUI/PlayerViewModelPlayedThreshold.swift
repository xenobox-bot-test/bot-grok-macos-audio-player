import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private func persistPlayedThresholdSettings() {
        playedThresholdStore?.savePlayedThresholdSettings(playedThresholdSettings)
    }

    private func playedThresholdTrack(id trackID: UUID) -> AudioTrack? {
        library.first(where: { $0.id == trackID }) ?? controller.queue.first(where: { $0.id == trackID })
    }

    public var playedThresholdButtonTitle: String {
        playedThresholdSettings.isEnabled ? "Played at \(playedThresholdSettings.defaultPercent)%" : "Played Threshold"
    }

    public var playedThresholdSummaryText: String {
        guard playedThresholdSettings.isEnabled else {
            return "Off. Episodes are marked played only when they finish."
        }
        let scope = playedThresholdSettings.appliesToMusic ? "podcasts and music" : "podcasts"
        let overrides = playedThresholdSettings.showOverrides.count
        let overrideText = overrides == 0 ? "" : ", \(overrides) show override\(overrides == 1 ? "" : "s")"
        return "On for \(scope) at \(playedThresholdSettings.defaultPercent)%\(overrideText)"
    }

    public var playedThresholdCurrentTrackText: String? {
        guard let track = currentTrack else { return nil }
        guard let threshold = PlayedThresholdEngine.effectiveThreshold(for: track, settings: playedThresholdSettings) else {
            if !playedThresholdSettings.isEnabled { return nil }
            return "Auto-mark does not apply to \(track.title)"
        }
        let progress = PlayedThresholdEngine.progressPercent(position: currentTime, duration: duration)
        let status = listeningStatus(for: track.id)
        if status == .played {
            return "\(track.title) is already played"
        }
        return "\(track.title): \(Int(progress.rounded(.down)))% heard, marks played at \(threshold)%"
    }

    public var playedThresholdShows: [LibraryShowGroup] {
        LibraryShowGrouping.groups(from: library + controller.queue.filter { track in !library.contains(where: { $0.id == track.id }) })
            .filter { $0.id != LibraryShowGrouping.pinnedGroupID }
    }

    public var canUndoPlayedThresholdMark: Bool {
        PlayedThresholdEngine.latestUndoableMark(in: playedThresholdSettings) != nil
    }

    public var playedThresholdHistoryNewestFirst: [PlayedThresholdMark] {
        Array(playedThresholdSettings.history.reversed())
    }

    public func playedThresholdHistoryText(for mark: PlayedThresholdMark) -> String {
        PlayedThresholdEngine.summaryText(for: mark)
    }

    public func presentPlayedThreshold() {
        playedThresholdErrorText = nil
        playedThresholdStatusText = nil
        isPlayedThresholdPresented = true
    }

    public func closePlayedThreshold() {
        isPlayedThresholdPresented = false
    }

    public func dismissPlayedThresholdRecoveryWarning() {
        playedThresholdRecoveryWarningText = nil
        touch()
    }

    public func setPlayedThresholdEnabled(_ enabled: Bool) {
        playedThresholdSettings.isEnabled = enabled
        persistPlayedThresholdSettings()
        playedThresholdErrorText = nil
        playedThresholdStatusText = enabled
            ? "Auto-mark played is on at \(playedThresholdSettings.defaultPercent)%"
            : "Auto-mark played is off"
        if enabled {
            evaluatePlayedThresholdForCurrentTrack()
        }
        touch()
    }

    @discardableResult
    public func setPlayedThresholdDefaultPercent(_ percent: Int) -> Bool {
        guard PlayedThresholdSettings.isValidPercent(percent) else {
            playedThresholdStatusText = nil
            playedThresholdErrorText = PlayedThresholdValidationError.percentOutOfRange.message
            touch()
            return false
        }
        playedThresholdSettings.defaultPercent = percent
        persistPlayedThresholdSettings()
        playedThresholdErrorText = nil
        playedThresholdStatusText = "Default played threshold set to \(percent)%"
        evaluatePlayedThresholdForCurrentTrack()
        touch()
        return true
    }

    public func setPlayedThresholdAppliesToMusic(_ applies: Bool) {
        playedThresholdSettings.appliesToMusic = applies
        persistPlayedThresholdSettings()
        playedThresholdErrorText = nil
        playedThresholdStatusText = applies ? "Auto-mark also applies to music" : "Auto-mark applies to podcasts only"
        evaluatePlayedThresholdForCurrentTrack()
        touch()
    }

    @discardableResult
    public func setPlayedThresholdOverride(showKey: String, percent: Int, isEnabled: Bool = true) -> Bool {
        let trimmed = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            playedThresholdStatusText = nil
            playedThresholdErrorText = PlayedThresholdValidationError.emptyShow.message
            touch()
            return false
        }
        guard PlayedThresholdSettings.isValidPercent(percent) else {
            playedThresholdStatusText = nil
            playedThresholdErrorText = PlayedThresholdValidationError.percentOutOfRange.message
            touch()
            return false
        }
        guard let show = playedThresholdShows.first(where: { $0.id == trimmed }) else {
            playedThresholdStatusText = nil
            playedThresholdErrorText = "That show is no longer in the library"
            touch()
            return false
        }
        playedThresholdSettings = PlayedThresholdEngine.settingOverride(
            showKey: trimmed,
            showName: show.title,
            percent: percent,
            isEnabled: isEnabled,
            in: playedThresholdSettings
        )
        persistPlayedThresholdSettings()
        playedThresholdErrorText = nil
        playedThresholdStatusText = isEnabled
            ? "\(show.title) marks played at \(percent)%"
            : "\(show.title) is excluded from auto-mark"
        evaluatePlayedThresholdForCurrentTrack()
        touch()
        return true
    }

    @discardableResult
    public func removePlayedThresholdOverride(showKey: String) -> Bool {
        guard playedThresholdSettings.showOverrides.contains(where: { $0.showKey == showKey }) else {
            playedThresholdStatusText = nil
            playedThresholdErrorText = "That show has no override"
            touch()
            return false
        }
        playedThresholdSettings = PlayedThresholdEngine.removingOverride(showKey: showKey, in: playedThresholdSettings)
        persistPlayedThresholdSettings()
        playedThresholdErrorText = nil
        playedThresholdStatusText = "Removed show override"
        evaluatePlayedThresholdForCurrentTrack()
        touch()
        return true
    }

    @discardableResult
    public func undoPlayedThresholdMark(markID: UUID? = nil) -> Bool {
        let target: PlayedThresholdMark?
        if let markID {
            target = playedThresholdSettings.history.first { $0.id == markID }
            if target == nil {
                playedThresholdStatusText = nil
                playedThresholdErrorText = PlayedThresholdValidationError.unknownMark.message
                touch()
                return false
            }
        } else {
            target = PlayedThresholdEngine.latestUndoableMark(in: playedThresholdSettings)
        }
        guard let mark = target else {
            playedThresholdStatusText = nil
            playedThresholdErrorText = PlayedThresholdValidationError.nothingToUndo.message
            touch()
            return false
        }
        guard !mark.wasUndone else {
            playedThresholdStatusText = nil
            playedThresholdErrorText = PlayedThresholdValidationError.alreadyUndone.message
            touch()
            return false
        }
        guard playedThresholdTrack(id: mark.trackID) != nil else {
            playedThresholdStatusText = nil
            playedThresholdErrorText = PlayedThresholdValidationError.trackMissing.message
            touch()
            return false
        }
        applyListeningStatusKeepingResumePosition(mark.previousStatus, for: mark.trackID)
        playedThresholdSettings = PlayedThresholdEngine.markingUndone(markID: mark.id, in: playedThresholdSettings)
        playedThresholdSuppressedTrackID = mark.trackID
        persistPlayedThresholdSettings()
        playedThresholdErrorText = nil
        playedThresholdStatusText = "Restored \(mark.trackTitle) to \(mark.previousStatus.title.lowercased())"
        touch()
        return true
    }

    public func clearPlayedThresholdHistory() {
        guard !playedThresholdSettings.history.isEmpty else {
            playedThresholdStatusText = "Auto-mark history is already empty"
            touch()
            return
        }
        playedThresholdSettings.history = []
        persistPlayedThresholdSettings()
        playedThresholdErrorText = nil
        playedThresholdStatusText = "Cleared auto-mark history"
        touch()
    }

    func evaluatePlayedThresholdForCurrentTrack() {
        guard playedThresholdSettings.isEnabled,
              let track = currentTrack,
              controller.duration > 0 else { return }
        if let suppressed = playedThresholdSuppressedTrackID, suppressed != track.id {
            playedThresholdSuppressedTrackID = nil
        }
        guard playedThresholdSuppressedTrackID != track.id else { return }
        let decision = PlayedThresholdEngine.decision(
            for: track,
            position: controller.currentTime,
            duration: controller.duration,
            currentStatus: listeningStatus(for: track.id),
            settings: playedThresholdSettings
        )
        guard decision.shouldMark, let threshold = decision.thresholdPercent else { return }
        let previous = listeningStatus(for: track.id)
        applyListeningStatusKeepingResumePosition(.played, for: track.id)
        let mark = PlayedThresholdMark(
            trackID: track.id,
            trackTitle: track.title,
            showName: ShowIdentity.name(for: track),
            previousStatus: previous,
            markedAt: currentDate(),
            positionSeconds: controller.currentTime,
            durationSeconds: controller.duration,
            thresholdPercent: threshold
        )
        playedThresholdSettings = PlayedThresholdEngine.recording(mark, in: playedThresholdSettings)
        persistPlayedThresholdSettings()
        playedThresholdErrorText = nil
        playedThresholdStatusText = "Marked \(track.title) played at \(Int(decision.progressPercent.rounded(.down)))%"
    }

    func dropPlayedThresholdHistoryForTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = PlayedThresholdEngine.droppingHistory(forMissingTrackIDs: present, in: playedThresholdSettings)
        guard kept != playedThresholdSettings else { return }
        playedThresholdSettings = kept
        persistPlayedThresholdSettings()
    }
}
