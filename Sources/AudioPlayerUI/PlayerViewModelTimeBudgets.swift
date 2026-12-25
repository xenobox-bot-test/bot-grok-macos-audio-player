import Foundation
import AudioPlayerCore

public struct TimeBudgetEditorTarget: Identifiable, Equatable {
    public let id: UUID
    public let existingPresetID: UUID?

    public init(existingPresetID: UUID? = nil) {
        self.id = existingPresetID ?? UUID()
        self.existingPresetID = existingPresetID
    }
}

extension PlayerViewModel {
    func persistTimeBudgetPresets() {
        libraryStore?.saveTimeBudgetPresets(timeBudgetPresets)
    }

    public var totalTimeBudgetPresetCount: Int {
        timeBudgetPresets.count
    }

    public var timeBudgetsSidebarTitle: String {
        totalTimeBudgetPresetCount == 0 ? "Time Budgets" : "Time Budgets (\(totalTimeBudgetPresetCount))"
    }

    public var orderedTimeBudgetPresets: [TimeBudgetPreset] {
        TimeBudgetPresetLog.ordered(timeBudgetPresets)
    }

    public func timeBudgetPreset(id: UUID) -> TimeBudgetPreset? {
        timeBudgetPresets.first { $0.id == id }
    }

    public func timeBudgetTrack(id: UUID) -> AudioTrack? {
        if let track = library.first(where: { $0.id == id }) {
            return track
        }
        return controller.playlist.tracks.first(where: { $0.id == id })
    }

    public func timeBudgetTrackTitle(for item: TimeBudgetPlanItem) -> String {
        guard let track = timeBudgetTrack(id: item.trackID) else {
            return "Unknown Track"
        }
        return displayTitle(for: track)
    }

    public var timeBudgetCandidateTracks: [AudioTrack] {
        let baseTracks: [AudioTrack]
        switch activeTimeBudgetSource {
        case .listenLater:
            baseTracks = listenLaterTracks
        case .unplayedAndInProgress:
            baseTracks = library.filter {
                let status = listeningStatus(for: $0.id)
                return status == .unplayed || status == .inProgress
            }
        case .unplayedOnly:
            baseTracks = library.filter { listeningStatus(for: $0.id) == .unplayed }
        case .inProgressOnly:
            baseTracks = library.filter { listeningStatus(for: $0.id) == .inProgress }
        case .allLibrary:
            baseTracks = library
        }
        return baseTracks.filter { !isTrackHidden($0.id) && !isFailedTrack($0.id) }
    }

    public var currentTimeBudgetPlan: TimeBudgetPlan {
        let candidates = timeBudgetCandidateTracks.map { track in
            TimeBudgetCandidate(
                trackID: track.id,
                rawDuration: track.duration,
                playbackRate: playbackRateWhenPlayed(track).value,
                inProgress: listeningStatus(for: track.id) == .inProgress
            )
        }
        return TimeBudgetPlanner.buildPlan(
            candidates: candidates,
            budgetMinutes: activeTimeBudgetMinutes,
            overflowMinutes: activeTimeBudgetOverflowMinutes,
            strategy: activeTimeBudgetStrategy,
            useEffectivePlaybackSpeed: activeTimeBudgetUseEffectiveSpeed,
            maxTracks: activeTimeBudgetMaxTracks
        )
    }

    @discardableResult
    public func selectTimeBudgets() -> Bool {
        isTimeBudgetsSelected = true
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        touch()
        return true
    }

    public func clearTimeBudgetStatus() {
        timeBudgetStatusText = nil
        timeBudgetErrorText = nil
        touch()
    }

    public func openTimeBudgetEditor(existingPresetID: UUID? = nil) {
        timeBudgetErrorText = nil
        timeBudgetEditorTarget = TimeBudgetEditorTarget(existingPresetID: existingPresetID)
        touch()
    }

    @discardableResult
    public func applyTimeBudgetPreset(id: UUID) -> Bool {
        guard let preset = timeBudgetPreset(id: id) else {
            timeBudgetErrorText = TimeBudgetError.presetNotFound.message
            touch()
            return false
        }
        activeTimeBudgetMinutes = preset.budgetMinutes
        activeTimeBudgetOverflowMinutes = preset.overflowMinutes
        activeTimeBudgetSource = preset.source
        activeTimeBudgetStrategy = preset.strategy
        activeTimeBudgetUseEffectiveSpeed = preset.useEffectivePlaybackSpeed
        activeTimeBudgetMaxTracks = preset.maxTracks
        timeBudgetErrorText = nil
        timeBudgetStatusText = "Loaded preset \(preset.name)"
        touch()
        return true
    }

    @discardableResult
    public func createTimeBudgetPreset(
        name: String,
        budgetMinutes: Int,
        overflowMinutes: Int = 0,
        source: TimeBudgetSource = .unplayedAndInProgress,
        strategy: TimeBudgetStrategy = .bestFit,
        useEffectivePlaybackSpeed: Bool = true,
        maxTracks: Int? = nil
    ) -> UUID? {
        switch TimeBudgetPresetLog.create(
            in: timeBudgetPresets,
            name: name,
            budgetMinutes: budgetMinutes,
            overflowMinutes: overflowMinutes,
            source: source,
            strategy: strategy,
            useEffectivePlaybackSpeed: useEffectivePlaybackSpeed,
            maxTracks: maxTracks,
            now: currentDate()
        ) {
        case .success(let result):
            timeBudgetPresets = result.presets
            persistTimeBudgetPresets()
            timeBudgetErrorText = nil
            timeBudgetStatusText = "Saved preset \(result.preset.name)"
            touch()
            return result.preset.id
        case .failure(let error):
            timeBudgetErrorText = error.message
            touch()
            return nil
        }
    }

