import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var upNextTimeLeft: UpNextTimeLeft {
        let current = controller.currentTrack
        let currentIsPlayable = current.map { !isFailedTrack($0.id) } ?? false
        let engineDuration = controller.duration
        let currentDuration = engineDuration > 0 ? engineDuration : (current?.duration ?? 0)
        let upcoming = upNextTracks.filter { !isFailedTrack($0.id) }
        return UpNextTimeLeft(
            currentTrackDuration: currentDuration,
            currentTrackPosition: controller.currentTime,
            hasCurrentTrack: currentIsPlayable,
            upcomingDurations: upcoming.map(\.duration),
            rate: controller.rate.value,
            upcomingRates: upcoming.map { playbackRateWhenPlayed($0).value }
        )
    }

    public var upNextSummaryWithTimeLeftText: String {
        guard let suffix = upNextTimeLeft.summarySuffix else { return upNextSummaryText }
        return upNextSummaryText + ", " + suffix
    }

    public var upNextTimeLeftDetailText: String? {
        upNextTimeLeft.detailText
    }
}

extension PlayerViewModel {
    public func playbackRateWhenPlayed(_ track: AudioTrack) -> PlaybackRate {
        effectiveRememberedSpeed(for: track) ?? defaultPlaybackRate
    }
}
