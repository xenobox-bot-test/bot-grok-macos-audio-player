import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var previousTrackRestartThresholdChoices: [PreviousTrackRestartThreshold] {
        PreviousTrackRestartThreshold.allCases
    }

    public var isPreviousTrackRestartEnabled: Bool {
        previousTrackRestartSettings.isEnabled
    }

    public var previousTrackRestartSummaryText: String {
        previousTrackRestartSettings.summary
    }

    public var previousTrackRestartButtonTitle: String {
        guard previousTrackRestartSettings.isEnabled else { return "Previous Restart Off" }
        return "Previous Restart \(previousTrackRestartSettings.threshold.rawValue)s"
    }

    public var previousButtonHelp: String {
        guard previousTrackRestartSettings.isEnabled else {
            return "Previous track. Right-click to change Previous Restart"
        }
        return "Restart this track when it is more than \(previousTrackRestartSettings.threshold.rawValue) sec in, otherwise go to the previous track. Right-click to change"
    }

    public var previousTrackRestartWillRestartNow: Bool {
        previousTrackRestartDecision == .restartCurrentTrack
    }

    public var previousTrackRestartPreviewText: String {
        guard let track = currentTrack else { return "Nothing is loaded" }
        switch previousTrackRestartDecision {
        case .restartCurrentTrack:
            return "Previous would restart \(track.title) from the beginning"
        case .goToPreviousTrack:
            return "Previous would go to the previous track"
        }
    }

    private var previousTrackRestartDecision: PreviousTrackRestartDecision {
        let seekable: Bool
        switch controller.state {
        case .paused, .playing, .stopped: seekable = true
        case .idle, .loading, .failed: seekable = false
        }
        return PreviousTrackRestartPlanner.decision(
            settings: previousTrackRestartSettings,
            hasCurrentTrack: currentTrack != nil,
            isLoaded: seekable,
            currentTime: controller.currentTime
        )
    }

    public func presentPreviousTrackRestart() {
        isPreviousTrackRestartPresented = true
    }

    public func closePreviousTrackRestart() {
        isPreviousTrackRestartPresented = false
    }

    @discardableResult
    public func setPreviousTrackRestartThreshold(_ threshold: PreviousTrackRestartThreshold) -> Bool {
        guard previousTrackRestartSettings.threshold != threshold else { return false }
        previousTrackRestartSettings.threshold = threshold
        previousTrackRestartStatusText = threshold == .off
            ? "Previous Restart turned off"
            : "Previous restarts the track when it is more than \(threshold.rawValue) sec in"
        previousTrackRestartStore?.savePreviousTrackRestartSettings(previousTrackRestartSettings)
        touch()
        return true
    }

    @discardableResult
    public func resetPreviousTrackRestartSettings() -> Bool {
        guard previousTrackRestartSettings != .standard || previousTrackRestartStatusText != nil else { return false }
        previousTrackRestartSettings = .standard
        previousTrackRestartStore?.savePreviousTrackRestartSettings(previousTrackRestartSettings)
        previousTrackRestartStatusText = "Previous Restart settings reset to defaults"
        touch()
        return true
    }

    public func dismissPreviousTrackRestartRecoveryWarning() {
        previousTrackRestartRecoveryWarningText = nil
        touch()
    }

    @discardableResult
    public func previous() -> TrackNavigationResult {
        if previousTrackRestartDecision == .restartCurrentTrack, let track = currentTrack {
            let origin = controller.currentTime
            if controller.seek(to: 0) {
                rememberPositionBeforeJump(trackID: track.id, from: origin, succeeded: true)
                rebaseMiniPlayerSavings()
                previousTrackRestartStatusText = "Restarted \(track.title) from the beginning"
                touch()
                return .moved(track)
            }
        }
        let result = controller.previous()
        if previousTrackRestartStatusText?.hasPrefix("Restarted ") == true {
            previousTrackRestartStatusText = nil
        }
        touch()
        return result
    }
}
