import Foundation

public enum TrackNavigationResult: Equatable, Sendable {
    case moved(AudioTrack)
    case reachedBoundary
    case failed(PlaybackFailure)
}

@MainActor
public final class PlaybackController {
    public private(set) var playlist: Playlist
    public private(set) var stateMachine = PlaybackStateMachine()
    public private(set) var rate = PlaybackRate.normal
    public private(set) var volume = PlaybackVolume.default
    public private(set) var isMuted = false
    public private(set) var stereoBalance = StereoBalance.center
    public private(set) var outputDeviceUID: String?
    public var wrapsAtBoundaries = false
    public private(set) var repeatMode: RepeatMode = .off
    public private(set) var isShuffleEnabled = false
    public private(set) var shuffleOrder = ShuffleOrder()
    public private(set) var segmentLoop = SegmentLoop()
    public private(set) var chapterRepeat = ChapterRepeat()
    public private(set) var introSkipSeconds: TimeInterval = 0
    public private(set) var outroSkipSeconds: TimeInterval = 0
    public private(set) var introSkipCount = 0
    public private(set) var outroSkipCount = 0
    private var introSkipArmed = false
    private var outroSkipHeldForChosenPosition = false
    public var showTrimProvider: ((AudioTrack) -> ShowTrim?)?
    public private(set) var resumeRewindSeconds = ResumeRewind.off
    public private(set) var resumeRewindCount = 0
    public private(set) var lastResumeRewindSeconds: TimeInterval = 0

    private let engine: any AudioEngine
    private var loadedTrackID: UUID?
    public let resumeStore: (any ResumePositionStore)?
    public private(set) var isSilenceSkippingEnabled = false
    public private(set) var silenceRanges: [SilenceRange] = []
    public private(set) var sleepTimer = SleepTimer()
    public private(set) var userSeekCount = 0
    public var sleepChapterEndTime: TimeInterval?
    public var chapterPlaylistFinishHandler: (() -> Void)?
    public private(set) var isSleepFadeOutEnabled = false
    public private(set) var sleepFadeGain: Float = 1
    public private(set) var crossfade = TrackCrossfade()
    public private(set) var crossfadeGain: Float = 1
    private var crossfadeFadeInPending = false
    public private(set) var playbackFadeIn = PlaybackFadeInRamp()
    public private(set) var playbackFadeInGain: Float = 1
    public private(set) var pauseFadeOutSettings = PauseFadeOutSettings.standard
    public private(set) var pauseFadeOut = PauseFadeOutRamp()
    public private(set) var pauseFadeOutGain: Float = 1
    public private(set) var completedPauseFadeOutCount = 0
    private var playbackPausedAfterStart = false
    public var analyzesSilenceOnLoad = true
    public var silenceSettings = SilenceDetectionSettings()
    public var errorRecoveryPolicy = ErrorRecoveryPolicy.automatic
    public private(set) var errorHistory: [PlaybackErrorRecord] = []
    public private(set) var lastRecoveryOutcome: RecoveryOutcome = .noError
    public private(set) var currentError: PlaybackErrorRecord?
    public private(set) var isErrorBannerDismissed = false
    public private(set) var playbackStopCount = 0
    public private(set) var finishedPlaybackCount = 0
    public private(set) var lastFinishedTrackID: UUID?
    public private(set) var sleepStoppedFinishCount = 0
    public private(set) var sleepPauseCount = 0

    public init(
        playlist: Playlist = Playlist(),
        engine: any AudioEngine,
        resumeStore: (any ResumePositionStore)? = nil
    ) {
        self.playlist = playlist
        self.engine = engine
        self.resumeStore = resumeStore
        if let finishingEngine = engine as? AVFoundationAudioEngine {
            let previousFinishHandler = finishingEngine.onFinish
            finishingEngine.onFinish = { [weak self] in
                previousFinishHandler?()
                self?.trackDidFinish()
            }
        }
    }

    public func saveCurrentPosition() {
        guard let resumeStore, let track = stateMachine.currentTrackID, engine.isLoaded else { return }
        if case .failed = stateMachine.state { return }
        guard loadedTrackID == track else { return }
        resumeStore.save(position: engine.currentTime, duration: engine.duration, for: track)
    }

    public func setShowTrim(introSeconds: TimeInterval, outroSeconds: TimeInterval) {
        introSkipSeconds = ShowTrim.sanitized(introSeconds)
        outroSkipSeconds = ShowTrim.sanitized(outroSeconds)
    }

    @discardableResult
    public func skipIntroIfArmed() -> Bool {
        guard introSkipArmed, stateMachine.isPlaying, engine.isLoaded else { return false }
        introSkipArmed = false
        guard let target = ShowTrimTiming.introTarget(introSeconds: introSkipSeconds, outroSeconds: outroSkipSeconds, duration: engine.duration) else { return false }
        guard engine.currentTime < target else { return false }
        engine.currentTime = target
        introSkipCount += 1
        return true
    }

    @discardableResult
    public func skipOutroIfNeeded() -> Bool {
        guard stateMachine.isPlaying, engine.isLoaded, !segmentLoop.isActive, !chapterRepeat.isActive else { return false }
        guard !outroSkipHeldForChosenPosition else { return false }
        guard ShowTrimTiming.reachedOutro(currentTime: engine.currentTime, outroSeconds: outroSkipSeconds, introSeconds: introSkipSeconds, duration: engine.duration) else { return false }
        outroSkipCount += 1
        trackDidFinish()
        return true
    }

    private func isInsideOutro(_ time: TimeInterval) -> Bool {
        ShowTrimTiming.reachedOutro(currentTime: time, outroSeconds: outroSkipSeconds, introSeconds: introSkipSeconds, duration: engine.duration)
    }

    public private(set) var chapterAudioLoadCount = 0

    public var supportsChapterAudioProcessing: Bool {
        engine is ChapterAudioProcessingEngine
    }

    public func setChapterAudioProcessing(_ processing: ChapterAudioProcessing?, level: ChapterAudioLevel? = nil) throws {
        guard let processingEngine = engine as? ChapterAudioProcessingEngine else {
            if let processing, !processing.isNeutral {
                throw ChapterPlaylistError.invalid("This audio output does not support equalizer or loudness processing")
            }
            return
        }
        try processingEngine.setChapterAudioProcessing(processing, level: level)
    }

    public func setChapterSilenceSettings(enabled: Bool, settings: SilenceDetectionSettings) {
        let changed = silenceSettings != settings
        silenceSettings = settings
        if changed && (enabled || isSilenceSkippingEnabled) {
            refreshSilenceAnalysis()
        }
        setSilenceSkipping(enabled: enabled)
    }

    public func setSilenceSkipping(enabled: Bool) {
        isSilenceSkippingEnabled = enabled
        if enabled {
            skipSilenceIfNeeded()
        }
    }

    public func setSilenceRanges(_ ranges: [SilenceRange]) {
        silenceRanges = SilenceSkipper.merged(ranges)
    }