    @discardableResult
    public func saveCurrentTimeBudgetAsPreset(name: String) -> UUID? {
        createTimeBudgetPreset(
            name: name,
            budgetMinutes: activeTimeBudgetMinutes,
            overflowMinutes: activeTimeBudgetOverflowMinutes,
            source: activeTimeBudgetSource,
            strategy: activeTimeBudgetStrategy,
            useEffectivePlaybackSpeed: activeTimeBudgetUseEffectiveSpeed,
            maxTracks: activeTimeBudgetMaxTracks
        )
    }

    @discardableResult
    public func updateTimeBudgetPreset(
        id: UUID,
        name: String,
        budgetMinutes: Int,
        overflowMinutes: Int,
        source: TimeBudgetSource,
        strategy: TimeBudgetStrategy,
        useEffectivePlaybackSpeed: Bool,
        maxTracks: Int?
    ) -> Bool {
        switch TimeBudgetPresetLog.update(
            in: timeBudgetPresets,
            id: id,
            name: name,
            budgetMinutes: budgetMinutes,
            overflowMinutes: overflowMinutes,
            source: source,
            strategy: strategy,
            useEffectivePlaybackSpeed: useEffectivePlaybackSpeed,
            maxTracks: maxTracks,
            now: currentDate()
        ) {
        case .success(let result):
            timeBudgetPresets = result.presets
            persistTimeBudgetPresets()
            timeBudgetErrorText = nil
            timeBudgetStatusText = "Updated preset \(result.preset.name)"
            touch()
            return true
        case .failure(let error):
            timeBudgetErrorText = error.message
            touch()
            return false
        }
    }

    @discardableResult
    public func deleteTimeBudgetPreset(id: UUID) -> Bool {
        let removedName = timeBudgetPreset(id: id)?.name
        switch TimeBudgetPresetLog.remove(from: timeBudgetPresets, id: id) {
        case .success(let updated):
            timeBudgetPresets = updated
            persistTimeBudgetPresets()
            timeBudgetErrorText = nil
            if let removedName {
                timeBudgetStatusText = "Deleted preset \(removedName)"
            }
            touch()
            return true
        case .failure(let error):
            timeBudgetErrorText = error.message
            touch()
            return false
        }
    }

    @discardableResult
    public func installBuiltInTimeBudgetPresets() -> Int {
        let starters = TimeBudgetPresetLog.builtInPresets(now: currentDate())
        var updated = timeBudgetPresets
        var added = 0
        for preset in starters {
            if case .success(let result) = TimeBudgetPresetLog.create(
                in: updated,
                name: preset.name,
                budgetMinutes: preset.budgetMinutes,
                overflowMinutes: preset.overflowMinutes,
                source: preset.source,
                strategy: preset.strategy,
                useEffectivePlaybackSpeed: preset.useEffectivePlaybackSpeed,
                maxTracks: preset.maxTracks,
                now: currentDate()
            ) {
                updated = result.presets
                added += 1
            }
        }
        if added > 0 {
            timeBudgetPresets = updated
            persistTimeBudgetPresets()
            timeBudgetErrorText = nil
            timeBudgetStatusText = added == 1 ? "Added 1 starter preset" : "Added \(added) starter presets"
        } else {
            timeBudgetErrorText = nil
            timeBudgetStatusText = "All starter time budgets are already saved"
        }
        touch()
        return added
    }

    @discardableResult
    public func playTimeBudgetPlan() -> Bool {
        let plan = currentTimeBudgetPlan
        guard let first = plan.items.first else {
            timeBudgetErrorText = TimeBudgetError.noTracksFit.message
            touch()
            return false
        }
        let started = playFromLibrary(trackID: first.trackID)
        guard started else { return false }
        var queued = 0
        for item in plan.items.dropFirst() {
            if let track = timeBudgetTrack(id: item.trackID),
               !controller.queue.contains(where: { $0.id == track.id }),
               controller.enqueue(track) {
                queued += 1
            }
        }
        timeBudgetErrorText = nil
        let totalCount = 1 + queued
        timeBudgetStatusText = totalCount == 1
            ? "Playing 1 planned episode"
            : "Playing planned session (\(totalCount) episodes)"
        touch()
        return true
    }

    @discardableResult
    public func appendTimeBudgetPlanToQueue() -> Int {
        let plan = currentTimeBudgetPlan
        guard !plan.items.isEmpty else {
            timeBudgetErrorText = TimeBudgetError.noTracksFit.message
            touch()
            return 0
        }
        var added = 0
        for item in plan.items {
            if let track = timeBudgetTrack(id: item.trackID),
               !controller.queue.contains(where: { $0.id == track.id }),
               controller.enqueue(track) {
                added += 1
            }
        }
        timeBudgetErrorText = nil
        if added == 0 {
            timeBudgetStatusText = "All planned episodes are already in Up Next"
        } else {
            timeBudgetStatusText = added == 1 ? "Added 1 planned episode to Up Next" : "Added \(added) planned episodes to Up Next"
        }
        touch()
        return added
    }
}
