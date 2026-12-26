import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var launchPlaybackButtonTitle: String {
        launchPlaybackSettings.behavior == .doNothing ? "Launch Playback" : "Launch: \(launchPlaybackSettings.behavior.title)"
    }

    public var launchPlaybackSummaryText: String {
        launchPlaybackSettings.summary
    }

    public var isLaunchPlaybackEnabled: Bool {
        launchPlaybackSettings.behavior != .doNothing
    }

    var launchPlaybackCandidates: [LaunchPlaybackCandidate] {
        var lastPlayed: [UUID: Date] = [:]
        for entry in listeningHistory where lastPlayed[entry.trackID] == nil {
            lastPlayed[entry.trackID] = entry.lastPlayedAt
        }
        var seen = Set<UUID>()
        var result: [LaunchPlaybackCandidate] = []
        for track in library + controller.queue where seen.insert(track.id).inserted {
            result.append(LaunchPlaybackCandidate(
                id: track.id,
                title: displayTitle(for: track),
                kind: track.kind,
                status: listeningStatus(for: track.id),
                lastPlayedAt: lastPlayed[track.id],
                savedPosition: controller.resumeStore?.position(for: track.id)
            ))
        }
        return result
    }

    public var launchPlaybackOrderedCandidates: [LaunchPlaybackCandidate] {
        LaunchPlaybackPlanner.orderedCandidates(
            launchPlaybackCandidates,
            settings: launchPlaybackSettings,
            hiddenTrackIDs: hiddenTrackIDs
        )
    }

    public var launchPlaybackPreviewText: String {
        guard isLaunchPlaybackEnabled else { return "Launch Playback is off, so nothing is restored at launch" }
        guard let first = launchPlaybackOrderedCandidates.first else {
            return launchPlaybackSettings.source == .lastPlayed
                ? "No previously played track matches these options"
                : "No in-progress track matches these options"
        }
        let startsAtBeginning = launchPlaybackSettings.position == .beginning
        let position = startsAtBeginning ? 0 : (first.savedPosition ?? 0)
        let action = launchPlaybackSettings.behavior == .startPlaying ? "Starts playing" : "Loads paused"
        let place = startsAtBeginning ? "from the beginning" : "at \(LaunchPlaybackPlanner.positionText(position))"
        return "\(action) \(first.title) \(place) at launch"
    }

    public var launchPlaybackCandidateRows: [LaunchPlaybackCandidate] {
        Array(launchPlaybackOrderedCandidates.prefix(5))
    }

    public func launchPlaybackRowText(_ candidate: LaunchPlaybackCandidate) -> String {
        var parts = [candidate.title, candidate.status.title]
        if let position = candidate.savedPosition, position > 0 {
            parts.append("saved at \(LaunchPlaybackPlanner.positionText(position))")
        }
        return parts.joined(separator: ", ")
    }

    public func presentLaunchPlayback() {
        isLaunchPlaybackPresented = true
    }

    public func closeLaunchPlayback() {
        isLaunchPlaybackPresented = false
    }

    @discardableResult
    public func setLaunchPlaybackBehavior(_ behavior: LaunchPlaybackBehavior) -> Bool {
        guard launchPlaybackSettings.behavior != behavior else { return false }
        launchPlaybackSettings.behavior = behavior
        launchPlaybackErrorText = nil
        switch behavior {
        case .doNothing:
            launchPlaybackStatusText = "Nothing is restored at launch"
        case .loadPaused:
            launchPlaybackStatusText = "The chosen track is loaded paused at launch"
        case .startPlaying:
            launchPlaybackStatusText = "The chosen track starts playing at launch"
        }
        persistLaunchPlaybackSettings()
        touch()
        return true
    }

    @discardableResult
    public func setLaunchPlaybackSource(_ source: LaunchPlaybackSource) -> Bool {
        guard launchPlaybackSettings.source != source else { return false }
        launchPlaybackSettings.source = source
        launchPlaybackErrorText = nil
        launchPlaybackStatusText = source == .lastPlayed ? "Launch restores the last played track" : "Launch restores the most recent in-progress track"
        persistLaunchPlaybackSettings()
        touch()
        return true
    }

    @discardableResult
    public func setLaunchPlaybackPosition(_ position: LaunchPlaybackPosition) -> Bool {
        guard launchPlaybackSettings.position != position else { return false }
        launchPlaybackSettings.position = position
        launchPlaybackErrorText = nil
        launchPlaybackStatusText = position == .savedPosition ? "Launch continues from the saved position" : "Launch starts the track from the beginning"
        persistLaunchPlaybackSettings()
        touch()
        return true
    }

    @discardableResult
    public func setLaunchPlaybackPodcastsOnly(_ podcastsOnly: Bool) -> Bool {
        guard launchPlaybackSettings.podcastsOnly != podcastsOnly else { return false }
        launchPlaybackSettings.podcastsOnly = podcastsOnly
        launchPlaybackStatusText = podcastsOnly ? "Launch restores podcasts only" : "Launch can restore any track"
        persistLaunchPlaybackSettings()
        touch()
        return true
    }

    @discardableResult
    public func setLaunchPlaybackSkipsHiddenTracks(_ skips: Bool) -> Bool {
        guard launchPlaybackSettings.skipsHiddenTracks != skips else { return false }
        launchPlaybackSettings.skipsHiddenTracks = skips
        launchPlaybackStatusText = skips ? "Hidden tracks are not restored at launch" : "Hidden tracks can be restored at launch"
        persistLaunchPlaybackSettings()
        touch()
        return true
    }

    @discardableResult
    public func setLaunchPlaybackSkipsPlayedTracks(_ skips: Bool) -> Bool {
        guard launchPlaybackSettings.skipsPlayedTracks != skips else { return false }
        launchPlaybackSettings.skipsPlayedTracks = skips
        launchPlaybackStatusText = skips ? "Played tracks are not restored at launch" : "Played tracks can be restored at launch"
        persistLaunchPlaybackSettings()
        touch()
        return true
    }

    @discardableResult
    private func restoreLaunchPlaybackCandidate(_ candidate: LaunchPlaybackCandidate, startsPlaying: Bool, startsAtBeginning: Bool) -> Bool {
        if !controller.queue.contains(where: { $0.id == candidate.id }) {
            guard let track = library.first(where: { $0.id == candidate.id }) else { return false }
            controller.enqueue(track)
        }
        guard controller.load(trackID: candidate.id) else { return false }
        if startsAtBeginning {
            controller.seek(to: 0)
        }
        if startsPlaying {
            controller.play()
            return controller.isPlaying
        }
        return !controller.isPlaying
    }

    @discardableResult
    public func applyLaunchPlaybackNow() -> Bool {
        guard isLaunchPlaybackEnabled else {
            launchPlaybackErrorText = "Choose Load Paused or Start Playing first"
            return false
        }
        let candidates = launchPlaybackOrderedCandidates
        guard !candidates.isEmpty else {
            launchPlaybackErrorText = nil
            launchPlaybackStatusText = "Nothing matches the Launch Playback options"
            return false
        }
        var skipped = 0
        for candidate in candidates {
            if restoreLaunchPlaybackCandidate(
                candidate,
                startsPlaying: launchPlaybackSettings.behavior == .startPlaying,
                startsAtBeginning: launchPlaybackSettings.position == .beginning
            ) {
                launchPlaybackErrorText = nil
                launchPlaybackAppliedText = LaunchPlaybackPlanner.restoredText(
                    title: candidate.title,
                    startsPlaying: launchPlaybackSettings.behavior == .startPlaying,
                    startsAtBeginning: launchPlaybackSettings.position == .beginning,
                    position: controller.currentTime
                )
                launchPlaybackStatusText = skipped == 0 ? launchPlaybackAppliedText : "\(launchPlaybackAppliedText ?? ""), skipping \(skipped) that failed to open"
                touch()
                return true
            }
            skipped += 1
        }
        launchPlaybackStatusText = nil
        launchPlaybackErrorText = skipped == 1 ? "Could not restore the track because it failed to open" : "Could not restore any track because \(skipped) failed to open"
        touch()
        return false
    }

    @discardableResult
    public func resetLaunchPlaybackSettings() -> Bool {
        guard launchPlaybackSettings.isCustomized || launchPlaybackStatusText != nil || launchPlaybackErrorText != nil || launchPlaybackAppliedText != nil else { return false }
        launchPlaybackSettings = .standard
        launchPlaybackErrorText = nil
        launchPlaybackAppliedText = nil
        launchPlaybackStatusText = "Launch Playback settings reset to defaults"
        persistLaunchPlaybackSettings()
        touch()
        return true
    }

    public func dismissLaunchPlaybackRecoveryWarning() {
        launchPlaybackRecoveryWarningText = nil
    }

    func applyLaunchPlaybackAtStartup() {
        let plan = LaunchPlaybackPlanner.plan(
            settings: launchPlaybackSettings,
            candidates: launchPlaybackCandidates,
            hiddenTrackIDs: hiddenTrackIDs,
            hasLoadedTrack: controller.currentTrack != nil
        )
        switch plan {
        case .disabled:
            return
        case .alreadyLoaded:
            launchPlaybackAppliedText = "Kept the track that was already loaded"
        case .noCandidate:
            launchPlaybackAppliedText = "Nothing to restore at launch"
        case .restore(_, let startsPlaying, let startsAtBeginning):
            var skipped = 0
            for candidate in launchPlaybackOrderedCandidates {
                if restoreLaunchPlaybackCandidate(candidate, startsPlaying: startsPlaying, startsAtBeginning: startsAtBeginning) {
                    let text = LaunchPlaybackPlanner.restoredText(
                        title: candidate.title,
                        startsPlaying: startsPlaying,
                        startsAtBeginning: startsAtBeginning,
                        position: controller.currentTime
                    )
                    launchPlaybackAppliedText = skipped == 0 ? text : "\(text), skipping \(skipped) that failed to open"
                    return
                }
                skipped += 1
            }
            launchPlaybackAppliedText = "Could not restore a track at launch"
        }
    }

    private func persistLaunchPlaybackSettings() {
        launchPlaybackStore?.saveLaunchPlaybackSettings(launchPlaybackSettings)
    }
}