    @discardableResult
    public func setSilenceThreshold(dBFS: Double) -> Bool {
        guard dBFS.isFinite else { return false }
        silenceSettings.thresholdDBFS = min(dBFS, 0)
        refreshSilenceAnalysis()
        return true
    }

    public func refreshSilenceAnalysis() {
        guard analyzesSilenceOnLoad else { return }
        guard let track = playlist.currentTrack, loadedTrackID == track.id else { return }
        analyzeSilence(for: track)
    }

    @discardableResult
    public func skipSilenceIfNeeded() -> Bool {
        guard isSilenceSkippingEnabled, stateMachine.isPlaying else { return false }
        guard let target = SilenceSkipper.skipTarget(at: engine.currentTime, ranges: silenceRanges) else { return false }
        if target >= engine.duration {
            trackDidFinish()
            return true
        }
        engine.currentTime = target
        return true
    }

    public func startSleepTimer(duration: TimeInterval) {
        sleepTimer.start(duration: duration)
        updateSleepFade()
    }

    public func startSleepTimer(minutes: Double) {
        sleepTimer.start(minutes: minutes)
        updateSleepFade()
    }

    public func startSleepTimerAtClockTime(_ time: SleepClockTime, remaining seconds: TimeInterval, stopsTomorrow: Bool) {
        sleepTimer.startAtClockTime(time, remaining: seconds, stopsTomorrow: stopsTomorrow)
        updateSleepFade()
    }

    public func startSleepTimerAtEndOfTrack() {
        sleepTimer.startAtEndOfTrack()
        updateSleepFade()
    }

    public func startSleepTimerAtEndOfChapter() {
        sleepTimer.startAtEndOfChapter()
        updateSleepFade()
    }

    @discardableResult
    public func startSleepTimerAtEndOfQueue() {
        sleepTimer.startAtEndOfQueue()
        sleepChapterEndTime = nil
        updateSleepFade()
    }

    @discardableResult
    public func startSleepTimerAfterEpisodes(_ count: Int) -> Bool {
        guard sleepTimer.startAfterEpisodes(count) else { return false }
        sleepChapterEndTime = nil
        updateSleepFade()
        return true
    }

    @discardableResult
    public func addEpisodeToSleepTimer() -> Bool {
        guard sleepTimer.addEpisode() else { return false }
        updateSleepFade()
        return true
    }

    public var isSleepTimerCountingEpisodes: Bool {
        sleepTimer.isCountingEpisodes
    }

    public var isSleepTimerWaitingForQueueEnd: Bool {
        sleepTimer.isActive && sleepTimer.mode == .endOfQueue
    }

    public var tracksLeftAfterCurrentInQueue: Int {
        upcomingTrackIDs().count
    }

    public func expireSleepTimerAtChapterEnd() -> Bool {
        guard sleepTimer.chapterDidEnd() else { return false }
        pauseForSleepTimer()
        sleepTimer.acknowledgeExpiration()
        sleepChapterEndTime = nil
        updateSleepFade()
        return true
    }

    @discardableResult
    public func extendSleepTimer(by seconds: TimeInterval) -> Bool {
        let extended = sleepTimer.extend(by: seconds)
        updateSleepFade()
        return extended
    }

    public func cancelSleepTimer() {
        sleepTimer.cancel()
        sleepChapterEndTime = nil
        updateSleepFade()
    }

    public func setSleepFadeOut(enabled: Bool) {
        isSleepFadeOutEnabled = enabled
        updateSleepFade()
    }

    public var isSleepFadingOut: Bool {
        sleepFadeGain < 1
    }

    public var sleepFadeRemainingTime: TimeInterval {
        guard sleepTimer.isActive else { return .infinity }
        if sleepTimer.countsDown {
            return sleepTimer.remaining
        }
        guard engine.isLoaded else { return .infinity }
        if sleepTimer.mode == .endOfChapter {
            guard let end = sleepChapterEndTime else { return .infinity }
            return SleepFadeOut.remainingTrackTime(currentTime: engine.currentTime, duration: end, rate: rate.value)
        }
        if sleepTimer.mode == .endOfQueue, !upcomingTrackIDs().isEmpty {
            return .infinity
        }
        if sleepTimer.mode == .episodeCount, sleepTimer.remainingEpisodes > 1 {
            return .infinity
        }
        return SleepFadeOut.remainingTrackTime(currentTime: engine.currentTime, duration: sleepFadeTrackEnd, rate: rate.value)
    }

    private var sleepFadeTrackEnd: TimeInterval {
        guard !segmentLoop.isActive, !outroSkipHeldForChosenPosition else { return engine.duration }
        return ShowTrimTiming.outroStart(outroSeconds: outroSkipSeconds, introSeconds: introSkipSeconds, duration: engine.duration) ?? engine.duration
    }

    public func setCrossfade(enabled: Bool) {
        crossfade.setEnabled(enabled)
        if !enabled {
            crossfadeFadeInPending = false
        }
        updateCrossfadeGain()
    }

    public func setCrossfadeLength(_ length: TrackCrossfadeLength) {
        crossfade.setLength(length)
        updateCrossfadeGain()
    }

    private var crossfadeTrackEnd: TimeInterval {
        if outroSkipHeldForChosenPosition { return engine.duration }
        return ShowTrimTiming.outroStart(outroSeconds: outroSkipSeconds, introSeconds: introSkipSeconds, duration: engine.duration) ?? engine.duration
    }

    private var crossfadeTrackSeconds: TimeInterval {
        let speed = rate.value.isFinite && rate.value > 0 ? Double(rate.value) : 1
        return max(0, crossfadeTrackEnd) / speed
    }

    private var crossfadeRemainingWallTime: TimeInterval {
        guard engine.isLoaded, engine.duration > 0 else { return .infinity }
        return SleepFadeOut.remainingTrackTime(currentTime: engine.currentTime, duration: crossfadeTrackEnd, rate: rate.value)
    }

    private var isCrossfadeFadeOutSuppressed: Bool {
        segmentLoop.isActive || chapterRepeat.isActive || !stateMachine.isPlaying
    }

    public var isCrossfadingOut: Bool {
        crossfade.fadeOutGain(
            remainingWallTime: crossfadeRemainingWallTime,
            trackSeconds: crossfadeTrackSeconds,
            suppressed: isCrossfadeFadeOutSuppressed
        ) < 1
    }

    public var isCrossfadingIn: Bool { crossfade.isFadingIn }

    public func updateCrossfadeGain() {
        let gain = crossfade.gain(
            remainingWallTime: crossfadeRemainingWallTime,
            trackSeconds: crossfadeTrackSeconds,
            fadeOutSuppressed: isCrossfadeFadeOutSuppressed
        )
        guard gain != crossfadeGain else { return }
        crossfadeGain = gain
        applyVolume()
    }

