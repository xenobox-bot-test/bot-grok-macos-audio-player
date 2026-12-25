import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var chapterRemaining: ChapterRemaining? {
        guard let current = controller.currentTrack, !isFailedTrack(current.id) else { return nil }
        let engineDuration = controller.duration
        let duration = engineDuration > 0 ? engineDuration : current.duration
        let trim = currentShowTrim
        let position = controller.currentTime
        let insideOutro = ShowTrimTiming.reachedOutro(
            currentTime: position,
            outroSeconds: trim?.outroSeconds ?? 0,
            introSeconds: trim?.introSeconds ?? 0,
            duration: duration
        )
        return ChapterRemaining.calculate(
            chapters: allKnownChapters,
            trackID: current.id,
            position: position,
            duration: duration,
            rate: controller.rate.value,
            introSeconds: trim?.introSeconds ?? 0,
            outroSeconds: trim?.outroSeconds ?? 0,
            keepsPositionInsideOutro: insideOutro || isSegmentLoopActive,
            silenceSkippingEnabled: controller.isSilenceSkippingEnabled,
            silenceRanges: controller.silenceRanges
        )
    }

    public func chapterRemainingText(at now: Date) -> String? {
        guard let remaining = chapterRemaining else { return nil }
        let finish = now.addingTimeInterval(remaining.listeningSecondsLeft)
        return ChapterRemainingFormatting.playerText(
            listeningSeconds: remaining.listeningSecondsLeft,
            finishClock: FinishTimeFormatting.clockText(for: finish, relativeTo: now),
            isPlaying: isPlaying
        )
    }

    public var activeChapterRemainingRowText: String? {
        chapterRemaining.map { ChapterRemainingFormatting.rowText(listeningSeconds: $0.listeningSecondsLeft) }
    }

    public func chapterRemainingDetailText(at now: Date) -> String? {
        guard let remaining = chapterRemaining else { return nil }
        let finish = now.addingTimeInterval(remaining.listeningSecondsLeft)
        return ChapterRemainingFormatting.detailText(remaining, isPlaying: isPlaying)
            + ", ends "
            + FinishTimeFormatting.clockText(for: finish, relativeTo: now)
    }
}
