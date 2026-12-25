import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var episodeSpeedOverrideRows: [EpisodeSpeedOverrideRow] {
        EpisodeSpeedOverrideLog.rows(
            overrides: episodeSpeedOverrides,
            tracks: library + controller.queue,
            title: { [self] track in displayTitle(for: track) },
            showRate: { [self] track in rememberedSpeed(for: track)?.value }
        )
    }

    public var visibleEpisodeSpeedOverrideRows: [EpisodeSpeedOverrideRow] {
        EpisodeSpeedOverrideLog.matching(search: episodeSpeedOverrideSearchText, in: episodeSpeedOverrideRows)
    }

    public var episodeSpeedOverrideSummaryText: String {
        let total = episodeSpeedOverrideRows.count
        let shown = visibleEpisodeSpeedOverrideRows.count
        let summary = EpisodeSpeedOverrideLog.summaryText(count: total)
        guard shown != total else { return summary }
        return "Showing \(shown) of \(summary)"
    }

    public var episodeSpeedOverridesEmptyText: String {
        if episodeSpeedOverrideRows.isEmpty {
            return "No episode speeds yet. Save a speed for the playing episode to keep it apart from its show"
        }
        return "No episode speeds match the search"
    }

    public var episodeSpeedOverridesButtonTitle: String {
        let count = episodeSpeedOverrideRows.count
        return count == 0 ? "Episode Speeds" : "Episode Speeds (\(count))"
    }

    public var currentTrackEpisodeSpeedOverride: PlaybackRate? {
        guard let id = currentTrack?.id else { return nil }
        return EpisodeSpeedOverrideLog.rate(for: id, in: episodeSpeedOverrides)
    }

    public var currentTrackHasEpisodeSpeedOverride: Bool {
        currentTrackEpisodeSpeedOverride != nil
    }

    public var canSaveCurrentSpeedForCurrentEpisode: Bool {
        guard currentTrack != nil else { return false }
        return currentTrackEpisodeSpeedOverride != controller.rate
    }

    public var saveSpeedForCurrentEpisodeTitle: String {
        guard let track = currentTrack else { return "Save speed for this episode" }
        return "Save \(TimeFormatting.rateLabel(controller.rate)) for \(displayTitle(for: track)) only"
    }

    public var clearSpeedForCurrentEpisodeTitle: String {
        guard let track = currentTrack else { return "Remove episode speed" }
        return "Remove episode speed for \(displayTitle(for: track))"
    }

    public var episodeSpeedOverrideBadgeText: String? {
        guard let rate = currentTrackEpisodeSpeedOverride else { return nil }
        return "Episode \(TimeFormatting.rateLabel(rate))"
    }

    public var episodeSpeedStatusText: String? {
        guard let track = currentTrack, let rate = currentTrackEpisodeSpeedOverride else { return nil }
        let title = displayTitle(for: track)
        if rate == controller.rate {
            return "\(title) plays at its own speed \(TimeFormatting.rateLabel(rate))"
        }
        return "\(title) has its own speed \(TimeFormatting.rateLabel(rate))"
    }

    public func episodeSpeedOverride(for trackID: UUID) -> PlaybackRate? {
        EpisodeSpeedOverrideLog.rate(for: trackID, in: episodeSpeedOverrides)
    }

    public func effectiveRememberedSpeed(for track: AudioTrack) -> PlaybackRate? {
        episodeSpeedOverride(for: track.id) ?? rememberedSpeed(for: track)
    }

    public func episodeSpeedDetailText(_ row: EpisodeSpeedOverrideRow) -> String {
        EpisodeSpeedOverrideLog.detailText(for: row)
    }

    public func episodeSpeedRateText(_ row: EpisodeSpeedOverrideRow) -> String {
        EpisodeSpeedOverrideLog.rateText(row.rate)
    }

    public func presentEpisodeSpeedOverrides() {
        isEpisodeSpeedOverridesPresented = true
        episodeSpeedOverrideErrorText = nil
        episodeSpeedOverrideStatusText = nil
    }

    public func closeEpisodeSpeedOverrides() {
        isEpisodeSpeedOverridesPresented = false
    }

    @discardableResult
    public func saveCurrentSpeedForCurrentEpisode() -> Bool {
        guard let track = currentTrack else {
            return failEpisodeSpeedOverride(.noTrackLoaded)
        }
        let saved = setEpisodeSpeedOverride(controller.rate.value, for: track.id)
        if saved {
            restoreDefaultSpeedAfterSavingEpisodeSpeed()
        }
        return saved
    }

    @discardableResult
    public func setEpisodeSpeedOverride(_ rate: Float, for trackID: UUID) -> Bool {
        guard let track = trackForEpisodeSpeed(trackID) else {
            return failEpisodeSpeedOverride(.trackMissing)
        }
        guard EpisodeSpeedOverrideLog.isValid(rate) else {
            return failEpisodeSpeedOverride(.invalidRate)
        }
        if let existing = episodeSpeedOverride(for: trackID), existing == PlaybackRate(rate) {
            episodeSpeedOverrideErrorText = nil
            episodeSpeedOverrideStatusText = "\(displayTitle(for: track)) already uses \(EpisodeSpeedOverrideLog.rateText(rate))"
            touch()
            return false
        }
        episodeSpeedOverrides = EpisodeSpeedOverrideLog.setting(rate, for: trackID, in: episodeSpeedOverrides)
        persistEpisodeSpeedOverrides()
        if currentTrack?.id == trackID {
            applyEpisodeSpeedOverrideToCurrentTrack()
        }
        episodeSpeedOverrideErrorText = nil
        episodeSpeedOverrideStatusText = EpisodeSpeedOverrideLog.savedStatusText(title: displayTitle(for: track), rate: rate)
        touch()
        return true
    }

    @discardableResult
    public func clearEpisodeSpeedOverride(for trackID: UUID) -> Bool {
        guard episodeSpeedOverride(for: trackID) != nil else {
            return failEpisodeSpeedOverride(.overrideMissing)
        }
        let title = trackForEpisodeSpeed(trackID).map { displayTitle(for: $0) } ?? "episode"
        episodeSpeedOverrides = EpisodeSpeedOverrideLog.removing(trackID: trackID, from: episodeSpeedOverrides)
        persistEpisodeSpeedOverrides()
        if currentTrack?.id == trackID {
            applyEpisodeSpeedOverrideToCurrentTrack()
        }
        episodeSpeedOverrideErrorText = nil
        episodeSpeedOverrideStatusText = EpisodeSpeedOverrideLog.removedStatusText(title: title)
        touch()
        return true
    }

    @discardableResult
    public func clearSpeedForCurrentEpisode() -> Bool {
        guard let track = currentTrack else {
            return failEpisodeSpeedOverride(.noTrackLoaded)
        }
        return clearEpisodeSpeedOverride(for: track.id)
    }

    @discardableResult
    public func clearAllEpisodeSpeedOverrides() -> Bool {
        guard !episodeSpeedOverrides.isEmpty else {
            return failEpisodeSpeedOverride(.nothingToClear)
        }
        let count = episodeSpeedOverrides.count
        episodeSpeedOverrides = []
        persistEpisodeSpeedOverrides()
        applyEpisodeSpeedOverrideToCurrentTrack()
        episodeSpeedOverrideErrorText = nil
        episodeSpeedOverrideStatusText = count == 1 ? "Cleared 1 episode speed" : "Cleared \(count) episode speeds"
        touch()
        return true
    }

    @discardableResult
    public func playEpisodeSpeedOverrideTrack(_ trackID: UUID) -> Bool {
        guard trackForEpisodeSpeed(trackID) != nil else {
            return failEpisodeSpeedOverride(.trackMissing)
        }
        guard playFromLibrary(trackID: trackID) else {
            episodeSpeedOverrideErrorText = "Could not play that episode"
            episodeSpeedOverrideStatusText = nil
            touch()
            return false
        }
        episodeSpeedOverrideErrorText = nil
        episodeSpeedOverrideStatusText = nil
        touch()
        return true
    }

    func noteManualRateChangeForEpisodeSpeedOverride() {
        guard let track = currentTrack, episodeSpeedOverride(for: track.id) != nil else { return }
        let rate = controller.rate
        guard episodeSpeedOverride(for: track.id) != rate else { return }
        episodeSpeedOverrides = EpisodeSpeedOverrideLog.setting(rate.value, for: track.id, in: episodeSpeedOverrides)
        persistEpisodeSpeedOverrides()
    }

    func applyEpisodeSpeedOverrideToCurrentTrack() {
        let target = currentTrack.flatMap { effectiveRememberedSpeed(for: $0) } ?? defaultPlaybackRate
        guard controller.rate != target else { return }
        controller.setRate(target.value)
    }

    func dropEpisodeSpeedOverridesForTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = EpisodeSpeedOverrideLog.keeping(trackIDs: present, in: episodeSpeedOverrides)
        guard kept != episodeSpeedOverrides else { return }
        episodeSpeedOverrides = kept
        persistEpisodeSpeedOverrides()
    }

    private func trackForEpisodeSpeed(_ trackID: UUID) -> AudioTrack? {
        library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID }
    }

    private func failEpisodeSpeedOverride(_ error: EpisodeSpeedOverrideError) -> Bool {
        episodeSpeedOverrideErrorText = error.message
        episodeSpeedOverrideStatusText = nil
        touch()
        return false
    }

    private func persistEpisodeSpeedOverrides() {
        libraryStore?.saveEpisodeSpeedOverrides(episodeSpeedOverrides)
    }
}