    public func updateSleepFade() {
        let gain = isSleepFadeOutEnabled ? SleepFadeOut.gain(remaining: sleepFadeRemainingTime) : 1
        guard gain != sleepFadeGain else { return }
        sleepFadeGain = gain
        applyVolume()
    }

    @discardableResult
    public func advanceSleepTimer(by seconds: TimeInterval) -> Bool {
        let expired = sleepTimer.advance(by: seconds)
        if expired {
            pauseForSleepTimer()
        }
        updateSleepFade()
        return expired
    }

    public var canMarkSegmentLoop: Bool {
        guard engine.isLoaded, loadedTrackID != nil, engine.duration > 0 else { return false }
        if case .failed = stateMachine.state { return false }
        return true
    }

    @discardableResult
    public func markSegmentLoopStart() -> Bool {
        guard canMarkSegmentLoop, let trackID = loadedTrackID else { return false }
        segmentLoop.markStart(at: engine.currentTime, trackID: trackID)
        chapterRepeat.clear()
        return segmentLoop.start != nil
    }

    @discardableResult
    public func markSegmentLoopEnd() -> Bool {
        guard canMarkSegmentLoop, let trackID = loadedTrackID else { return false }
        return segmentLoop.markEnd(at: min(engine.currentTime, engine.duration), trackID: trackID)
    }

    public func clearSegmentLoop() {
        segmentLoop.clear()
    }

    @discardableResult
    public func setSegmentLoop(start: TimeInterval, end: TimeInterval) -> Bool {
        guard canMarkSegmentLoop, let trackID = loadedTrackID else { return false }
        guard segmentLoop.setRange(start: start, end: min(end, engine.duration), trackID: trackID) else { return false }
        chapterRepeat.clear()
        return true
    }

    @discardableResult
    public func restoreSegmentLoopStart(_ start: TimeInterval) -> Bool {
        guard canMarkSegmentLoop, let trackID = loadedTrackID, start.isFinite else { return false }
        segmentLoop.restoreStart(start, trackID: trackID)
        chapterRepeat.clear()
        return true
    }

    @discardableResult
    public func startChapterRepeat(_ range: ChapterRepeatRange) -> Bool {
        guard engine.isLoaded, loadedTrackID == range.trackID else { return false }
        if case .failed = stateMachine.state { return false }
        segmentLoop.clear()
        chapterRepeat.clear()
        return chapterRepeat.start(range)
    }

    public func updateChapterRepeatBounds(_ range: ChapterRepeatRange) {
        chapterRepeat.updateBounds(range)
    }

    public func clearChapterRepeat() {
        chapterRepeat.clear()
    }

    @discardableResult
    public func returnPlayheadToChapterRepeatStartIfBehind() -> Bool {
        guard engine.isLoaded, let range = chapterRepeat.range, range.trackID == loadedTrackID else { return false }
        let time = engine.currentTime
        guard time.isFinite, time + ChapterRepeat.boundaryTolerance < range.chapterStart else { return false }
        engine.currentTime = PlaybackTime.clamped(range.chapterStart, duration: engine.duration)
        saveCurrentPosition()
        updateSleepFade()
        return true
    }

    @discardableResult
    public func enforceChapterRepeat() -> Bool {
        guard stateMachine.isPlaying, engine.isLoaded else { return false }
        guard let target = chapterRepeat.loopBackTarget(at: engine.currentTime, trackID: loadedTrackID) else { return false }
        engine.currentTime = PlaybackTime.clamped(target, duration: engine.duration)
        chapterRepeat.recordLoop()
        saveCurrentPosition()
        updateSleepFade()
        return true
    }

    private func restartChapterRepeatAfterTrackEnd() -> Bool {
        guard engine.isLoaded else { return false }
        guard chapterRepeat.restartsAfterTrackEnd(trackID: loadedTrackID, duration: engine.duration) else { return false }
        guard let start = chapterRepeat.range?.chapterStart else { return false }
        if sleepTimer.isActive, sleepTimer.mode == .endOfTrack || sleepTimer.mode == .endOfChapter || sleepTimer.mode == .endOfQueue || sleepTimer.mode == .episodeCount {
            return false
        }
        engine.currentTime = PlaybackTime.clamped(start, duration: engine.duration)
        _ = engine.play()
        chapterRepeat.recordLoop()
        saveCurrentPosition()
        updateSleepFade()
        return true
    }

    @discardableResult
    public func enforceSegmentLoop() -> Bool {
        guard stateMachine.isPlaying, engine.isLoaded else { return false }
        guard let target = segmentLoop.loopBackTarget(at: engine.currentTime, trackID: loadedTrackID) else { return false }
        engine.currentTime = PlaybackTime.clamped(target, duration: engine.duration)
        return true
    }

    @discardableResult
    public func movePlayheadForAutomaticSkip(to time: TimeInterval) -> Bool {
        guard stateMachine.isPlaying, engine.isLoaded, time.isFinite else { return false }
        let duration = engine.duration
        if duration > 0, time >= duration - 0.001 {
            trackDidFinish()
            return true
        }
        let clamped = PlaybackTime.clamped(time, duration: duration)
        guard clamped > engine.currentTime else { return false }
        engine.currentTime = clamped
        saveCurrentPosition()
        updateSleepFade()
        return true
    }

    @discardableResult
    public func tick(elapsed: TimeInterval) -> Bool {
        skipIntroIfArmed()
        skipSilenceIfNeeded()
        enforceSegmentLoop()
        skipOutroIfNeeded()
        crossfade.advanceFadeIn(by: elapsed, isPlaying: stateMachine.isPlaying)
        updateCrossfadeGain()
        playbackFadeIn.advance(by: elapsed, isPlaying: stateMachine.isPlaying)
        updatePlaybackFadeInGain()
        advancePauseFadeOut(by: elapsed)
        return advanceSleepTimer(by: elapsed)
    }

    private func pauseForSleepTimer() {
        sleepPauseCount += 1
        if stateMachine.canHandle(.pause), stateMachine.isPlaying {
            playbackPausedAfterStart = true
            engine.pause()
            _ = try? stateMachine.handle(.pause)
        }
        cancelPlaybackFadeIn()
        cancelPauseFadeOut()
        saveCurrentPosition()
    }

    private func analyzeSilence(for track: AudioTrack) {
        guard analyzesSilenceOnLoad else {
            silenceRanges = []
            return
        }
        let detected = (try? SilenceDetector.detectSilence(inFileAt: track.url, settings: silenceSettings)) ?? []
        silenceRanges = SilenceSkipper.merged(detected)
    }

    public var state: PlaybackState { stateMachine.state }

    public var currentTrack: AudioTrack? { playlist.currentTrack }

    public var duration: TimeInterval { engine.duration }

    public var currentTime: TimeInterval { engine.currentTime }

    public var isPlaying: Bool { stateMachine.isPlaying }

    public func setPlaylist(_ newPlaylist: Playlist) {
        saveCurrentPosition()
        playlist = newPlaylist
        segmentLoop.clear()
        chapterRepeat.clear()
        silenceRanges = []
        engine.stop()
        _ = try? stateMachine.handle(.reset)
    }

