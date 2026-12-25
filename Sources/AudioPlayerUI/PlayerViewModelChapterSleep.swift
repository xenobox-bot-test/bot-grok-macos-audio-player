import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var sleepChapterDuration: TimeInterval {
        guard let current = controller.currentTrack else { return 0 }
        return controller.duration > 0 ? controller.duration : current.duration
    }

    private var sleepChapterKeepsPositionInsideOutro: Bool {
        let trim = currentShowTrim
        let insideOutro = ShowTrimTiming.reachedOutro(
            currentTime: controller.currentTime,
            outroSeconds: trim?.outroSeconds ?? 0,
            introSeconds: trim?.introSeconds ?? 0,
            duration: sleepChapterDuration
        )
        return insideOutro || isSegmentLoopActive
    }

    private func resolveSleepChapterStop(at position: TimeInterval) -> SleepChapterStop? {
        guard let track = currentTrack else { return nil }
        let trim = currentShowTrim
        return SleepChapterStop.resolve(
            chapters: allKnownChapters,
            trackID: track.id,
            position: position,
            duration: sleepChapterDuration,
            outroSeconds: trim?.outroSeconds ?? 0,
            introSeconds: trim?.introSeconds ?? 0,
            keepsPositionInsideOutro: sleepChapterKeepsPositionInsideOutro
        )
    }

    private func resolveSleepChapterStop(keeping stop: SleepChapterStop) -> SleepChapterStop? {
        let trim = currentShowTrim
        return SleepChapterStop.resolve(
            chapters: allKnownChapters,
            keepingChapterStartingAt: stop.chapterStart,
            trackID: stop.trackID,
            duration: sleepChapterDuration,
            outroSeconds: trim?.outroSeconds ?? 0,
            introSeconds: trim?.introSeconds ?? 0,
            keepsPositionInsideOutro: sleepChapterKeepsPositionInsideOutro
        )
    }

    public var canStartSleepTimerAtEndOfChapter: Bool {
        guard let track = currentTrack, !isFailedTrack(track.id) else { return false }
        switch state {
        case .playing, .paused, .stopped: break
        case .idle, .loading, .failed: return false
        }
        return resolveSleepChapterStop(at: controller.currentTime) != nil
    }

    public var isSleepTimerWaitingForChapterEnd: Bool {
        controller.sleepTimer.isActive && controller.sleepTimer.mode == .endOfChapter
    }

    @discardableResult
    public func startSleepTimerAtEndOfChapter() -> Bool {
        guard canStartSleepTimerAtEndOfChapter, let stop = resolveSleepChapterStop(at: controller.currentTime) else { return false }
        controller.startSleepTimerAtEndOfChapter()
        sleepChapterStop = stop
        observedSleepSeekCount = controller.userSeekCount
        controller.sleepChapterEndTime = stop.chapterEnd
        controller.updateSleepFade()
        touch()
        return true
    }

    public var sleepChapterStopText: String? {
        guard isSleepTimerWaitingForChapterEnd, let stop = sleepChapterStop else { return nil }
        let left = max(0, stop.chapterEnd - controller.currentTime) / Double(PlaybackRate(controller.rate.value).value)
        let clock = TimeFormatting.clock(left.rounded(.up))
        if let title = stop.chapterTitle {
            return "End of chapter, \(clock) left in \(title)"
        }
        return "End of chapter, \(clock) left"
    }

    @discardableResult
    func enforceSleepAtChapterEnd() -> Bool {
        guard isSleepTimerWaitingForChapterEnd else {
            if sleepChapterStop != nil { sleepChapterStop = nil }
            return false
        }
        guard let track = currentTrack else {
            cancelChapterSleep()
            return false
        }
        if let stop = sleepChapterStop, stop.trackID != track.id {
            cancelChapterSleep()
            return false
        }
        let seeked = controller.userSeekCount != observedSleepSeekCount
        observedSleepSeekCount = controller.userSeekCount
        var stop = sleepChapterStop
        if stop == nil || seeked || controller.currentTime + SleepChapterStop.boundaryTolerance < (stop?.chapterStart ?? 0) {
            stop = resolveSleepChapterStop(at: controller.currentTime)
        } else if let kept = stop {
            if chapterSplitBehindPlayhead(kept) {
                stop = resolveSleepChapterStop(at: controller.currentTime)
            } else {
                stop = resolveSleepChapterStop(keeping: kept) ?? resolveSleepChapterStop(at: controller.currentTime)
            }
        }
        guard let resolved = stop else {
            cancelChapterSleep()
            return false
        }
        sleepChapterStop = resolved
        controller.sleepChapterEndTime = resolved.chapterEnd
        controller.updateSleepFade()
        guard controller.isPlaying,
              controller.currentTime + SleepChapterStop.boundaryTolerance >= resolved.chapterEnd else { return false }
        let expired = controller.expireSleepTimerAtChapterEnd()
        if expired { sleepChapterStop = nil }
        return expired
    }

    private func chapterSplitBehindPlayhead(_ kept: SleepChapterStop) -> Bool {
        guard controller.currentTime + SleepChapterStop.boundaryTolerance < kept.chapterEnd else { return false }
        let activeStart = ChapterIndex.activeChapter(in: allKnownChapters, trackID: kept.trackID, at: controller.currentTime)?.startTime ?? 0
        return activeStart > kept.chapterStart + SleepChapterStop.boundaryTolerance
    }

    private func cancelChapterSleep() {
        controller.cancelSleepTimer()
        sleepChapterStop = nil
        controller.sleepChapterEndTime = nil
    }
}
