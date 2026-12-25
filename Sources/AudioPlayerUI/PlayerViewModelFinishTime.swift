import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private func showTrim(for track: AudioTrack) -> ShowTrim? {
        guard let key = ShowIdentity.key(for: track) else { return nil }
        return ShowTrimLog.entry(forShowKey: key, in: showTrims)
    }

    public var finishTimeCurrentTrack: FinishTimeTrack? {
        guard let current = controller.currentTrack, !isFailedTrack(current.id) else { return nil }
        let engineDuration = controller.duration
        let duration = engineDuration > 0 ? engineDuration : current.duration
        let trim = showTrim(for: current)
        let position = controller.currentTime
        let insideOutro = ShowTrimTiming.reachedOutro(
            currentTime: position,
            outroSeconds: trim?.outroSeconds ?? 0,
            introSeconds: trim?.introSeconds ?? 0,
            duration: duration
        )
        return FinishTimeTrack(
            duration: duration,
            startPosition: position,
            rate: controller.rate.value,
            introSeconds: trim?.introSeconds ?? 0,
            outroSeconds: trim?.outroSeconds ?? 0,
            keepsPositionInsideOutro: insideOutro || isSegmentLoopActive
        )
    }

    public func finishTimeUpcomingTrack(_ track: AudioTrack) -> FinishTimeTrack {
        let trim = showTrim(for: track)
        let resume = controller.resumeStore?.position(for: track.id)
        let start = resume.flatMap { $0 < track.duration ? $0 : nil } ?? 0
        let insideOutro = ShowTrimTiming.reachedOutro(
            currentTime: start,
            outroSeconds: trim?.outroSeconds ?? 0,
            introSeconds: trim?.introSeconds ?? 0,
            duration: track.duration
        )
        return FinishTimeTrack(
            duration: track.duration,
            startPosition: start,
            rate: playbackRateWhenPlayed(track).value,
            introSeconds: trim?.introSeconds ?? 0,
            outroSeconds: trim?.outroSeconds ?? 0,
            keepsPositionInsideOutro: insideOutro
        )
    }

    public var finishTimeEstimate: FinishTimeEstimate {
        FinishTimeEstimate(
            currentTrack: finishTimeCurrentTrack,
            upcomingTracks: upNextTracks.filter { !isFailedTrack($0.id) }.map(finishTimeUpcomingTrack),
            repeatsCurrentTrack: repeatMode == .one
        )
    }

    public func currentTrackFinishTimeText(at now: Date) -> String? {
        guard let finish = finishTimeEstimate.currentTrackFinish(from: now) else { return nil }
        return FinishTimeFormatting.currentTrackText(
            clock: FinishTimeFormatting.clockText(for: finish, relativeTo: now),
            isPlaying: isPlaying
        )
    }

    public func queueFinishTimeText(at now: Date) -> String? {
        guard let finish = finishTimeEstimate.queueFinish(from: now) else { return nil }
        return FinishTimeFormatting.queueText(
            clock: FinishTimeFormatting.clockText(for: finish, relativeTo: now),
            isPlaying: isPlaying
        )
    }

    public func finishTimeDetailText(at now: Date) -> String? {
        let estimate = finishTimeEstimate
        var parts: [String] = []
        if let seconds = estimate.currentTrackListeningSeconds {
            parts.append(UpNextTimeLeft.durationText(seconds) + " of listening left in this track")
        }
        if estimate.showsQueueFinish {
            let noun = estimate.upcomingTrackCount == 1 ? "track" : "tracks"
            parts.append(UpNextTimeLeft.durationText(estimate.queueListeningSeconds) + " until this track and \(estimate.upcomingTrackCount) upcoming \(noun) finish")
        }
        if estimate.repeatsCurrentTrack {
            parts.append("Repeat One keeps replaying this track")
        }
        if !isPlaying, !parts.isEmpty {
            parts.append("counted from now as if playback resumes")
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