    @discardableResult
    public func append(_ track: AudioTrack) -> Bool {
        playlist.append(track)
    }

    public var queue: [AudioTrack] { playlist.tracks }

    @discardableResult
    public func enqueue(_ track: AudioTrack) -> Bool {
        playlist.append(track)
    }

    @discardableResult
    public func removeFromQueue(id: UUID) -> Bool {
        let wasCurrent = playlist.currentTrackID == id
        let wasPlaying = stateMachine.isPlaying
        let shuffledSuccessor = wasCurrent && isShuffleEnabled ? shuffledSuccessorAfterRemovingCurrent() : nil
        guard playlist.remove(id: id) != nil else { return false }
        if let shuffledSuccessor, playlist.contains(shuffledSuccessor) {
            playlist.select(id: shuffledSuccessor)
        }
        if isShuffleEnabled {
            shuffleOrder.synchronize(trackIDs: playlist.tracks.map(\.id), currentID: playlist.currentTrackID)
        }
        guard wasCurrent else { return true }
        segmentLoop.clear()
        chapterRepeat.clear()
        resumeStore?.remove(trackID: id)
        engine.stop()
        silenceRanges = []
        _ = try? stateMachine.handle(.reset)
        if wasPlaying, playlist.currentTrack != nil {
            play()
        }
        return true
    }

    private func shuffledSuccessorAfterRemovingCurrent() -> UUID? {
        syncShuffleOrder()
        if let next = shuffleOrder.nextID(wraps: false) {
            return next
        }
        if wrapsNavigation, let wrapped = shuffleOrder.nextID(wraps: true), wrapped != shuffleOrder.current {
            return wrapped
        }
        return shuffleOrder.previousID(wraps: false)
    }

    @discardableResult
    public func moveInQueue(from source: Int, to destination: Int) -> Bool {
        playlist.move(from: source, to: destination)
    }

    @discardableResult
    public func playNext(_ track: AudioTrack) -> Bool {
        let placed = playlist.placeAfterCurrent(track)
        guard isShuffleEnabled else { return placed }
        syncShuffleOrder()
        let before = shuffleOrder.order
        shuffleOrder.placeAfterCurrent(track.id, currentID: playlist.currentTrackID)
        return placed || shuffleOrder.order != before
    }

    public func isNextInPlaybackOrder(_ id: UUID) -> Bool {
        guard playlist.contains(id), playlist.currentTrackID != id else { return false }
        if isShuffleEnabled, playlist.count > 1 {
            guard let currentID = playlist.currentTrackID else {
                return shuffleOrder.order.first == id
            }
            guard let index = shuffleOrder.order.firstIndex(of: currentID) else {
                return shuffleOrder.order.first == id
            }
            if index + 1 < shuffleOrder.order.count {
                return shuffleOrder.order[index + 1] == id
            }
            return wrapsNavigation && shuffleOrder.order.first == id
        }
        guard let currentIndex = playlist.currentIndex else {
            return playlist.tracks.first?.id == id
        }
        if currentIndex + 1 < playlist.count {
            return playlist.tracks[currentIndex + 1].id == id
        }
        return wrapsNavigation && playlist.tracks.first?.id == id
    }

    public struct QueueArrangement: Equatable, Sendable {
        public var tracks: [AudioTrack]
        public var currentTrackID: UUID?
        public var shuffleOrder: [UUID]
        public var shufflePosition: Int
        public var isShuffleEnabled: Bool

        public init(tracks: [AudioTrack], currentTrackID: UUID?, shuffleOrder: [UUID], shufflePosition: Int, isShuffleEnabled: Bool) {
            self.tracks = tracks
            self.currentTrackID = currentTrackID
            self.shuffleOrder = shuffleOrder
            self.shufflePosition = shufflePosition
            self.isShuffleEnabled = isShuffleEnabled
        }
    }

    @discardableResult
    public func playLast(_ track: AudioTrack) -> Bool {
        guard playlist.currentTrackID != track.id else { return false }
        let placed = playlist.placeAtEnd(track)
        guard isShuffleEnabled else { return placed }
        syncShuffleOrder()
        let moved = shuffleOrder.placeAtEnd(track.id, currentID: playlist.currentTrackID)
        return placed || moved
    }

    public func isLastInPlaybackOrder(_ id: UUID) -> Bool {
        guard playlist.contains(id), playlist.currentTrackID != id else { return false }
        if isShuffleEnabled, playlist.count > 1 {
            syncShuffleOrder()
            return shuffleOrder.order.last == id
        }
        return playlist.tracks.last?.id == id
    }

    public func upcomingTrackIDs() -> [UUID] {
        if isShuffleEnabled, playlist.count > 1 {
            syncShuffleOrder()
            return shuffleOrder.upcomingIDs(currentID: playlist.currentTrackID).filter { playlist.contains($0) }
        }
        return playlist.upcomingTrackIDs()
    }

    public func queueArrangement() -> QueueArrangement {
        QueueArrangement(
            tracks: playlist.tracks,
            currentTrackID: playlist.currentTrackID,
            shuffleOrder: shuffleOrder.order,
            shufflePosition: shuffleOrder.position,
            isShuffleEnabled: isShuffleEnabled
        )
    }

    @discardableResult
    public func clearUpcomingTracks() -> [AudioTrack] {
        let ids = upcomingTrackIDs()
        var removed: [AudioTrack] = []
        for id in ids where id != playlist.currentTrackID {
            if let track = playlist.remove(id: id) {
                removed.append(track)
            }
        }
        if isShuffleEnabled {
            shuffleOrder.synchronize(trackIDs: playlist.tracks.map(\.id), currentID: playlist.currentTrackID)
        }
        return removed
    }

    @discardableResult
    public func replaceQueue(with tracks: [AudioTrack], keepingCurrent currentTrackID: UUID?) -> Bool {
        let replacement = Playlist(tracks: tracks, currentTrackID: currentTrackID)
        guard replacement.tracks != playlist.tracks || replacement.currentTrackID != playlist.currentTrackID else { return false }
        playlist = replacement
        if isShuffleEnabled {
            shuffleOrder.synchronize(trackIDs: playlist.tracks.map(\.id), currentID: playlist.currentTrackID)
        }
        return true
    }

    public func restoreQueueArrangement(_ arrangement: QueueArrangement) -> Bool {
        guard arrangement.currentTrackID == playlist.currentTrackID else { return false }
        playlist = Playlist(tracks: arrangement.tracks, currentTrackID: arrangement.currentTrackID)
        if isShuffleEnabled {
            shuffleOrder.restore(order: arrangement.shuffleOrder, position: arrangement.shufflePosition)
            shuffleOrder.synchronize(trackIDs: playlist.tracks.map(\.id), currentID: playlist.currentTrackID)
        }
        return true
    }

