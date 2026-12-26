import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isContinuousPlayEnabled: Bool {
        continuousPlaySettings.isEnabled
    }

    public var continuousPlayButtonTitle: String {
        if continuousPlayStopAfterCurrentArmed { return "Continuous Play: Stop After" }
        return continuousPlaySettings.isEnabled ? "Continuous Play On" : "Continuous Play"
    }

    public var continuousPlaySummaryText: String {
        continuousPlaySettings.summary
    }

    public var continuousPlayStopAfterCurrentTitle: String {
        continuousPlayStopAfterCurrentArmed ? "Keep Playing After This Track" : "Stop After This Track"
    }

    public var canArmContinuousPlayStopAfterCurrent: Bool {
        currentTrack != nil
    }

    private func continuousPlayCandidate(for track: AudioTrack) -> ContinuousPlayCandidate {
        ContinuousPlayCandidate(id: track.id, kind: track.kind, status: listeningStatus(for: track.id))
    }

    private var continuousPlayUpcomingCandidates: [ContinuousPlayCandidate] {
        let byID = Dictionary(controller.queue.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return controller.upcomingTrackIDs().compactMap { id in
            byID[id].map(continuousPlayCandidate(for:))
        }
    }

    public var continuousPlayNextDecision: ContinuousPlayDecision {
        guard let current = currentTrack else { return .noCandidate }
        var settings = continuousPlaySettings
        settings.isEnabled = true
        return ContinuousPlayPlanner.decision(
            settings: settings,
            stopAfterCurrentArmed: false,
            finishedTrack: continuousPlayCandidate(for: current),
            repeatMode: .off,
            isShuffleEnabled: false,
            stoppedBySleep: false,
            isPlaying: false,
            currentTrackID: current.id,
            upcoming: continuousPlayUpcomingCandidates,
            queue: controller.queue.map(continuousPlayCandidate(for:)),
            library: library.map(continuousPlayCandidate(for:)),
            hiddenTrackIDs: hiddenTrackIDs
        )
    }

    public var continuousPlayPreviewText: String {
        guard currentTrack != nil else { return "Play a track to preview what comes next" }
        if repeatMode != .off || isShuffleEnabled {
            return "Repeat or shuffle is on, so it already decides what plays next"
        }
        switch continuousPlayNextDecision {
        case .playQueueTrack(let id):
            return "After this track: \(continuousPlayTitle(for: id))"
        case .restartQueue(let id):
            return "At the end of the queue, restart with \(continuousPlayTitle(for: id))"
        case .playLibraryTrack(let id):
            return "At the end of the queue, play \(continuousPlayTitle(for: id)) from the library"
        case .stopAtEnd:
            return "Stops at the end of the queue"
        case .noCandidate:
            return "At the end of the queue, nothing else is available to play"
        default:
            return "Stops when this track ends"
        }
    }

    private func continuousPlayTitle(for trackID: UUID) -> String {
        guard let track = (library + controller.queue).first(where: { $0.id == trackID }) else { return "the next track" }
        return displayTitle(for: track)
    }

    public func presentContinuousPlay() {
        isContinuousPlayPresented = true
    }

    public func closeContinuousPlay() {
        isContinuousPlayPresented = false
    }

    @discardableResult
    public func setContinuousPlayEnabled(_ enabled: Bool) -> Bool {
        guard continuousPlaySettings.isEnabled != enabled else { return false }
        continuousPlaySettings.isEnabled = enabled
        continuousPlayErrorText = nil
        continuousPlayStatusText = enabled ? "The next track plays when a track ends" : "Playback stops when a track ends"
        persistContinuousPlaySettings()
        touch()
        return true
    }

    @discardableResult
    public func toggleContinuousPlay() -> Bool {
        setContinuousPlayEnabled(!continuousPlaySettings.isEnabled)
    }

    @discardableResult
    public func setContinuousPlayEndBehavior(_ behavior: ContinuousPlayEndBehavior) -> Bool {
        guard continuousPlaySettings.endBehavior != behavior else { return false }
        continuousPlaySettings.endBehavior = behavior
        continuousPlayErrorText = nil
        switch behavior {
        case .stop:
            continuousPlayStatusText = "Playback stops at the end of the queue"
        case .restartQueue:
            continuousPlayStatusText = "The queue restarts from the beginning at its end"
        case .playNextUnplayed:
            continuousPlayStatusText = "An unplayed library track plays at the end of the queue"
        }
        persistContinuousPlaySettings()
        touch()
        return true
    }

    @discardableResult
    public func setContinuousPlayScope(_ scope: ContinuousPlayScope) -> Bool {
        guard continuousPlaySettings.scope != scope else { return false }
        continuousPlaySettings.scope = scope
        continuousPlayErrorText = nil
        continuousPlayStatusText = scope == .allTracks ? "Continuous Play applies to every track" : "Continuous Play applies to podcasts only"
        persistContinuousPlaySettings()
        touch()
        return true
    }

    @discardableResult
    public func setContinuousPlaySkipsHiddenTracks(_ skips: Bool) -> Bool {
        guard continuousPlaySettings.skipsHiddenTracks != skips else { return false }
        continuousPlaySettings.skipsHiddenTracks = skips
        continuousPlayStatusText = skips ? "Hidden tracks are skipped" : "Hidden tracks can play next"
        persistContinuousPlaySettings()
        touch()
        return true
    }

    @discardableResult
    public func setContinuousPlaySkipsUnplayableTracks(_ skips: Bool) -> Bool {
        guard continuousPlaySettings.skipsUnplayableTracks != skips else { return false }
        continuousPlaySettings.skipsUnplayableTracks = skips
        continuousPlayStatusText = skips ? "Tracks that fail to open are skipped" : "Playback stops on a track that fails to open"
        persistContinuousPlaySettings()
        touch()
        return true
    }

    @discardableResult
    public func setContinuousPlayStopAfterCurrent(_ armed: Bool) -> Bool {
        guard continuousPlayStopAfterCurrentArmed != armed else { return false }
        guard !armed || currentTrack != nil || !controller.queue.isEmpty else {
            continuousPlayErrorText = "Play a track before choosing Stop After This Track"
            return false
        }
        continuousPlayStopAfterCurrentArmed = armed
        continuousPlayErrorText = nil
        continuousPlayStatusText = armed ? "Playback stops when this track ends" : "Stop After This Track is cancelled"
        touch()
        return true
    }

    @discardableResult
    public func toggleContinuousPlayStopAfterCurrent() -> Bool {
        setContinuousPlayStopAfterCurrent(!continuousPlayStopAfterCurrentArmed)
    }

    @discardableResult
    public func resetContinuousPlaySettings() -> Bool {
        guard continuousPlaySettings.isCustomized || continuousPlayStopAfterCurrentArmed || continuousPlayStatusText != nil || continuousPlayErrorText != nil || continuousPlayLastEventText != nil else { return false }
        continuousPlaySettings = .standard
        continuousPlayStopAfterCurrentArmed = false
        continuousPlayErrorText = nil
        continuousPlayLastEventText = nil
        continuousPlayStatusText = "Continuous Play settings reset to defaults"
        persistContinuousPlaySettings()
        touch()
        return true
    }

    public func dismissContinuousPlayRecoveryWarning() {
        continuousPlayRecoveryWarningText = nil
    }

    private func continuousPlayFallbackCandidates(after decision: ContinuousPlayDecision, finishedTrack: AudioTrack) -> [UUID] {
        let settings = continuousPlaySettings
        switch decision {
        case .playQueueTrack:
            return ContinuousPlayPlanner.eligibleQueueTracks(
                upcoming: continuousPlayUpcomingCandidates,
                settings: settings,
                hiddenTrackIDs: hiddenTrackIDs
            )
        case .restartQueue:
            return ContinuousPlayPlanner.restartCandidates(
                queue: controller.queue.map(continuousPlayCandidate(for:)),
                finishedTrackID: finishedTrack.id,
                settings: settings,
                hiddenTrackIDs: hiddenTrackIDs
            )
        case .playLibraryTrack:
            return ContinuousPlayPlanner.libraryCandidates(
                library: library.map(continuousPlayCandidate(for:)),
                finishedTrackID: finishedTrack.id,
                settings: settings,
                hiddenTrackIDs: hiddenTrackIDs
            )
        default:
            return []
        }
    }

    func continuePlaybackAfterFinishIfNeeded() {
        let finishedCount = controller.finishedPlaybackCount
        guard finishedCount != observedContinuousPlayFinishedCount else { return }
        let sleepStops = controller.sleepStoppedFinishCount
        let stoppedBySleep = sleepStops != observedContinuousPlaySleepStopCount
        observedContinuousPlayFinishedCount = finishedCount
        observedContinuousPlaySleepStopCount = sleepStops
        let armed = continuousPlayStopAfterCurrentArmed
        continuousPlayStopAfterCurrentArmed = false
        guard let finishedID = controller.lastFinishedTrackID else { return }
        guard let finishedTrack = (library + controller.queue).first(where: { $0.id == finishedID }) else { return }
        guard activeAudioClipID == nil else { return }
        let decision = ContinuousPlayPlanner.decision(
            settings: continuousPlaySettings,
            stopAfterCurrentArmed: armed,
            finishedTrack: continuousPlayCandidate(for: finishedTrack),
            repeatMode: controller.repeatMode,
            isShuffleEnabled: controller.isShuffleEnabled,
            stoppedBySleep: stoppedBySleep,
            isPlaying: controller.isPlaying,
            currentTrackID: controller.currentTrack?.id,
            upcoming: continuousPlayUpcomingCandidates,
            queue: controller.queue.map(continuousPlayCandidate(for:)),
            library: library.map(continuousPlayCandidate(for:)),
            hiddenTrackIDs: hiddenTrackIDs
        )
        switch decision {
        case .disabled, .alreadyContinued, .stoppedBySleep:
            return
        case .outOfScope:
            continuousPlayLastEventText = "Stopped because \(displayTitle(for: finishedTrack)) is not a podcast"
            return
        case .stopAfterCurrent(let wasPlaying):
            if controller.isPlaying {
                controller.pause()
            }
            if controller.currentTrack?.id != finishedID {
                _ = controller.load(trackID: finishedID)
            }
            continuousPlayLastEventText = wasPlaying ? "Stopped after \(displayTitle(for: finishedTrack)) as requested" : "Stopped after \(displayTitle(for: finishedTrack))"
            continuousPlayStatusText = continuousPlayLastEventText
            return
        case .stopAtEnd:
            continuousPlayLastEventText = "Stopped at the end of the queue"
            return
        case .noCandidate:
            continuousPlayLastEventText = "Stopped at the end of the queue because nothing else is available"
            return
        case .playQueueTrack, .restartQueue, .playLibraryTrack:
            let candidates = continuousPlayFallbackCandidates(after: decision, finishedTrack: finishedTrack)
            var skipped = 0
            for candidate in candidates {
                let started = playFromLibrary(trackID: candidate)
                if started || (isTrackGapHolding && currentTrack?.id == candidate) {
                    continuousPlayContinuedCount += 1
                    let title = continuousPlayTitle(for: candidate)
                    switch decision {
                    case .restartQueue:
                        continuousPlayLastEventText = skipped == 0 ? "Restarted the queue with \(title)" : "Restarted the queue with \(title), skipping \(skipped) unplayable"
                    case .playLibraryTrack:
                        continuousPlayLastEventText = "Playing \(title) from the library"
                    default:
                        continuousPlayLastEventText = skipped == 0 ? "Continuing with \(title)" : "Continuing with \(title), skipping \(skipped) unplayable"
                    }
                    continuousPlayErrorText = nil
                    return
                }
                skipped += 1
                if !continuousPlaySettings.skipsUnplayableTracks { break }
            }
            continuousPlayErrorText = skipped == 1 ? "Could not continue because the next track failed to open" : "Could not continue because \(skipped) tracks failed to open"
            continuousPlayLastEventText = continuousPlayErrorText
        }
    }

    private func persistContinuousPlaySettings() {
        continuousPlayStore?.saveContinuousPlaySettings(continuousPlaySettings)
    }
}
