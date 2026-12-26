import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var speedBoostRate: PlaybackRate {
        PlaybackRate(speedBoostPreferences.boostRate)
    }

    public var speedBoostRateOptions: [Float] {
        SpeedBoostPreferences.options
    }

    public var isSpeedBoostActive: Bool {
        speedBoostSession != nil
    }

    public var speedBoostButtonTitle: String {
        isSpeedBoostActive ? "Speeding Up \(SpeedBoostPolicy.rateLabel(speedBoostRate))" : "Hold to Speed Up"
    }

    public var speedBoostHelp: String {
        "Press and hold to play at \(SpeedBoostPolicy.rateLabel(speedBoostRate)). Release to return to the speed you were using."
    }

    func noteSpeedBoostListenerRateChange() {
        guard speedBoostSession != nil else { return }
        speedBoostSession?.listenerChangedRate = true
    }

    public func setSpeedBoostRate(_ value: Float) {
        let normalized = SpeedBoostPreferences.normalized(value)
        guard normalized != speedBoostPreferences.boostRate else { return }
        speedBoostPreferences.boostRate = normalized
        speedBoostPreferencesStore?.saveSpeedBoostPreferences(speedBoostPreferences)
        if let session = speedBoostSession {
            if let boost = SpeedBoostPolicy.boostRateAfterChangingChoice(session: session, newBoostRate: normalized) {
                if controller.rate == session.appliedBoostRate {
                    controller.setRate(boost.value)
                    speedBoostSession?.appliedBoostRate = boost
                    speedBoostStatus = SpeedBoostPolicy.activeStatus(boostRate: boost, restoreRate: session.restoreRate)
                }
            } else {
                endSpeedBoost()
            }
        }
        touch()
    }

    public func beginSpeedBoost() {
        let start = SpeedBoostPolicy.start(
            session: speedBoostSession,
            isPlaying: controller.isPlaying,
            currentRate: controller.rate,
            boostRate: speedBoostPreferences.boostRate,
            trackID: controller.currentTrack?.id
        )
        switch start {
        case .alreadyBoosting:
            return
        case .notPlaying:
            speedBoostStatus = SpeedBoostPolicy.notPlayingStatus()
        case .alreadyAtOrAboveBoost(let rate):
            speedBoostStatus = SpeedBoostPolicy.alreadyFastStatus(currentRate: rate)
        case .start(let session):
            speedBoostSession = session
            controller.setRate(session.appliedBoostRate.value)
            speedBoostStatus = SpeedBoostPolicy.activeStatus(boostRate: session.appliedBoostRate, restoreRate: session.restoreRate)
        }
        touch()
    }

    public func endSpeedBoost() {
        guard let session = speedBoostSession else { return }
        speedBoostSession = nil
        finishSpeedBoost(session, showRestoredStatus: true)
        touch()
    }

    public func clearSpeedBoostStatus() {
        guard speedBoostStatus != nil else { return }
        speedBoostStatus = nil
        touch()
    }

    func reconcileSpeedBoostWhileHeld() {
        guard let session = speedBoostSession else { return }
        guard SpeedBoostPolicy.shouldEndWhileHeld(
            session: session,
            isPlaying: controller.isPlaying,
            currentTrackID: controller.currentTrack?.id
        ) else { return }
        speedBoostSession = nil
        finishSpeedBoost(session, showRestoredStatus: false)
    }

    private func finishSpeedBoost(_ session: SpeedBoostSession, showRestoredStatus: Bool) {
        let release = SpeedBoostPolicy.release(
            session: session,
            currentRate: controller.rate,
            currentTrackID: controller.currentTrack?.id
        )
        switch release {
        case .restore(let rate):
            controller.setRate(rate.value)
            speedBoostStatus = showRestoredStatus ? SpeedBoostPolicy.restoredStatus(restoreRate: rate) : nil
        case .keepCurrentRate:
            speedBoostStatus = nil
        case .applySpeedForCurrentTrack:
            let target = currentTrack.flatMap { effectiveRememberedSpeed(for: $0) } ?? defaultPlaybackRate
            controller.setRate(target.value)
            speedBoostStatus = nil
        }
    }
}