    @discardableResult
    public func restoreQueueArrangementSwitchingCurrent(_ arrangement: QueueArrangement) -> Bool {
        playlist = Playlist(tracks: arrangement.tracks, currentTrackID: arrangement.currentTrackID)
        if isShuffleEnabled {
            shuffleOrder.restore(order: arrangement.shuffleOrder, position: arrangement.shufflePosition)
            shuffleOrder.synchronize(trackIDs: playlist.tracks.map(\.id), currentID: playlist.currentTrackID)
        }
        guard let id = playlist.currentTrackID else { return true }
        return load(trackID: id)
    }

    public enum UpNextMove: Equatable, Sendable {
        case up
        case down
        case top
    }

    public func upNextIndex(of id: UUID) -> Int? {
        upcomingTrackIDs().firstIndex(of: id)
    }

    public func canMoveInUpNext(_ id: UUID, _ move: UpNextMove) -> Bool {
        let upcoming = upcomingTrackIDs()
        guard let index = upcoming.firstIndex(of: id) else { return false }
        switch move {
        case .up, .top:
            return index > 0
        case .down:
            return index + 1 < upcoming.count
        }
    }

    @discardableResult
    public func moveInUpNext(_ id: UUID, _ move: UpNextMove) -> Bool {
        guard canMoveInUpNext(id, move), let index = upNextIndex(of: id) else { return false }
        var upcoming = upcomingTrackIDs()
        upcoming.remove(at: index)
        let destination: Int
        switch move {
        case .up:
            destination = index - 1
        case .down:
            destination = index + 1
        case .top:
            destination = 0
        }
        upcoming.insert(id, at: destination)
        if isShuffleEnabled, playlist.count > 1 {
            return shuffleOrder.reorderUpcoming(upcoming, currentID: playlist.currentTrackID)
        }
        return playlist.reorderUpcoming(upcoming)
    }

    @discardableResult
    public func reorderUpcomingTracks(_ orderedUpcomingIDs: [UUID]) -> Bool {
        if isShuffleEnabled, playlist.count > 1 {
            return shuffleOrder.reorderUpcoming(orderedUpcomingIDs, currentID: playlist.currentTrackID)
        }
        return playlist.reorderUpcoming(orderedUpcomingIDs)
    }

    @discardableResult
    public func load(trackID: UUID) -> Bool {
        guard playlist.contains(trackID) else { return false }
        if playlist.currentTrackID != trackID {
            saveCurrentPosition()
        }
        guard playlist.select(id: trackID), let track = playlist.currentTrack else { return false }
        return loadTrack(track)
    }

    @discardableResult
    public func loadCurrentTrack() -> Bool {
        guard let track = playlist.currentTrack else { return false }
        return loadTrack(track)
    }

    public func setResumeRewind(seconds: Int) {
        resumeRewindSeconds = ResumeRewind.normalized(seconds)
    }

    @discardableResult
    public func applyResumeRewindIfNeeded() -> Bool {
        guard resumeRewindSeconds > ResumeRewind.off, engine.isLoaded else { return false }
        guard stateMachine.state == .paused || stateMachine.state == .stopped else { return false }
        guard !outroSkipHeldForChosenPosition else { return false }
        let position = engine.currentTime
        let target = ResumeRewind.rewoundTime(
            from: position,
            seconds: resumeRewindSeconds,
            introSeconds: introSkipSeconds,
            outroSeconds: outroSkipSeconds,
            duration: engine.duration
        )
        guard target < position else { return false }
        engine.currentTime = target
        resumeRewindCount += 1
        lastResumeRewindSeconds = position - target
        saveCurrentPosition()
        return true
    }

    public var isPauseFadingOut: Bool { pauseFadeOut.isActive }

    public var pauseFadeOutRemainingSeconds: TimeInterval { pauseFadeOut.remainingSeconds }

    public func setPauseFadeOutSettings(_ settings: PauseFadeOutSettings) {
        pauseFadeOutSettings = settings
        if !settings.isEnabled, pauseFadeOut.isActive {
            _ = finishPauseFadeOut()
        }
    }

    @discardableResult
    public func beginPauseFadeOut() -> Bool {
        guard pauseFadeOutSettings.isEnabled, stateMachine.isPlaying, !pauseFadeOut.isActive else { return false }
        guard pauseFadeOut.begin(duration: pauseFadeOutSettings.duration.seconds) else { return false }
        cancelPlaybackFadeIn()
        updatePauseFadeOutGain()
        return true
    }

    @discardableResult
    public func pauseNowEndingFadeOut() -> Bool {
        guard pauseFadeOut.isActive else { return pause() }
        return finishPauseFadeOut()
    }

    @discardableResult
    public func keepPlayingEndingFadeOut() -> Bool {
        guard pauseFadeOut.isActive else { return false }
        cancelPauseFadeOut()
        return stateMachine.isPlaying
    }

    private func advancePauseFadeOut(by elapsed: TimeInterval) {
        guard pauseFadeOut.isActive else { return }
        guard stateMachine.isPlaying else {
            cancelPauseFadeOut()
            return
        }
        if pauseFadeOut.advance(by: elapsed) {
            completedPauseFadeOutCount += 1
            _ = finishPauseFadeOut()
        } else {
            updatePauseFadeOutGain()
        }
    }

    private func finishPauseFadeOut() -> Bool {
        pauseFadeOut.cancel()
        pauseFadeOutGain = 1
        let paused = pause()
        applyVolume()
        return paused
    }

    private func updatePauseFadeOutGain() {
        let gain = pauseFadeOut.isActive ? pauseFadeOut.gain : 1
        guard gain != pauseFadeOutGain else { return }
        pauseFadeOutGain = gain
        applyVolume()
    }

    private func cancelPauseFadeOut() {
        guard pauseFadeOut.isActive || pauseFadeOutGain != 1 else { return }
        pauseFadeOut.cancel()
        pauseFadeOutGain = 1
        applyVolume()
    }

    public func setPlaybackFadeInSettings(_ settings: PlaybackFadeInSettings) {
        playbackFadeIn.updateSettings(settings)
        updatePlaybackFadeInGain()
    }

    public var isPlaybackFadingIn: Bool { playbackFadeIn.isActive }

    private func updatePlaybackFadeInGain() {
        let gain = playbackFadeIn.gain
        guard gain != playbackFadeInGain else { return }
        playbackFadeInGain = gain
        applyVolume()
    }

    private func cancelPlaybackFadeIn() {
        playbackFadeIn.cancel()
        updatePlaybackFadeInGain()
    }

    @discardableResult
    public func play() -> Bool {
        if pauseFadeOut.isActive {
            cancelPauseFadeOut()
            return stateMachine.isPlaying
        }
        if stateMachine.state == .idle {
            guard loadCurrentTrack() else { return false }
        }
        guard stateMachine.canHandle(.play) else { return false }
        let isResume = playbackPausedAfterStart && stateMachine.state == .paused
        playbackPausedAfterStart = false
        applyResumeRewindIfNeeded()
        let started = engine.play()
        _ = try? stateMachine.handle(.play)
        if crossfadeFadeInPending {
            crossfadeFadeInPending = false
            crossfade.beginFadeIn(trackSeconds: crossfadeTrackSeconds)
        }
        updateCrossfadeGain()
        if started {
            playbackFadeIn.begin(isResume: isResume)
        } else {
            playbackFadeIn.cancel()
        }
        updatePlaybackFadeInGain()
        skipIntroIfArmed()
        return started
    }

