import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    func rememberPositionBeforeJump(trackID: UUID?, from origin: TimeInterval, succeeded: Bool) {
        guard succeeded, let trackID, currentTrack?.id == trackID else { return }
        forgetSeekReturnHistoryIfPlaybackStoppedOrFinished()
        seekReturnStopCount = controller.playbackStopCount
        seekReturnHistory.recordJump(trackID: trackID, from: origin, to: controller.currentTime)
    }

    private var seekReturnHistoryIsFromEarlierPlayback: Bool {
        !seekReturnHistory.isEmpty && seekReturnStopCount != controller.playbackStopCount
    }

    private func forgetSeekReturnHistoryIfPlaybackStoppedOrFinished() {
        guard seekReturnHistoryIsFromEarlierPlayback else { return }
        seekReturnHistory.removeAll()
    }

    public var previousSeekPosition: SeekReturnPoint? {
        guard !seekReturnHistoryIsFromEarlierPlayback else { return nil }
        return seekReturnHistory.latestPoint(for: currentTrack?.id)
    }

    public var canReturnToPreviousSeekPosition: Bool {
        previousSeekPosition != nil && controller.duration > 0
    }

    public var returnToPreviousSeekPositionTitle: String? {
        guard canReturnToPreviousSeekPosition, let point = previousSeekPosition else { return nil }
        return "Back to \(TimeFormatting.clock(point.time))"
    }

    public var returnToPreviousSeekPositionHelp: String {
        guard canReturnToPreviousSeekPosition, let point = previousSeekPosition else {
            return "Available after jumping to another time in this track"
        }
        let count = seekReturnHistoryIsFromEarlierPlayback ? 0 : seekReturnHistory.points.count
        let earlier = count > 1 ? ", \(count - 1) earlier \(count - 1 == 1 ? "jump" : "jumps") after that" : ""
        return "Return to \(TimeFormatting.clock(point.time)), where playback was before the last jump\(earlier)"
    }

    @discardableResult
    public func returnToPreviousSeekPosition() -> Bool {
        forgetSeekReturnHistoryIfPlaybackStoppedOrFinished()
        guard canReturnToPreviousSeekPosition,
              let point = seekReturnHistory.latestPoint(for: currentTrack?.id) else { return false }
        guard controller.seek(to: point.time) else { return false }
        _ = seekReturnHistory.takeLatestPoint(for: point.trackID)
        rebaseMiniPlayerSavings()
        touch()
        return true
    }

    public func clearPreviousSeekPositions() {
        guard !seekReturnHistory.isEmpty else { return }
        seekReturnHistory.removeAll()
        touch()
    }
}
