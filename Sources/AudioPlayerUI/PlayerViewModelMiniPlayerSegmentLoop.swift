import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    var miniPlayerPausedLoopForCurrentTrack: MiniPlayerPausedSegmentLoop? {
        guard let paused = pausedMiniPlayerSegmentLoop, paused.trackID == currentTrack?.id else { return nil }
        guard !controller.segmentLoop.hasMarks else { return nil }
        return paused
    }

    var miniPlayerSegmentLoopSnapshot: MiniPlayerSegmentLoopSnapshot {
        let paused = miniPlayerPausedLoopForCurrentTrack
        return MiniPlayerSegmentLoopSnapshot(
            trackID: currentTrack?.id,
            start: controller.segmentLoop.start,
            end: controller.segmentLoop.end,
            pausedStart: paused?.start,
            pausedEnd: paused?.end
        )
    }

    public var miniPlayerSegmentLoopStatusText: String? {
        guard let status = storedMiniPlayerSegmentLoopStatus else { return nil }
        guard status.snapshot == miniPlayerSegmentLoopSnapshot else { return nil }
        return status.text
    }

    func recordMiniPlayerSegmentLoopStatus(_ text: String) {
        storedMiniPlayerSegmentLoopStatus = (miniPlayerSegmentLoopSnapshot, text)
    }

    public func dismissMiniPlayerSegmentLoopStatus() {
        guard storedMiniPlayerSegmentLoopStatus != nil else { return }
        storedMiniPlayerSegmentLoopStatus = nil
        touch()
    }

    public var canMarkMiniPlayerSegmentLoop: Bool { controller.canMarkSegmentLoop }

    public var canMarkMiniPlayerSegmentLoopEnd: Bool {
        controller.canMarkSegmentLoop && (controller.segmentLoop.start != nil || miniPlayerPausedLoopForCurrentTrack?.start != nil)
    }

    public var isMiniPlayerSegmentLoopActive: Bool { controller.segmentLoop.isActive }

    public var isMiniPlayerSegmentLoopPaused: Bool {
        guard let paused = miniPlayerPausedLoopForCurrentTrack else { return false }
        return paused.end != nil
    }

    public var hasMiniPlayerSegmentLoopMarks: Bool {
        controller.segmentLoop.hasMarks || miniPlayerPausedLoopForCurrentTrack != nil
    }

    public var canToggleMiniPlayerSegmentLoop: Bool {
        controller.segmentLoop.isActive || isMiniPlayerSegmentLoopPaused
    }

    public var isMiniPlayerSegmentLoopSwitchOn: Bool { controller.segmentLoop.isActive }

    public var canJumpToMiniPlayerSegmentLoopStart: Bool {
        controller.canMarkSegmentLoop && (controller.segmentLoop.start != nil || miniPlayerPausedLoopForCurrentTrack != nil)
    }

    public var canLoopMiniPlayerCurrentChapter: Bool {
        guard controller.canMarkSegmentLoop, let track = currentTrack else { return false }
        return MiniPlayerSegmentLoopMath.chapterRange(
            chapters: allKnownChapters,
            trackID: track.id,
            at: controller.currentTime,
            duration: controller.duration
        ) != nil
    }

    public var miniPlayerSegmentLoopBadgeText: String {
        if isMiniPlayerSegmentLoopPaused { return MiniPlayerSegmentLoopText.pausedBadge }
        if controller.segmentLoop.isActive { return MiniPlayerSegmentLoopText.activeBadge }
        if controller.segmentLoop.start != nil { return MiniPlayerSegmentLoopText.startOnlyBadge }
        return MiniPlayerSegmentLoopText.idleBadge
    }

    public var miniPlayerSegmentLoopIsHighlighted: Bool {
        controller.segmentLoop.hasMarks || isMiniPlayerSegmentLoopPaused
    }

    public var miniPlayerSegmentLoopButtonHelp: String {
        MiniPlayerSegmentLoopText.buttonHelp(
            start: controller.segmentLoop.start,
            end: controller.segmentLoop.end,
            paused: isMiniPlayerSegmentLoopPaused
        )
    }

    public var miniPlayerSegmentLoopRangeText: String {
        MiniPlayerSegmentLoopText.rangeText(
            start: controller.segmentLoop.start,
            end: controller.segmentLoop.end,
            paused: miniPlayerPausedLoopForCurrentTrack
        )
    }

    public var miniPlayerSegmentLoopStartButtonTitle: String {
        guard let start = controller.segmentLoop.start else { return MiniPlayerSegmentLoopText.setStartTitle }
        return "\(MiniPlayerSegmentLoopText.setStartTitle) (A \(MiniPlayerSegmentLoopText.clock(start)))"
    }

    public var miniPlayerSegmentLoopEndButtonTitle: String {
        guard let end = controller.segmentLoop.end else { return MiniPlayerSegmentLoopText.setEndTitle }
        return "\(MiniPlayerSegmentLoopText.setEndTitle) (B \(MiniPlayerSegmentLoopText.clock(end)))"
    }

    @discardableResult
    public func markMiniPlayerSegmentLoopStart() -> Bool {
        defer { touch() }
        guard controller.canMarkSegmentLoop else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.needsTrack)
            return false
        }
        pausedMiniPlayerSegmentLoop = nil
        guard controller.markSegmentLoopStart(), let start = controller.segmentLoop.start else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.needsTrack)
            return false
        }
        recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.startMarkedStatus(at: start))
        return true
    }

    @discardableResult
    public func markMiniPlayerSegmentLoopEnd() -> Bool {
        defer { touch() }
        guard controller.canMarkSegmentLoop else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.needsTrack)
            return false
        }
        if controller.segmentLoop.start == nil, let paused = miniPlayerPausedLoopForCurrentTrack {
            _ = controller.restoreSegmentLoopStart(paused.start)
        }
        guard let start = controller.segmentLoop.start else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.needsStart)
            return false
        }
        pausedMiniPlayerSegmentLoop = nil
        guard controller.markSegmentLoopEnd(), let end = controller.segmentLoop.end else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.endTooClose)
            return false
        }
        recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.loopingStatus(start: start, end: end))
        return true
    }

    @discardableResult
    func applyMiniPlayerSegmentLoopRange(start: TimeInterval, end: TimeInterval) -> Bool {
        pausedMiniPlayerSegmentLoop = nil
        return controller.setSegmentLoop(start: start, end: end)
    }

    @discardableResult
    public func loopMiniPlayerRecentSeconds(_ seconds: TimeInterval) -> Bool {
        defer { touch() }
        guard controller.canMarkSegmentLoop else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.needsTrack)
            return false
        }
        guard let range = MiniPlayerSegmentLoopMath.recentRange(
            currentTime: controller.currentTime,
            seconds: seconds,
            duration: controller.duration
        ), applyMiniPlayerSegmentLoopRange(start: range.start, end: range.end) else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.recentTooShort(seconds: seconds))
            return false
        }
        recordMiniPlayerSegmentLoopStatus(
            MiniPlayerSegmentLoopText.recentStatus(seconds: seconds, start: range.start, end: range.end)
        )
        return true
    }

    @discardableResult
    public func loopMiniPlayerCurrentChapter() -> Bool {
        defer { touch() }
        guard controller.canMarkSegmentLoop, let track = currentTrack else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.needsTrack)
            return false
        }
        guard let range = MiniPlayerSegmentLoopMath.chapterRange(
            chapters: allKnownChapters,
            trackID: track.id,
            at: controller.currentTime,
            duration: controller.duration
        ), applyMiniPlayerSegmentLoopRange(start: range.start, end: range.end) else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.noChapters)
            return false
        }
        _ = seek(to: range.start)
        recordMiniPlayerSegmentLoopStatus(
            MiniPlayerSegmentLoopText.chapterStatus(title: range.title, start: range.start, end: range.end)
        )
        return true
    }

    @discardableResult
    public func setMiniPlayerSegmentLoopEnabled(_ enabled: Bool) -> Bool {
        defer { touch() }
        if enabled {
            guard let paused = miniPlayerPausedLoopForCurrentTrack, let end = paused.end else {
                recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.nothingToToggle)
                return false
            }
            guard controller.setSegmentLoop(start: paused.start, end: end) else {
                recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.needsTrack)
                return false
            }
            pausedMiniPlayerSegmentLoop = nil
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.resumedStatus(start: paused.start, end: end))
            return true
        }
        guard controller.segmentLoop.isActive, let trackID = controller.segmentLoop.trackID, let start = controller.segmentLoop.start else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.nothingToToggle)
            return false
        }
        let end = controller.segmentLoop.end
        pausedMiniPlayerSegmentLoop = MiniPlayerPausedSegmentLoop(trackID: trackID, start: start, end: end)
        controller.clearSegmentLoop()
        recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.pausedStatus(start: start, end: end))
        return true
    }

    @discardableResult
    public func clearMiniPlayerSegmentLoop() -> Bool {
        defer { touch() }
        guard hasMiniPlayerSegmentLoopMarks else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.nothingToClear)
            return false
        }
        pausedMiniPlayerSegmentLoop = nil
        controller.clearSegmentLoop()
        recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.clearedStatus)
        return true
    }

    @discardableResult
    public func jumpToMiniPlayerSegmentLoopStart() -> Bool {
        defer { touch() }
        guard let start = controller.segmentLoop.start ?? miniPlayerPausedLoopForCurrentTrack?.start else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.needsStart)
            return false
        }
        guard seek(to: start) else {
            recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.needsTrack)
            return false
        }
        recordMiniPlayerSegmentLoopStatus(MiniPlayerSegmentLoopText.jumpedStatus(to: start))
        return true
    }
}