    @discardableResult
    public func pause() -> Bool {
        guard stateMachine.canHandle(.pause) else { return false }
        cancelPauseFadeOut()
        if stateMachine.isPlaying {
            playbackPausedAfterStart = true
        }
        engine.pause()
        _ = try? stateMachine.handle(.pause)
        cancelPlaybackFadeIn()
        saveCurrentPosition()
        return true
    }

    @discardableResult
    public func togglePlayPause() -> Bool {
        if pauseFadeOut.isActive {
            switch pauseFadeOutSettings.secondPress {
            case .pauseNow:
                return finishPauseFadeOut()
            case .keepPlaying:
                return keepPlayingEndingFadeOut()
            }
        }
        if stateMachine.isPlaying, beginPauseFadeOut() {
            return true
        }
        return stateMachine.isPlaying ? pause() : play()
    }

    @discardableResult
    public func stop() -> Bool {
        guard stateMachine.canHandle(.stop) else { return false }
        saveCurrentPosition()
        engine.stop()
        playbackPausedAfterStart = false
        _ = try? stateMachine.handle(.stop)
        playbackStopCount += 1
        crossfade.cancelFadeIn()
        updateCrossfadeGain()
        cancelPlaybackFadeIn()
        cancelPauseFadeOut()
        return true
    }

    @discardableResult
    public func seek(to time: TimeInterval) -> Bool {
        guard engine.isLoaded else { return false }
        switch stateMachine.state {
        case .paused, .playing, .stopped:
            engine.currentTime = PlaybackTime.clamped(time, duration: engine.duration)
            introSkipArmed = false
            outroSkipHeldForChosenPosition = isInsideOutro(engine.currentTime)
            userSeekCount += 1
            saveCurrentPosition()
            updateSleepFade()
            crossfade.cancelFadeIn()
            updateCrossfadeGain()
            return true
        case .idle, .loading, .failed:
            return false
        }
    }

    @discardableResult
    public func skip(by offset: TimeInterval) -> Bool {
        guard offset.isFinite else { return false }
        return seek(to: engine.currentTime + offset)
    }

    public func setRate(_ rawValue: Float) {
        rate = PlaybackRate(rawValue)
        engine.rate = rate.value
        updateSleepFade()
        updateCrossfadeGain()
    }

    public var effectiveVolume: Float {
        isMuted ? 0 : volume
    }

    public func setVolume(_ value: Float) {
        volume = PlaybackVolume.clamped(value)
        applyVolume()
    }

    @discardableResult
    public func adjustVolume(by delta: Float) -> Bool {
        guard delta.isFinite else { return false }
        let target = PlaybackVolume.clamped(volume + delta)
        guard target != volume || isMuted else { return false }
        volume = target
        isMuted = false
        applyVolume()
        return true
    }

    public func setMuted(_ muted: Bool) {
        isMuted = muted
        applyVolume()
    }

    public func toggleMute() {
        setMuted(!isMuted)
    }

    private func applyVolume() {
        engine.setOutputVolume(effectiveVolume * sleepFadeGain * crossfadeGain * playbackFadeInGain * pauseFadeOutGain)
    }

    public func setOutputDeviceUID(_ uid: String?) {
        outputDeviceUID = uid
        engine.outputDeviceUID = uid
    }

    public var appliedOutputDeviceUID: String? { engine.outputDeviceUID }

    public func setStereoBalance(_ value: Float) {
        stereoBalance = StereoBalance.clamped(value)
        engine.pan = stereoBalance
    }

    @discardableResult
    public func adjustStereoBalance(by delta: Float) -> Bool {
        guard delta.isFinite else { return false }
        let target = StereoBalance.clamped(stereoBalance + delta)
        guard target != stereoBalance else { return false }
        setStereoBalance(target)
        return true
    }

    public func centerStereoBalance() {
        setStereoBalance(StereoBalance.center)
    }

    public func setRepeatMode(_ mode: RepeatMode) {
        repeatMode = mode
    }

    public func cycleRepeatMode() {
        repeatMode = repeatMode.next
    }

    public func setShuffleEnabled(_ enabled: Bool) {
        guard enabled != isShuffleEnabled else { return }
        isShuffleEnabled = enabled
        if enabled {
            shuffleOrder.rebuild(trackIDs: playlist.tracks.map(\.id), startingAt: playlist.currentTrackID)
        } else {
            shuffleOrder.clear()
        }
    }

    public func toggleShuffle() {
        setShuffleEnabled(!isShuffleEnabled)
    }

    private var wrapsNavigation: Bool {
        wrapsAtBoundaries || repeatMode.wrapsQueue
    }

    private func syncShuffleOrder() {
        guard isShuffleEnabled else { return }
        shuffleOrder.synchronize(trackIDs: playlist.tracks.map(\.id), currentID: playlist.currentTrackID)
    }

    public func trackDidFinish() {
        guard stateMachine.canHandle(.finished) else { return }
        if restartChapterRepeatAfterTrackEnd() { return }
        if let track = stateMachine.currentTrackID {
            resumeStore?.remove(trackID: track)
            lastFinishedTrackID = track
            finishedPlaybackCount += 1
        }
        _ = try? stateMachine.handle(.finished)
        playbackStopCount += 1
        engine.stop()
        cancelPlaybackFadeIn()
        cancelPauseFadeOut()
        let sleepTimerStoppedPlayback = sleepTimer.trackDidFinish()
        if sleepTimerStoppedPlayback {
            sleepTimer.acknowledgeExpiration()
            sleepStoppedFinishCount += 1
            updateSleepFade()
            return
        }
        if sleepTimer.isActive, sleepTimer.mode == .episodeCount {
            switch sleepTimer.episodeDidFinish() {
            case .continuePlaying:
                if continueEpisodeSleep() {
                    updateSleepFade()
                    return
                }
                _ = sleepTimer.episodeQueueDidEnd()
                sleepTimer.acknowledgeExpiration()
                sleepStoppedFinishCount += 1
                updateSleepFade()
                return
            case .stop:
                sleepTimer.acknowledgeExpiration()
                sleepStoppedFinishCount += 1
                updateSleepFade()
                return
            case .notCounting:
                break
            }
        }
        if sleepTimer.isActive, sleepTimer.mode == .endOfQueue {
            if continueToNextTrackForQueueSleep() {
                updateSleepFade()
                return
            }
            _ = sleepTimer.queueDidEnd()
            sleepTimer.acknowledgeExpiration()
            sleepStoppedFinishCount += 1
            updateSleepFade()
            return
        }
        updateSleepFade()
        continueAfterFinish()
    }

