import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private func persistSpeedTrainerState() {
        speedTrainerStore?.saveSpeedTrainerState(speedTrainerState)
    }

    public var speedTrainerButtonTitle: String {
        if speedTrainerState.isEnabled {
            return "Speed Trainer (\(SpeedTrainerEngine.formatRate(speedTrainerState.currentRate)))"
        }
        return "Speed Trainer"
    }

    public var speedTrainerProgressText: String {
        let percent = Int((speedTrainerState.progressFraction * 100).rounded())
        return "\(SpeedTrainerEngine.formatRate(speedTrainerState.currentRate)) / \(SpeedTrainerEngine.formatRate(speedTrainerState.targetRate)) (\(percent)%)"
    }

    public var speedTrainerNextStepText: String {
        if speedTrainerState.isComplete {
            return "Target speed reached"
        }
        if !speedTrainerState.isEnabled {
            return "Paused at \(SpeedTrainerEngine.formatRate(speedTrainerState.currentRate))"
        }
        return "Next +\(SpeedTrainerEngine.formatRate(speedTrainerState.stepIncrement)) in \(SpeedTrainerEngine.formatDuration(speedTrainerState.secondsUntilNextStep))"
    }

    public func presentSpeedTrainer() {
        speedTrainerErrorText = nil
        speedTrainerStatusText = nil
        isSpeedTrainerPresented = true
    }

    public func closeSpeedTrainer() {
        isSpeedTrainerPresented = false
    }

    public func dismissSpeedTrainerRecoveryWarning() {
        speedTrainerRecoveryWarningText = nil
        touch()
    }

    public func setSpeedTrainerEnabled(_ enabled: Bool) {
        speedTrainerState.isEnabled = enabled
        persistSpeedTrainerState()
        if enabled {
            applySpeedTrainerRate(speedTrainerState.currentRate)
            speedTrainerStatusText = "Speed Trainer active at \(SpeedTrainerEngine.formatRate(speedTrainerState.currentRate))"
        } else {
            speedTrainerStatusText = "Speed Trainer paused"
        }
        speedTrainerErrorText = nil
        touch()
    }

    @discardableResult
    public func configureSpeedTrainer(
        startRate: Float,
        targetRate: Float,
        stepIncrement: Float,
        stepIntervalMinutes: Int
    ) -> Bool {
        if let error = SpeedTrainerEngine.validate(
            startRate: startRate,
            targetRate: targetRate,
            stepIncrement: stepIncrement,
            stepIntervalMinutes: stepIntervalMinutes
        ) {
            speedTrainerStatusText = nil
            speedTrainerErrorText = error.message
            touch()
            return false
        }
        speedTrainerState = SpeedTrainerState(
            isEnabled: speedTrainerState.isEnabled,
            startRate: startRate,
            targetRate: targetRate,
            stepIncrement: stepIncrement,
            stepIntervalMinutes: stepIntervalMinutes,
            currentRate: startRate,
            accumulatedSecondsInStep: 0,
            totalTrainedSeconds: 0,
            pausesOnManualRateChange: speedTrainerState.pausesOnManualRateChange,
            milestones: []
        )
        persistSpeedTrainerState()
        if speedTrainerState.isEnabled {
            applySpeedTrainerRate(speedTrainerState.currentRate)
        }
        speedTrainerErrorText = nil
        speedTrainerStatusText = "Configured ramp from \(SpeedTrainerEngine.formatRate(speedTrainerState.startRate)) to \(SpeedTrainerEngine.formatRate(speedTrainerState.targetRate))"
        touch()
        return true
    }

    public func setSpeedTrainerPausesOnManualRateChange(_ pauses: Bool) {
        speedTrainerState.pausesOnManualRateChange = pauses
        persistSpeedTrainerState()
        touch()
    }

    public func resetSpeedTrainerProgress() {
        speedTrainerState = SpeedTrainerEngine.resetProgress(state: speedTrainerState)
        persistSpeedTrainerState()
        if speedTrainerState.isEnabled {
            applySpeedTrainerRate(speedTrainerState.currentRate)
        }
        speedTrainerErrorText = nil
        speedTrainerStatusText = "Speed Trainer reset to \(SpeedTrainerEngine.formatRate(speedTrainerState.startRate))"
        touch()
    }

    func applySpeedTrainerRate(_ rate: Float) {
        isApplyingSpeedTrainerRate = true
        defer { isApplyingSpeedTrainerRate = false }
        controller.setRate(rate)
        defaultPlaybackRate = controller.rate
        persistPlaybackPreferences()
    }

    func noteManualRateChangeForSpeedTrainer() {
        guard !isApplyingSpeedTrainerRate,
              speedTrainerState.isEnabled,
              speedTrainerState.pausesOnManualRateChange else { return }
        speedTrainerState.isEnabled = false
        persistSpeedTrainerState()
        speedTrainerErrorText = nil
        speedTrainerStatusText = "Speed Trainer paused after manual speed change"
    }

    func advanceSpeedTrainerIfPlaying(elapsed: TimeInterval, wasPlaying: Bool) {
        guard wasPlaying,
              controller.isPlaying,
              speedTrainerState.isEnabled,
              !speedTrainerState.isComplete,
              !isSpeedBoostActive else { return }
        let result = SpeedTrainerEngine.advance(
            state: speedTrainerState,
            elapsed: elapsed,
            now: currentDate()
        )
        guard result.state != speedTrainerState else { return }
        speedTrainerState = result.state
        if let appliedRate = result.appliedRate {
            applySpeedTrainerRate(appliedRate)
            if result.reachedTarget {
                speedTrainerStatusText = "Reached target speed \(SpeedTrainerEngine.formatRate(appliedRate))"
            } else {
                speedTrainerStatusText = "Stepped up to \(SpeedTrainerEngine.formatRate(appliedRate))"
            }
            persistSpeedTrainerState()
        }
    }
}
