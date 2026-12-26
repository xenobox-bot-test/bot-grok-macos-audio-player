import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerSleepChoices: [MiniPlayerSleepChoice] {
        MiniPlayerSleepChoice.allCases
    }

    public var miniPlayerHasTrackForSleep: Bool {
        currentTrack != nil
    }

    public func canStartMiniPlayerSleep(_ choice: MiniPlayerSleepChoice) -> Bool {
        guard miniPlayerHasTrackForSleep else { return false }
        if choice == .endOfChapter {
            return canStartSleepTimerAtEndOfChapter
        }
        return true
    }

    public var isMiniPlayerSleepActive: Bool {
        sleepTimer.isActive
    }

    public var miniPlayerSleepRemainingText: String? {
        sleepTimerRemainingText
    }

    public var miniPlayerSleepButtonHelp: String {
        MiniPlayerSleepText.buttonHelp(isActive: isMiniPlayerSleepActive, remainingText: miniPlayerSleepRemainingText)
    }

    public var canExtendMiniPlayerSleep: Bool {
        canExtendSleepTimer
    }

    public var canCancelMiniPlayerSleep: Bool {
        isMiniPlayerSleepActive
    }

    public func isMiniPlayerSleepChoiceSelected(_ choice: MiniPlayerSleepChoice) -> Bool {
        guard sleepTimer.isActive else { return false }
        switch choice {
        case .fifteenMinutes, .thirtyMinutes, .fortyFiveMinutes, .sixtyMinutes:
            guard sleepTimer.mode == .countdown, let minutes = choice.minutes else { return false }
            return abs(sleepTimer.scheduledDuration - minutes * 60) < 0.5
        case .endOfTrack:
            return sleepTimer.mode == .endOfTrack
        case .endOfChapter:
            return sleepTimer.mode == .endOfChapter
        case .endOfQueue:
            return sleepTimer.mode == .endOfQueue
        }
    }

    @discardableResult
    public func startMiniPlayerSleep(_ choice: MiniPlayerSleepChoice) -> Bool {
        guard miniPlayerHasTrackForSleep else {
            miniPlayerSleepStatusText = MiniPlayerSleepText.needsTrack
            touch()
            return false
        }
        if let minutes = choice.minutes {
            startSleepTimer(minutes: minutes)
        } else {
            switch choice {
            case .endOfTrack:
                startSleepTimerAtEndOfTrack()
            case .endOfQueue:
                startSleepTimerAtEndOfQueue()
            case .endOfChapter:
                guard startSleepTimerAtEndOfChapter() else {
                    miniPlayerSleepStatusText = MiniPlayerSleepText.chapterUnavailable
                    touch()
                    return false
                }
            case .fifteenMinutes, .thirtyMinutes, .fortyFiveMinutes, .sixtyMinutes:
                break
            }
        }
        miniPlayerSleepStatusText = choice.startedStatusText
        touch()
        return true
    }

    @discardableResult
    public func extendMiniPlayerSleep() -> Bool {
        guard extendSleepTimer(byMinutes: MiniPlayerSleepText.extendMinutes) else {
            miniPlayerSleepStatusText = MiniPlayerSleepText.cannotExtend
            touch()
            return false
        }
        miniPlayerSleepStatusText = MiniPlayerSleepText.extendedStatusText(remainingText: sleepTimerRemainingText)
        touch()
        return true
    }

    @discardableResult
    public func cancelMiniPlayerSleep() -> Bool {
        guard isMiniPlayerSleepActive else {
            miniPlayerSleepStatusText = MiniPlayerSleepText.nothingToCancel
            touch()
            return false
        }
        cancelSleepTimer()
        miniPlayerSleepStatusText = MiniPlayerSleepText.cancelled
        touch()
        return true
    }

    public func dismissMiniPlayerSleepStatus() {
        guard miniPlayerSleepStatusText != nil else { return }
        miniPlayerSleepStatusText = nil
        touch()
    }
}