    private func continueEpisodeSleep() -> Bool {
        if repeatMode == .one {
            guard loadCurrentTrack() else { return false }
            return play()
        }
        return continueToNextTrackForQueueSleep()
    }

    private func continueToNextTrackForQueueSleep() -> Bool {
        guard !upcomingTrackIDs().isEmpty else { return false }
        switch advanceToNextTrackForQueueSleep() {
        case .moved:
            guard !play() else { return true }
            if let track = playlist.currentTrack {
                recordStartFailure(for: track)
            }
            return recoverQueueSleepAfterFailedTrack()
        case .failed:
            return recoverQueueSleepAfterFailedTrack()
        case .reachedBoundary:
            return false
        }
    }

    private func advanceToNextTrackForQueueSleep() -> TrackNavigationResult {
        if isShuffleEnabled, playlist.count > 1 {
            return advanceShuffled(forward: true, wraps: false)
        }
        return advance { $0.selectNext(wraps: false) }
    }

    private func recoverQueueSleepAfterFailedTrack() -> Bool {
        guard errorRecoveryPolicy.automaticallySkipsToNextPlayableTrack else {
            return !upcomingTrackIDs().isEmpty
        }
        var failures = 1
        var skippedIDs = [playlist.currentTrackID].compactMap { $0 }
        while !upcomingTrackIDs().isEmpty {
            if errorRecoveryPolicy.reachedLimit(consecutiveFailures: failures) {
                finishSkipping(skippedIDs, result: .stoppedAtFailureLimit)
                return true
            }
            switch advanceToNextTrackForQueueSleep() {
            case .moved:
                if play() {
                    finishSkipping(skippedIDs, result: .skippedToNextTrack)
                    return true
                }
                if let track = playlist.currentTrack {
                    recordStartFailure(for: track)
                }
            case .failed:
                break
            case .reachedBoundary:
                finishSkipping(skippedIDs, result: .stoppedNoPlayableTrack)
                return false
            }
            failures += 1
            if let id = playlist.currentTrackID {
                skippedIDs.append(id)
            }
        }
        finishSkipping(skippedIDs, result: .stoppedNoPlayableTrack)
        return false
    }

    private func continueAfterFinish() {
        if let chapterPlaylistFinishHandler {
            chapterPlaylistFinishHandler()
            return
        }
        if repeatMode == .one {
            guard loadCurrentTrack() else { return }
            play()
            return
        }
        guard repeatMode == .all || isShuffleEnabled else { return }
        let result = next()
        if case .moved = result {
            play()
        }
    }

    @discardableResult
    public func next() -> TrackNavigationResult {
        if isShuffleEnabled, playlist.count > 1 {
            return advanceShuffled(forward: true)
        }
        return advance { $0.selectNext(wraps: self.wrapsNavigation) }
    }

    @discardableResult
    public func previous() -> TrackNavigationResult {
        if isShuffleEnabled, playlist.count > 1 {
            return advanceShuffled(forward: false)
        }
        return advance { $0.selectPrevious(wraps: self.wrapsNavigation) }
    }

    private func advanceShuffled(forward: Bool) -> TrackNavigationResult {
        advanceShuffled(forward: forward, wraps: wrapsNavigation)
    }

    private func advanceShuffled(forward: Bool, wraps: Bool) -> TrackNavigationResult {
        syncShuffleOrder()
        var order = shuffleOrder
        let targetID: UUID?
        if forward, playlist.currentTrackID == nil, let firstID = order.order.first {
            order.moveTo(firstID)
            targetID = firstID
        } else {
            targetID = forward ? order.advance(wraps: wraps) : order.rewind(wraps: wraps)
        }
        guard let targetID, playlist.contains(targetID) else { return .reachedBoundary }
        let result = advance { playlist in
            playlist.select(id: targetID) ? playlist.currentTrack : nil
        }
        if case .moved = result {
            shuffleOrder = order
        }
        return result
    }

    private func advance(_ move: (inout Playlist) -> AudioTrack?) -> TrackNavigationResult {
        let wasPlaying = stateMachine.isPlaying
        var candidate = playlist
        guard let track = move(&candidate) else { return .reachedBoundary }
        saveCurrentPosition()
        playlist = candidate
        guard loadTrack(track) else {
            if case .failed(let failure) = stateMachine.state {
                return .failed(failure)
            }
            return .failed(.unknown("load rejected"))
        }
        if wasPlaying {
            play()
        }
        return .moved(track)
    }

    private func loadTrack(_ track: AudioTrack) -> Bool {
        cancelPauseFadeOut()
        segmentLoop.clearIfTrackChanged(to: track.id)
        chapterRepeat.clearIfTrackChanged(to: track.id)
        do {
            try stateMachine.handle(.load(trackID: track.id))
        } catch {
            return false
        }
        do {
            try engine.load(url: track.url)
        } catch {
            let failure = PlaybackController.failure(for: error)
            _ = try? stateMachine.handle(.fail(failure))
            recordError(for: track, kind: PlaybackErrorKind(failure))
            return false
        }
        loadedTrackID = track.id
        chapterAudioLoadCount += 1
        playbackPausedAfterStart = false
        crossfadeFadeInPending = true
        crossfade.cancelFadeIn()
        introSkipArmed = true
        outroSkipHeldForChosenPosition = false
        if let showTrimProvider {
            let trim = showTrimProvider(track)
            setShowTrim(introSeconds: trim?.introSeconds ?? 0, outroSeconds: trim?.outroSeconds ?? 0)
        }
        if isShuffleEnabled {
            shuffleOrder.synchronize(trackIDs: playlist.tracks.map(\.id), currentID: track.id)
        }
        engine.rate = rate.value
        engine.pan = stereoBalance
        engine.outputDeviceUID = outputDeviceUID
        applyVolume()
        updateCrossfadeGain()
        _ = try? stateMachine.handle(.loaded)
        clearCurrentError()
        if let resume = resumeStore?.position(for: track.id), resume < engine.duration {
            engine.currentTime = PlaybackTime.clamped(resume, duration: engine.duration)
            if !ShowTrimTiming.startsAtBeginning(engine.currentTime) {
                introSkipArmed = false
            }
            outroSkipHeldForChosenPosition = isInsideOutro(engine.currentTime)
        }
        analyzeSilence(for: track)
        return true
    }


    public var failedTrackIDs: Set<UUID> {
        Set(errorHistory.map(\.trackID))
    }

    public var visibleError: PlaybackErrorRecord? {
        isErrorBannerDismissed ? nil : currentError
    }

    public func dismissErrorBanner() {
        isErrorBannerDismissed = true
    }

    public func clearErrorHistory() {
        errorHistory.removeAll()
    }

