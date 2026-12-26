import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private func persistFocusListeningState() {
        focusListeningStore?.saveFocusListeningState(focusListeningState)
    }

    public var focusListeningButtonTitle: String {
        switch focusListeningState.phase {
        case .idle:
            return "Focus Sessions"
        case .focusing:
            return "Focus \(FocusListeningEngine.formatClock(focusListeningState.phaseRemainingSeconds))"
        case .onBreak:
            return "Break \(FocusListeningEngine.formatClock(focusListeningState.phaseRemainingSeconds))"
        }
    }

    public var focusListeningPhaseText: String {
        switch focusListeningState.phase {
        case .idle:
            return "No focus session running"
        case .focusing:
            return "Round \(focusListeningState.currentRound) of \(focusListeningState.rounds), \(FocusListeningEngine.formatClock(focusListeningState.phaseRemainingSeconds)) of listening left"
        case .onBreak:
            return "Break after round \(focusListeningState.completedRounds), \(FocusListeningEngine.formatClock(focusListeningState.phaseRemainingSeconds)) left"
        }
    }

    public var focusListeningTotalsText: String {
        let history = focusListeningState.history
        guard !history.isEmpty else { return "No finished focus sessions yet" }
        let completed = history.filter { !$0.endedEarly }.count
        let total = FocusListeningEngine.formatMinutes(FocusListeningEngine.totalFocusedSeconds(in: history))
        return "\(history.count) session\(history.count == 1 ? "" : "s") logged, \(completed) completed, \(total) focused in total"
    }

    public var focusListeningHistoryNewestFirst: [FocusListeningRecord] {
        Array(focusListeningState.history.reversed())
    }

    public var canSkipFocusListeningBreak: Bool {
        focusListeningState.phase == .onBreak
    }

    public func focusListeningRecordText(_ record: FocusListeningRecord) -> String {
        FocusListeningEngine.recordSummary(record)
    }

    public func presentFocusListening() {
        focusListeningErrorText = nil
        isFocusListeningPresented = true
    }

    public func closeFocusListening() {
        isFocusListeningPresented = false
    }

    public func dismissFocusListeningRecoveryWarning() {
        focusListeningRecoveryWarningText = nil
        touch()
    }

    @discardableResult
    public func configureFocusListening(focusMinutes: Int, breakMinutes: Int, rounds: Int) -> Bool {
        if let error = FocusListeningEngine.validate(focusMinutes: focusMinutes, breakMinutes: breakMinutes, rounds: rounds) {
            focusListeningStatusText = nil
            focusListeningErrorText = error.message
            touch()
            return false
        }
        guard !focusListeningState.isActive else {
            focusListeningStatusText = nil
            focusListeningErrorText = "End the current focus session before changing its plan"
            touch()
            return false
        }
        focusListeningState.focusMinutes = focusMinutes
        focusListeningState.breakMinutes = breakMinutes
        focusListeningState.rounds = rounds
        persistFocusListeningState()
        focusListeningErrorText = nil
        focusListeningStatusText = "Plan set to \(rounds) round\(rounds == 1 ? "" : "s") of \(focusMinutes) min with \(breakMinutes) min breaks"
        touch()
        return true
    }

    public func setFocusListeningPausesPlaybackOnBreak(_ pauses: Bool) {
        focusListeningState.pausesPlaybackOnBreak = pauses
        persistFocusListeningState()
        touch()
    }

    public func setFocusListeningResumesPlaybackAfterBreak(_ resumes: Bool) {
        focusListeningState.resumesPlaybackAfterBreak = resumes
        persistFocusListeningState()
        touch()
    }

    @discardableResult
    public func startFocusListeningSession() -> Bool {
        guard !focusListeningState.isActive else {
            focusListeningStatusText = nil
            focusListeningErrorText = FocusListeningValidationError.sessionAlreadyActive.message
            touch()
            return false
        }
        guard controller.isPlaying, let track = currentTrack else {
            focusListeningStatusText = nil
            focusListeningErrorText = FocusListeningValidationError.nothingPlaying.message
            touch()
            return false
        }
        focusListeningState = FocusListeningEngine.starting(focusListeningState, at: currentDate(), trackTitle: track.title)
        persistFocusListeningState()
        focusListeningErrorText = nil
        focusListeningStatusText = "Focus session started with \(track.title)"
        touch()
        return true
    }

    @discardableResult
    public func endFocusListeningSession() -> Bool {
        guard focusListeningState.isActive else {
            focusListeningStatusText = nil
            focusListeningErrorText = FocusListeningValidationError.noActiveSession.message
            touch()
            return false
        }
        let shouldResume = focusListeningState.phase == .onBreak && focusListeningState.pausedByBreak && focusListeningState.resumesPlaybackAfterBreak
        focusListeningState = FocusListeningEngine.finishing(focusListeningState, at: currentDate(), endedEarly: true)
        persistFocusListeningState()
        if shouldResume, currentTrack != nil, !controller.isPlaying {
            controller.play()
        }
        focusListeningErrorText = nil
        focusListeningStatusText = "Focus session ended early and saved to history"
        touch()
        return true
    }

    @discardableResult
    public func skipFocusListeningBreak() -> Bool {
        guard focusListeningState.phase == .onBreak else {
            focusListeningStatusText = nil
            focusListeningErrorText = focusListeningState.isActive ? "The focus session is not on a break" : FocusListeningValidationError.noActiveSession.message
            touch()
            return false
        }
        let result = FocusListeningEngine.skippingBreak(focusListeningState)
        let resume = focusListeningState.pausedByBreak
        focusListeningState = result.state
        handleFocusListeningEvent(result.event, resumeAfterBreak: resume)
        persistFocusListeningState()
        touch()
        return true
    }

    public func clearFocusListeningHistory() {
        guard !focusListeningState.history.isEmpty else {
            focusListeningStatusText = "Focus session history is already empty"
            touch()
            return
        }
        focusListeningState.history = []
        persistFocusListeningState()
        focusListeningErrorText = nil
        focusListeningStatusText = "Cleared focus session history"
        touch()
    }

    private func handleFocusListeningEvent(_ event: FocusListeningEvent, resumeAfterBreak: Bool) {
        switch event {
        case .none:
            break
        case .breakStarted(let round):
            if focusListeningState.pausesPlaybackOnBreak, controller.isPlaying {
                controller.pause()
                focusListeningState.pausedByBreak = true
            } else {
                focusListeningState.pausedByBreak = false
            }
            focusListeningErrorText = nil
            focusListeningStatusText = "Round \(round) done. Break for \(focusListeningState.breakMinutes) min"
        case .roundStarted(let round):
            if resumeAfterBreak, focusListeningState.resumesPlaybackAfterBreak, currentTrack != nil, !controller.isPlaying {
                controller.play()
            }
            focusListeningState.pausedByBreak = false
            focusListeningErrorText = nil
            focusListeningStatusText = "Break over. Round \(round) of \(focusListeningState.rounds) started"
        case .sessionCompleted:
            let rounds = focusListeningState.rounds
            focusListeningState = FocusListeningEngine.finishing(focusListeningState, at: currentDate(), endedEarly: false)
            focusListeningErrorText = nil
            focusListeningStatusText = "Focus session complete after \(rounds) round\(rounds == 1 ? "" : "s")"
        }
    }

    func advanceFocusListening(elapsed: TimeInterval, wasPlaying: Bool) {
        guard focusListeningState.isActive, elapsed.isFinite, elapsed > 0 else { return }
        let before = focusListeningState
        if focusListeningState.phase == .focusing, controller.isPlaying, let title = currentTrack?.title {
            focusListeningState = FocusListeningEngine.notingTrack(title, in: focusListeningState)
        }
        let listened = (wasPlaying && focusListeningState.phase == .focusing) ? elapsed : 0
        let result = FocusListeningEngine.advance(focusListeningState, listenedSeconds: listened, breakSeconds: elapsed)
        focusListeningState = result.state
        handleFocusListeningEvent(result.event, resumeAfterBreak: before.pausedByBreak)
        if focusListeningState != before {
            persistFocusListeningState()
        }
    }
}
