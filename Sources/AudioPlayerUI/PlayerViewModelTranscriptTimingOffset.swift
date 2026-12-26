import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var currentTranscriptTimingOffset: TimeInterval {
        guard let track = currentTrack else { return 0 }
        return TranscriptTimingOffset.offset(for: track.url, in: transcriptTimingOffsetSettings)
    }

    public var transcriptLookupTime: TimeInterval {
        TranscriptTimingOffset.transcriptTime(playbackTime: currentTime, offset: currentTranscriptTimingOffset)
    }

    public var canAdjustTranscriptTiming: Bool {
        currentTrack != nil && hasTranscriptForCurrentTrack
    }

    public var transcriptTimingOffsetText: String {
        TranscriptTimingOffset.offsetText(currentTranscriptTimingOffset)
    }

    public var transcriptTimingSummaryText: String {
        TranscriptTimingOffset.summary(settings: transcriptTimingOffsetSettings, currentOffset: currentTranscriptTimingOffset)
    }

    public var canMakeTranscriptEarlier: Bool {
        canAdjustTranscriptTiming && currentTranscriptTimingOffset < TranscriptTimingOffsetSettings.offsetLimit
    }

    public var canMakeTranscriptLater: Bool {
        canAdjustTranscriptTiming && currentTranscriptTimingOffset > -TranscriptTimingOffsetSettings.offsetLimit
    }

    public var canResetTranscriptTimingOffset: Bool {
        canAdjustTranscriptTiming && currentTranscriptTimingOffset != 0
    }

    public var adjustedTranscriptTimingTrackCount: Int {
        transcriptTimingOffsetSettings.adjustedTrackCount
    }

    public var canClearAllTranscriptTimingOffsets: Bool {
        adjustedTranscriptTimingTrackCount > 0
    }

    public var transcriptTimingStepChoices: [TimeInterval] {
        TranscriptTimingOffsetSettings.stepPresets
    }

    public func transcriptTimingStepLabel(_ step: TimeInterval) -> String {
        TranscriptTimingOffset.stepText(step)
    }

    public var currentShowTranscriptTrackCount: Int {
        transcriptShowTrackPaths().count
    }

    public var canApplyTranscriptTimingOffsetToShow: Bool {
        canAdjustTranscriptTiming && currentShowTranscriptTrackCount > 1
    }

    public var applyTranscriptTimingOffsetToShowTitle: String {
        let count = currentShowTranscriptTrackCount
        return count > 1 ? "Apply to \(count) Tracks of This Show" : "Apply to This Show"
    }

    public func transcriptDisplayTime(for cue: TranscriptCue) -> TimeInterval {
        guard transcriptTimingOffsetSettings.showsShiftedTimestamps else { return cue.startTime }
        return TranscriptTimingOffset.playbackTime(forCueTime: cue.startTime, offset: currentTranscriptTimingOffset)
    }

    public func transcriptPlaybackTime(forCueTime cueTime: TimeInterval) -> TimeInterval {
        TranscriptTimingOffset.playbackTime(forCueTime: cueTime, offset: currentTranscriptTimingOffset)
    }

    public func canAlignTranscriptCueWithPlayback(_ cue: TranscriptCue) -> Bool {
        canAdjustTranscriptTiming && currentTrackTranscriptCues.contains(cue)
    }

    @discardableResult
    public func makeTranscriptEarlier() -> Bool {
        setTranscriptTimingOffset(currentTranscriptTimingOffset + transcriptTimingOffsetSettings.stepSeconds)
    }

    @discardableResult
    public func makeTranscriptLater() -> Bool {
        setTranscriptTimingOffset(currentTranscriptTimingOffset - transcriptTimingOffsetSettings.stepSeconds)
    }

    @discardableResult
    public func resetTranscriptTimingOffset() -> Bool {
        guard canResetTranscriptTimingOffset else { return false }
        let changed = setTranscriptTimingOffset(0)
        if changed {
            transcriptTimingStatusText = "Transcript timing is back in sync"
            transcriptTimingOffsetSettings.offsetsByTrackPath = TranscriptTimingOffsetSettings.sanitizedOffsets(transcriptTimingOffsetSettings.offsetsByTrackPath)
            persistTranscriptTimingOffsetSettings()
        }
        return changed
    }

    @discardableResult
    public func setTranscriptTimingOffset(_ offset: TimeInterval) -> Bool {
        guard canAdjustTranscriptTiming, let track = currentTrack else {
            transcriptTimingErrorText = "Play a track with a transcript to adjust its timing"
            return false
        }
        guard offset.isFinite else {
            transcriptTimingErrorText = "Enter a timing offset in seconds"
            return false
        }
        guard abs(offset) <= TranscriptTimingOffsetSettings.offsetLimit + 0.0001 else {
            transcriptTimingErrorText = "Choose a timing offset between -30 and 30 seconds"
            return false
        }
        let clamped = TranscriptTimingOffsetSettings.clampedOffset(offset)
        guard clamped != currentTranscriptTimingOffset else { return false }
        transcriptTimingOffsetSettings = TranscriptTimingOffset.setting(
            offset: clamped,
            forPaths: [TranscriptTimingOffset.trackKey(for: track.url)],
            in: transcriptTimingOffsetSettings
        )
        transcriptTimingErrorText = nil
        transcriptTimingStatusText = clamped == 0
            ? "Transcript timing is back in sync"
            : "Transcript lines show \(TranscriptTimingOffset.offsetText(clamped))"
        persistTranscriptTimingOffsetSettings()
        touch()
        return true
    }

    @discardableResult
    public func alignTranscriptCueWithPlayback(_ cue: TranscriptCue) -> Bool {
        guard canAlignTranscriptCueWithPlayback(cue) else {
            transcriptTimingErrorText = "Play a track with a transcript to adjust its timing"
            return false
        }
        let offset = TranscriptTimingOffset.offsetAligning(cueTime: cue.startTime, withPlaybackTime: currentTime)
        if offset == currentTranscriptTimingOffset {
            transcriptTimingStatusText = "This line already matches the playback position"
            return false
        }
        let changed = setTranscriptTimingOffset(offset)
        if changed {
            transcriptTimingStatusText = "Synced this line to \(TimeFormatting.clock(currentTime)), \(TranscriptTimingOffset.offsetText(currentTranscriptTimingOffset))"
        }
        return changed
    }

    @discardableResult
    public func applyTranscriptTimingOffsetToCurrentShow() -> Bool {
        guard canAdjustTranscriptTiming, let track = currentTrack else { return false }
        let paths = transcriptShowTrackPaths()
        guard paths.count > 1 else {
            transcriptTimingErrorText = "No other tracks of this show are in the library"
            return false
        }
        let offset = currentTranscriptTimingOffset
        let updated = TranscriptTimingOffset.setting(offset: offset, forPaths: paths, in: transcriptTimingOffsetSettings)
        guard updated != transcriptTimingOffsetSettings else {
            transcriptTimingStatusText = "Every track of this show already uses this timing"
            return false
        }
        transcriptTimingOffsetSettings = updated
        transcriptTimingErrorText = nil
        let showName = CatchUpPlanner.showKeyAndName(for: track).name
        transcriptTimingStatusText = offset == 0
            ? "Cleared transcript timing for \(paths.count) tracks of \(showName)"
            : "Applied \(TranscriptTimingOffset.offsetText(offset)) to \(paths.count) tracks of \(showName)"
        persistTranscriptTimingOffsetSettings()
        touch()
        return true
    }

    @discardableResult
    public func setTranscriptTimingStep(_ step: TimeInterval) -> Bool {
        guard TranscriptTimingOffsetSettings.stepPresets.contains(step) else {
            transcriptTimingErrorText = "Choose a step of 0.1, 0.25, 0.5, 1 or 2 seconds"
            return false
        }
        guard transcriptTimingOffsetSettings.stepSeconds != step else { return false }
        transcriptTimingOffsetSettings.stepSeconds = step
        transcriptTimingErrorText = nil
        transcriptTimingStatusText = "Timing buttons move the transcript by \(TranscriptTimingOffset.stepText(step))"
        persistTranscriptTimingOffsetSettings()
        touch()
        return true
    }

    @discardableResult
    public func setShowsShiftedTranscriptTimestamps(_ shows: Bool) -> Bool {
        guard transcriptTimingOffsetSettings.showsShiftedTimestamps != shows else { return false }
        transcriptTimingOffsetSettings.showsShiftedTimestamps = shows
        transcriptTimingStatusText = shows
            ? "Line times show when each line plays"
            : "Line times show the times written in the transcript file"
        persistTranscriptTimingOffsetSettings()
        touch()
        return true
    }

    @discardableResult
    public func clearAllTranscriptTimingOffsets() -> Bool {
        guard canClearAllTranscriptTimingOffsets else { return false }
        let count = adjustedTranscriptTimingTrackCount
        transcriptTimingOffsetSettings.offsetsByTrackPath = [:]
        transcriptTimingErrorText = nil
        transcriptTimingStatusText = count == 1 ? "Cleared transcript timing for 1 track" : "Cleared transcript timing for \(count) tracks"
        persistTranscriptTimingOffsetSettings()
        touch()
        return true
    }

    public func dismissTranscriptTimingRecoveryWarning() {
        transcriptTimingRecoveryWarningText = nil
    }

    private func transcriptShowTrackPaths() -> [String] {
        guard let track = currentTrack else { return [] }
        let key = CatchUpPlanner.showKeyAndName(for: track).key
        var paths: [String] = []
        var seen = Set<String>()
        for candidate in library + controller.queue where CatchUpPlanner.showKeyAndName(for: candidate).key == key {
            let path = TranscriptTimingOffset.trackKey(for: candidate.url)
            if seen.insert(path).inserted {
                paths.append(path)
            }
        }
        let currentPath = TranscriptTimingOffset.trackKey(for: track.url)
        if seen.insert(currentPath).inserted {
            paths.append(currentPath)
        }
        return paths
    }

    private func persistTranscriptTimingOffsetSettings() {
        transcriptTimingOffsetStore?.saveTranscriptTimingOffsetSettings(transcriptTimingOffsetSettings)
    }
}