    @discardableResult
    public func clearFailedErrorHistory() -> Int {
        let failedIDs = Set(errorHistory.map(\.trackID)).filter { id in
            guard let record = errorHistory.last(where: { $0.trackID == id }) else { return false }
            return record.result != .retriedSuccessfully
        }
        guard !failedIDs.isEmpty else { return 0 }
        errorHistory.removeAll { failedIDs.contains($0.trackID) }
        if let current = currentError, failedIDs.contains(current.trackID) {
            currentError = nil
            isErrorBannerDismissed = true
        }
        return failedIDs.count
    }

    @discardableResult
    public func clearErrorHistory(for trackID: UUID) -> Bool {
        let before = errorHistory.count
        errorHistory.removeAll { $0.trackID == trackID }
        guard errorHistory.count != before else { return false }
        if currentError?.trackID == trackID {
            currentError = nil
            isErrorBannerDismissed = true
        }
        return true
    }

    @discardableResult
    public func playWithRecovery() -> RecoveryOutcome {
        if case .failed = stateMachine.state {
            return recoverFromCurrentError()
        }
        if stateMachine.state == .idle {
            guard let track = playlist.currentTrack else {
                lastRecoveryOutcome = .noError
                return .noError
            }
            if !loadTrack(track) {
                return recoverFromCurrentError()
            }
        }
        guard stateMachine.canHandle(.play) else {
            lastRecoveryOutcome = .noError
            return .noError
        }
        if startEngine() {
            clearCurrentError()
            lastRecoveryOutcome = .playing
            return .playing
        }
        return handleStartFailure()
    }

    @discardableResult
    public func recoverFromCurrentError() -> RecoveryOutcome {
        guard case .failed(let failure) = stateMachine.state, let failedTrack = currentFailedTrack() else {
            lastRecoveryOutcome = .noError
            return .noError
        }
        if currentError == nil {
            recordError(for: failedTrack, kind: PlaybackErrorKind(failure))
        }
        guard errorRecoveryPolicy.automaticallySkipsToNextPlayableTrack else {
            resolveLatestError(for: failedTrack.id, with: .stoppedByPolicy)
            lastRecoveryOutcome = .stoppedByPolicy(trackID: failedTrack.id)
            return lastRecoveryOutcome
        }
        return skipUntilPlayable(startingFailures: 1, skipped: [failedTrack.id])
    }

    @discardableResult
    public func retryCurrentTrack() -> RecoveryOutcome {
        guard let track = playlist.currentTrack else {
            lastRecoveryOutcome = .noError
            return .noError
        }
        guard loadTrack(track) else {
            lastRecoveryOutcome = .stoppedByPolicy(trackID: track.id)
            return lastRecoveryOutcome
        }
        if startEngine() {
            resolveLatestError(for: track.id, with: .retriedSuccessfully)
            clearCurrentError()
            lastRecoveryOutcome = .retrySucceeded(trackID: track.id)
            return lastRecoveryOutcome
        }
        return handleStartFailure()
    }

    @discardableResult
    public func skipFailedTrack() -> RecoveryOutcome {
        guard case .failed = stateMachine.state, let failedTrack = currentFailedTrack() else {
            lastRecoveryOutcome = .noError
            return .noError
        }
        if currentError == nil {
            recordError(for: failedTrack, kind: .unknown("skipped"))
        }
        return skipUntilPlayable(startingFailures: 1, skipped: [failedTrack.id])
    }

    private func skipUntilPlayable(startingFailures: Int, skipped: [UUID]) -> RecoveryOutcome {
        var failures = startingFailures
        var skippedIDs = skipped
        var candidate = playlist
        while true {
            if errorRecoveryPolicy.reachedLimit(consecutiveFailures: failures) {
                finishSkipping(skippedIDs, result: .stoppedAtFailureLimit)
                lastRecoveryOutcome = .stoppedAtFailureLimit(skippedTrackIDs: skippedIDs)
                return lastRecoveryOutcome
            }
            guard let next = candidate.selectNext(wraps: false) else {
                finishSkipping(skippedIDs, result: .stoppedNoPlayableTrack)
                lastRecoveryOutcome = .stoppedNoPlayableTrack(skippedTrackIDs: skippedIDs)
                return lastRecoveryOutcome
            }
            playlist = candidate
            if loadTrack(next) {
                if startEngine() {
                    finishSkipping(skippedIDs, result: .skippedToNextTrack)
                    lastRecoveryOutcome = .recovered(trackID: next.id, skippedTrackIDs: skippedIDs)
                    return lastRecoveryOutcome
                }
                recordStartFailure(for: next)
            }
            failures += 1
            skippedIDs.append(next.id)
        }
    }

    private func finishSkipping(_ ids: [UUID], result: RecoveryResult) {
        for id in ids { resolveLatestError(for: id, with: result) }
    }

    private func startEngine() -> Bool {
        guard stateMachine.canHandle(.play), engine.isLoaded else { return false }
        applyResumeRewindIfNeeded()
        _ = engine.play()
        _ = try? stateMachine.handle(.play)
        return stateMachine.isPlaying
    }

    private func handleStartFailure() -> RecoveryOutcome {
        guard let track = playlist.currentTrack else {
            lastRecoveryOutcome = .noError
            return .noError
        }
        recordStartFailure(for: track)
        guard errorRecoveryPolicy.automaticallySkipsToNextPlayableTrack else {
            resolveLatestError(for: track.id, with: .stoppedByPolicy)
            lastRecoveryOutcome = .stoppedByPolicy(trackID: track.id)
            return lastRecoveryOutcome
        }
        return skipUntilPlayable(startingFailures: 1, skipped: [track.id])
    }

    private func recordStartFailure(for track: AudioTrack) {
        engine.pause()
        if stateMachine.canHandle(.pause) {
            _ = try? stateMachine.handle(.pause)
        }
        recordError(for: track, kind: .failedToStart)
    }

    private func currentFailedTrack() -> AudioTrack? {
        if let id = stateMachine.currentTrackID, let track = playlist.tracks.first(where: { $0.id == id }) {
            return track
        }
        return playlist.currentTrack
    }

    private func recordError(for track: AudioTrack, kind: PlaybackErrorKind) {
        let record = PlaybackErrorRecord(trackID: track.id, trackTitle: track.title, kind: kind)
        errorHistory.append(record)
        currentError = record
        isErrorBannerDismissed = false
    }

    private func resolveLatestError(for trackID: UUID, with result: RecoveryResult) {
        guard let index = errorHistory.lastIndex(where: { $0.trackID == trackID }) else { return }
        errorHistory[index].resolve(result)
        if currentError?.id == errorHistory[index].id {
            currentError = errorHistory[index]
        }
    }

    private func clearCurrentError() {
        currentError = nil
        isErrorBannerDismissed = false
    }

    static func failure(for error: Error) -> PlaybackFailure {
        switch error as? AudioEngineError {
        case .fileNotFound:
            return .fileNotFound
        case .unsupportedFormat:
            return .unsupportedFormat
        case .cannotDecode:
            return .corruptedFile
        case .nothingLoaded, .none:
            return .unknown(String(describing: error))
        }
    }
}
