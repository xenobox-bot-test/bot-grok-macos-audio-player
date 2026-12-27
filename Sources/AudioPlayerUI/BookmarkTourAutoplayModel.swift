import Combine
import Foundation
import AudioPlayerCore

public enum BookmarkTourAutoplayPhase: Equatable, Sendable {
    case idle
    case playing
    case paused
    case resting
    case restPaused
    case completed
    case interrupted
}

@MainActor
public final class BookmarkTourAutoplayModel: ObservableObject {
    @Published public private(set) var phase: BookmarkTourAutoplayPhase = .idle
    @Published public private(set) var tourID: UUID?
    @Published public private(set) var stopIDs: [UUID] = []
    @Published public private(set) var index = 0
    @Published public private(set) var elapsed: TimeInterval = 0
    @Published public private(set) var limit: TimeInterval = 0
    @Published public private(set) var message: String?
    @Published public private(set) var breakElapsed: TimeInterval = 0
    @Published public private(set) var breakLimit: TimeInterval = 0
    @Published public var breakNote = "" {
        didSet {
            if isOnBreak { editorDraftIsLatest = false }
            saveCheckpointAfterChange()
        }
    }
    @Published public var breakStatus: BookmarkTourItemStatus = .pending {
        didSet { saveCheckpointAfterChange() }
    }
    @Published public var breakListenAgain = false {
        didSet { saveCheckpointAfterChange() }
    }
    @Published public private(set) var breakReviewError: String?
    @Published private var savedBreakReview: BreakReview?

    public var automaticTimer = true
    public var breakClock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    private weak var tours: BookmarkTourModel?
    private weak var player: PlayerViewModel?
    private var timer: Timer?
    private var transitioning = false
    private var expectedTour: BookmarkTour?
    private var expectedBookmarks: [UUID: BookmarkLocation] = [:]
    private var trackID: UUID?
    private var startPosition: TimeInterval = 0
    private var lastPosition: TimeInterval = 0
    private var seekCount = 0
    private var stopCount = 0
    private var finishedCount = 0
    private var sleepCount = 0
    private var sleepPauseCount = 0
    private var errorCount = 0
    private var lastErrorID: UUID?
    private var breakLastClock: TimeInterval = 0
    private var breakEpisodeEnded = false
    private var stage = 0
    private var sessionRecorder: BookmarkTourSessionRecorder?
    @Published public private(set) var lastRecap: BookmarkTourSessionRecap?
    @Published public private(set) var resumedFromSessionID: UUID?
    @Published public private(set) var continuationError: String?
    private var retainedRecapID: UUID?
    private var pendingPositions: [UUID: BookmarkTourRecapStop] = [:]
    private var segmentStartPosition: TimeInterval = 0
    private var lastCheckpoint: BookmarkTourCheckpoint?
    private var checkpointReady = false
    private var checkpointWriteURL: URL?
    private var editorNoteDraft: BookmarkTourCheckpointNoteDraft?
    private var editorDraftIsLatest = false

    private struct BreakReview: Equatable {
        var tourID: UUID
        var stopID: UUID
        var note: String
        var status: BookmarkTourItemStatus
        var listenAgain: Bool
        var bookmarkNote: String?
    }

    private struct BookmarkLocation: Equatable {
        var trackID: UUID
        var time: TimeInterval
    }

    init(tours: BookmarkTourModel) {
        self.tours = tours
    }

    deinit {
        timer?.invalidate()
    }

    public var isActive: Bool { phase == .playing || phase == .paused || isOnBreak }

    public var isOnBreak: Bool { phase == .resting || phase == .restPaused }

    public var nextStopID: UUID? {
        guard tourID != nil, stopIDs.indices.contains(index + 1) else { return nil }
        return stopIDs[index + 1]
    }

    public var hasUnsavedBreakReview: Bool {
        guard let saved = savedBreakReview else { return false }
        return breakNote.trimmingCharacters(in: .whitespacesAndNewlines) != saved.note.trimmingCharacters(in: .whitespacesAndNewlines)
            || breakStatus != saved.status
            || breakListenAgain != saved.listenAgain
    }

    public var hasRetainedBreakReview: Bool {
        !isOnBreak && hasUnsavedBreakReview
    }

    public var currentStopID: UUID? {
        guard tourID != nil, stopIDs.indices.contains(index) else { return nil }
        return stopIDs[index]
    }

    public var remaining: TimeInterval {
        if isOnBreak { return max(0, breakLimit - breakElapsed) }
        let left = max(0, limit - elapsed)
        guard isActive, let player, player.currentTrack?.id == trackID, player.duration > 0 else {
            return left
        }
        return min(left, max(0, player.duration - player.currentTime))
    }

    public var canExtend: Bool {
        if isOnBreak { return breakLimit < 600 }
        guard isActive, let player, player.currentTrack?.id == trackID else { return false }
        let maximum = Double(BookmarkTourAutoplaySettings.allowedSeconds.upperBound)
        let end = startPosition + elapsed + remaining
        return limit < maximum && (player.duration <= 0 || end < player.duration - 0.05)
    }

    @discardableResult
    public func save(
        _ settings: BookmarkTourAutoplaySettings,
        durations: [UUID: Int],
        for expected: BookmarkTour
    ) -> Bool {
        guard let tours else { return false }
        guard !isActive else {
            message = "Stop autoplay before changing its saved settings"
            return false
        }
        guard let current = tours.saved.tour(expected.id), current == expected else {
            tours.errorText = "The bookmark tour changed. Discard your autoplay changes and try again"
            return false
        }
        return tours.update(expected.id, status: "Saved bookmark tour autoplay settings") {
            try $0.saveAutoplay(settings, durations: durations)
        }
    }

    @discardableResult
    public func start(_ id: UUID, fromBeginning: Bool = false, player: PlayerViewModel) -> Bool {
        startSession(id, fromBeginning: fromBeginning, player: player, remainingStopIDs: nil, sourceSessionID: nil)
    }

    @discardableResult
    public func startRemaining(
        _ id: UUID,
        stopIDs: [UUID],
        player: PlayerViewModel
    ) -> Bool {
        prepareRemaining(id, stopIDs: stopIDs, player: player, sourceSessionID: nil)
    }

    @discardableResult
    public func resumeRemainingStops(
        from recap: BookmarkTourSessionRecap,
        startingAt startID: UUID? = nil,
        restartFromBeginning: Bool = false,
        player: PlayerViewModel
    ) -> Bool {
        guard let tours else { return false }
        guard !tours.loadFailed else {
            return rejectContinuation("Recover saved bookmark tours before starting autoplay")
        }
        let plan = recap.remainingStops(in: tours.saved.tour(recap.tourID))
        guard plan.canResume else {
            return rejectContinuation(plan.unavailableReason ?? "There are no remaining stops to resume from this session.")
        }
        var ids = plan.stopIDs
        if let startID {
            guard let position = ids.firstIndex(of: startID) else {
                return rejectContinuation("Choose a remaining stop that is still in this bookmark tour")
            }
            ids = Array(ids.dropFirst(position))
        }
        var positions: [UUID: BookmarkTourRecapStop] = [:]
        for stop in plan.stops where ids.contains(stop.id) && stop.hasSavedPosition {
            positions[stop.id] = stop
        }
        if restartFromBeginning, let first = ids.first {
            positions.removeValue(forKey: first)
        }
        return prepareRemaining(
            recap.tourID,
            stopIDs: ids,
            player: player,
            sourceSessionID: recap.id,
            positions: positions
        )
    }

    private func rejectContinuation(_ reason: String) -> Bool {
        continuationError = reason
        return false
    }

    private func prepareRemaining(
        _ id: UUID,
        stopIDs requested: [UUID],
        player: PlayerViewModel,
        sourceSessionID: UUID?,
        positions: [UUID: BookmarkTourRecapStop] = [:]
    ) -> Bool {
        guard let tours else { return false }
        continuationError = nil
        guard !isActive else {
            return rejectContinuation("Stop the current autoplay before resuming remaining stops")
        }
        guard !hasRetainedBreakReview else {
            return rejectContinuation("Save or discard the unsaved break note before starting autoplay")
        }
        guard !tours.loadFailed else {
            return rejectContinuation("Recover saved bookmark tours before starting autoplay")
        }
        guard let tour = tours.saved.tour(id) else {
            return rejectContinuation("This bookmark tour no longer exists")
        }
        guard !requested.isEmpty else {
            return rejectContinuation("There are no remaining stops to resume from this session.")
        }
        guard Set(requested).count == requested.count else {
            return rejectContinuation("The remaining stops contain duplicates")
        }
        let all = tours.stops(for: tour, player: player)
        for stopID in requested {
            guard let stop = all.first(where: { $0.id == stopID }) else {
                return rejectContinuation("A remaining stop is no longer in this bookmark tour")
            }
            guard stop.isAvailable, stop.entry != nil else {
                return rejectContinuation("Could not resume autoplay. \(stop.title): \(stop.problem ?? "This bookmark is unavailable")")
            }
            if let problem = tours.recapPlaybackProblem(stopID, player: player) {
                return rejectContinuation("Could not resume autoplay. \(stop.title): \(problem)")
            }
        }
        if tours.saved.selected?.id != id {
            guard tours.selectRelatedTour(id) else {
                return rejectContinuation(tours.errorText ?? "Could not select this bookmark tour")
            }
        }
        let started = startSession(
            id,
            fromBeginning: false,
            player: player,
            remainingStopIDs: requested,
            sourceSessionID: sourceSessionID,
            positions: positions
        )
        if !started {
            continuationError = message ?? tours.errorText ?? "Could not resume autoplay"
        }
        return started
    }

    private func startSession(
        _ id: UUID,
        fromBeginning: Bool,
        player: PlayerViewModel,
        remainingStopIDs: [UUID]?,
        sourceSessionID: UUID?,
        positions: [UUID: BookmarkTourRecapStop] = [:]
    ) -> Bool {
        guard let tours else { return false }
        if isActive {
            stop()
        }
        guard !hasRetainedBreakReview else {
            message = "Save or discard the unsaved break note before starting autoplay"
            return false
        }
        guard !tours.loadFailed else {
            return failStart("Recover saved bookmark tours before starting autoplay")
        }
        guard let tour = tours.saved.tour(id) else {
            return failStart("This bookmark tour no longer exists")
        }
        guard tours.saved.selected?.id == id else {
            return failStart("Select this bookmark tour before starting autoplay")
        }
        let startIndex = fromBeginning ? 0 :
            (tour.currentBookmarkID.flatMap { current in
                tour.items.firstIndex(where: { $0.bookmarkID == current })
            } ?? 0)
        let settings = tour.autoplaySettings
        let selected: [BookmarkTourItem]
        if let remainingStopIDs {
            let items = Dictionary(tour.items.map { ($0.bookmarkID, $0) }, uniquingKeysWith: { first, _ in first })
            guard remainingStopIDs.allSatisfy({ items[$0] != nil }) else {
                return failStart("A stop is no longer in this bookmark tour")
            }
            selected = remainingStopIDs.compactMap { items[$0] }
        } else {
            selected = tour.items.dropFirst(startIndex).filter {
                !settings.onlyUnreviewed || $0.status == .pending || $0.listenAgain == true
            }
        }
        guard !selected.isEmpty else {
            return failStart("There are no stops to play from this position")
        }
        let ids = selected.map { $0.bookmarkID }
        let all = tours.stops(for: tour, player: player)
        var locations: [UUID: BookmarkLocation] = [:]
        for stopID in ids {
            guard let stop = all.first(where: { $0.id == stopID }) else {
                return failStart("A stop is no longer in this bookmark tour")
            }
            guard stop.isAvailable, let entry = stop.entry else {
                return failStart("Could not start autoplay. \(stop.title): \(stop.problem ?? "This bookmark is unavailable")")
            }
            let track = (player.library + player.controller.queue).first { $0.id == entry.trackID }
            if let track, track.duration > 0, entry.bookmark.time >= track.duration {
                return failStart("Could not start autoplay. \(stop.title) is at the end of the episode")
            }
            locations[stopID] = BookmarkLocation(trackID: entry.trackID, time: entry.bookmark.time)
        }

        guard tours.prepareCheckpointForNewSession() else {
            return failStart(tours.checkpointError ?? "Clear the previous autoplay checkpoint before starting autoplay")
        }
        editorNoteDraft = nil
        editorDraftIsLatest = false
        self.player = player
        tourID = id
        stopIDs = ids
        index = 0
        expectedTour = tour
        expectedBookmarks = locations
        trackID = nil
        message = nil
        tours.errorText = nil
        sessionRecorder = BookmarkTourSessionRecorder(
            tour: tour,
            planned: ids,
            stops: all,
            at: tours.now()
        )
        if let sourceSessionID {
            sessionRecorder?.markResumed(from: sourceSessionID)
        }
        pendingPositions = positions
        sessionRecorder?.preserveResumePositions(Array(positions.values))
        resumedFromSessionID = sourceSessionID
        continuationError = nil
        retainedRecapID = nil
        lastRecap = nil
        phase = .playing
        guard playCurrent() else { return false }
        if isActive {
            startTimer()
        }
        return true
    }

    public func pause() {
        if isOnBreak {
            pauseBreak()
            return
        }
        guard phase == .playing, let player else { return }
        tick()
        guard phase == .playing else { return }
        guard pausePlayer(player) else {
            interrupt("Could not pause autoplay")
            return
        }
        phase = .paused
        lastPosition = player.currentTime
        message = "Autoplay paused"
        saveCheckpoint()
        player.refresh()
    }

    public func resume() {
        if phase == .restPaused {
            resumeBreak()
            return
        }
        guard phase == .paused, let player else { return }
        guard verifyTourAndBookmarks() else { return }
        guard verifyPlaybackCounters(allowFinished: false) else { return }
        guard player.currentTrack?.id == trackID else {
            interrupt("The playing episode changed. Autoplay stopped")
            return
        }
        let position = lastPosition
        if !player.isPlaying {
            guard player.controller.play(), player.isPlaying else {
                interrupt("Could not resume autoplay")
                return
            }
        }
        if abs(player.currentTime - position) > 0.001 {
            guard player.seek(to: position) else {
                interrupt("Could not restore the paused playback position")
                return
            }
        }
        captureCounters()
        lastPosition = player.currentTime
        phase = .playing
        message = nil
        saveCheckpoint()
        player.refresh()
    }

    @discardableResult
    public func extend(by seconds: Int = 10) -> Bool {
        if isOnBreak { return extendBreak(by: seconds) }
        guard isActive else { return false }
        let previousIndex = index
        tick()
        guard isActive, !isOnBreak, index == previousIndex, let player else { return false }
        guard (1...600).contains(seconds) else {
            message = "Choose an extension between 1 and 600 seconds"
            return false
        }
        guard canExtend else {
            message = "This stop cannot be extended further"
            return false
        }
        var maximum = Double(BookmarkTourAutoplaySettings.allowedSeconds.upperBound)
        if player.duration > 0 {
            maximum = min(maximum, elapsed + max(0, player.duration - player.currentTime))
        }
        let next = min(maximum, limit + Double(seconds))
        guard next > limit else { return false }
        let added = next - limit
        limit = next
        saveCheckpoint()
        message = "Extended this stop by \(Int(added.rounded(.up))) seconds"
        return true
    }

    public func skip() {
        if isOnBreak {
            continueAfterBreak()
            return
        }
        guard isActive else { return }
        let previousIndex = index
        tick()
        guard isActive, !isOnBreak, index == previousIndex else { return }
        advance(skipped: true)
    }

    public func stop() {
        guard isActive else { return }
        syncSessionListening()
        captureResumePosition()
        pauseOwnedPlayback()
        endBreakForStopping()
        endTimer()
        finishSessionRecap(.stopped, reason: "You stopped autoplay")
        phase = .idle
        message = hasRetainedBreakReview
            ? "Autoplay stopped. The break note was not saved"
            : "Autoplay stopped"
    }

    public func tick() {
        guard isActive, !transitioning, let player else { return }
        defer { saveCheckpoint() }
        guard verifyTourAndBookmarks() else { return }

        let controller = player.controller
        if case .failed = player.state {
            interrupt("Playback failed. Autoplay stopped")
            return
        }
        if controller.errorHistory.count != errorCount || controller.errorHistory.last?.id != lastErrorID {
            interrupt("A playback error occurred. Autoplay stopped")
            return
        }
        if controller.sleepStoppedFinishCount != sleepCount || controller.sleepPauseCount != sleepPauseCount {
            interruptForSleepTimer()
            return
        }

        if isOnBreak {
            tickBreak()
            return
        }

        if controller.finishedPlaybackCount != finishedCount {
            guard phase == .playing,
                  controller.finishedPlaybackCount == finishedCount + 1,
                  controller.lastFinishedTrackID == trackID,
                  controller.playbackStopCount == stopCount + 1,
                  controller.userSeekCount == seekCount else {
                interrupt("Playback changed unexpectedly. Autoplay stopped")
                return
            }
            advance(skipped: false, episodeFinished: true)
            return
        }

        guard controller.playbackStopCount == stopCount else {
            interrupt("Playback was stopped. Autoplay stopped")
            return
        }
        guard player.currentTrack?.id == trackID else {
            interrupt("The playing episode changed. Autoplay stopped")
            return
        }
        guard controller.userSeekCount == seekCount else {
            interrupt("The playback position changed. Autoplay stopped", pause: false)
            pauseCurrentTrackIfOwned()
            return
        }

        if phase == .paused {
            if player.isPlaying {
                interrupt("Playback was resumed outside autoplay. Autoplay stopped")
            }
            return
        }

        let position = player.currentTime
        guard position.isFinite else {
            interrupt("The playback position is invalid. Autoplay stopped")
            return
        }
        let delta = position - lastPosition
        guard delta >= -0.5 else {
            interrupt("The playback position moved backwards. Autoplay stopped")
            return
        }
        if delta > 0 {
            elapsed += delta
        }
        lastPosition = position

        if elapsed + 0.001 >= limit || (player.duration > 0 && position >= player.duration - 0.05) {
            advance(skipped: false)
            return
        }

        if !player.isPlaying {
            if player.state == .paused {
                phase = .paused
                message = "Playback paused. Resume autoplay to continue"
            } else {
                interrupt("Playback is no longer active. Autoplay stopped")
            }
        }
    }

    func toursDidChange() {
        guard isActive, !transitioning else { return }
        _ = verifyTourAndBookmarks()
    }

    func manualPlaybackWillStart() {
        guard isActive, !transitioning else { return }
        syncSessionListening()
        captureResumePosition()
        endBreakForStopping()
        endTimer()
        finishSessionRecap(.stopped, reason: "Another stop was played manually")
        phase = .idle
        message = "Autoplay stopped because another stop was played manually"
    }

    private func comparable(_ tour: BookmarkTour) -> BookmarkTour {
        var value = tour
        value.filter = .all
        value.updatedAt = value.createdAt
        return value
    }

    private func verifyTourAndBookmarks() -> Bool {
        guard let tours, let player, let tourID, let expectedTour else {
            interrupt("Autoplay is no longer available")
            return false
        }
        guard !tours.loadFailed else {
            interrupt("Saved bookmark tours could not be read. Autoplay stopped")
            return false
        }
        guard let tour = tours.saved.tour(tourID) else {
            interrupt("The bookmark tour was deleted. Autoplay stopped")
            return false
        }
        guard tours.saved.selected?.id == tourID, comparable(tour) == comparable(expectedTour) else {
            interrupt("The bookmark tour changed. Autoplay stopped")
            return false
        }
        let all = tours.stops(for: tour, player: player)
        for stopID in stopIDs.dropFirst(index) {
            guard let stop = all.first(where: { $0.id == stopID }),
                  stop.isAvailable, let entry = stop.entry else {
                let title = all.first(where: { $0.id == stopID })?.title ?? "A bookmark"
                interrupt("\(title) is unavailable. Autoplay stopped")
                return false
            }
            let location = BookmarkLocation(trackID: entry.trackID, time: entry.bookmark.time)
            guard expectedBookmarks[stopID] == location else {
                interrupt("\(stop.title) moved to another position. Autoplay stopped")
                return false
            }
        }
        return true
    }

    private func verifyPlaybackCounters(allowFinished: Bool) -> Bool {
        guard let player else { return false }
        let controller = player.controller
        if case .failed = player.state {
            interrupt("Playback failed. Autoplay stopped")
            return false
        }
        guard controller.errorHistory.count == errorCount,
              controller.errorHistory.last?.id == lastErrorID else {
            interrupt("A playback error occurred. Autoplay stopped")
            return false
        }
        guard controller.sleepStoppedFinishCount == sleepCount,
              controller.sleepPauseCount == sleepPauseCount else {
            interruptForSleepTimer()
            return false
        }
        guard controller.playbackStopCount == stopCount,
              controller.userSeekCount == seekCount,
              allowFinished || controller.finishedPlaybackCount == finishedCount else {
            interrupt("Playback changed. Autoplay stopped")
            return false
        }
        return true
    }

    private func playCurrent() -> Bool {
        guard let tours, let player, let tourID, let stopID = currentStopID else {
            interrupt("Autoplay is no longer available")
            return false
        }
        let saved = pendingPositions[stopID]
        var restored: BookmarkTourPositionResume?
        if let saved, let tour = tours.saved.tour(tourID), let location = expectedBookmarks[stopID] {
            let track = (player.library + player.controller.queue).first { $0.id == location.trackID }
            restored = saved.positionResume(
                bookmarkTime: location.time,
                leadIn: tour.leadIn,
                duration: track?.duration ?? 0,
                defaultSeconds: Double(tour.autoplaySeconds(for: stopID))
            )
        }
        if let restored, restored.isFinished {
            pendingPositions.removeValue(forKey: stopID)
            return finishExhaustedStop(stopID)
        }
        transitioning = true
        let played = tours.play(stopID, in: tourID, player: player, position: restored?.position)
        transitioning = false
        guard played, let tour = tours.saved.tour(tourID),
              let location = expectedBookmarks[stopID],
              player.currentTrack?.id == location.trackID,
              player.isPlaying else {
            let reason = tours.errorText ?? "Could not play this bookmark"
            trackID = player.currentTrack?.id
            interrupt(reason + ". Autoplay stopped")
            return false
        }
        stage += 1
        trackID = location.trackID
        expectedTour = tour
        startPosition = player.currentTime
        lastPosition = player.currentTime
        elapsed = 0
        limit = Double(tour.autoplaySeconds(for: stopID))
        segmentStartPosition = startPosition
        if let restored {
            let adjusted = saved?.positionResume(
                bookmarkTime: location.time,
                leadIn: tour.leadIn,
                duration: player.duration,
                defaultSeconds: Double(tour.autoplaySeconds(for: stopID))
            ) ?? restored
            if adjusted.isFinished {
                pendingPositions.removeValue(forKey: stopID)
                captureCounters()
                return finishExhaustedStop(stopID, pauseCurrent: true)
            }
            if abs(player.currentTime - adjusted.position) > 0.001 {
                guard player.seek(to: adjusted.position) else {
                    interrupt("Could not restore the saved playback position. Autoplay stopped")
                    return false
                }
                startPosition = player.currentTime
                lastPosition = player.currentTime
            }
            limit = adjusted.remainingSeconds
            if let original = saved?.playbackStartTime, original.isFinite, original >= 0 {
                segmentStartPosition = min(original, startPosition)
            }
        }
        pendingPositions.removeValue(forKey: stopID)
        captureCounters()
        sessionRecorder?.begin(stopID, duration: player.duration)

        if player.duration > 0 && player.currentTime >= player.duration {
            interrupt("This bookmark is at the end of the audio file. Autoplay stopped")
            return false
        }
        phase = .playing
        message = nil
        checkpointReady = true
        saveCheckpoint()
        return true
    }

    private func finishExhaustedStop(_ stopID: UUID, pauseCurrent: Bool = false) -> Bool {
        guard let tours, let player, let tourID else { return false }
        sessionRecorder?.finishStop(stopID, skipped: false, updatedStatus: false)
        if let nextID = nextStopID {
            if sleepTimerPreventsContinuing(to: nextID, episodeEnded: false) {
                pauseOwnedPlayback()
                endTimer()
                finishSessionRecap(
                    .interrupted,
                    reason: "The sleep timer stopped playback at the end of the episode. Autoplay stopped"
                )
                phase = .interrupted
                message = "The sleep timer stopped playback at the end of the episode. Autoplay stopped"
                return true
            }
            index += 1
            return playCurrent()
        }
        if pauseCurrent || trackID != nil {
            pauseOwnedPlayback()
        }
        transitioning = true
        _ = tours.update(tourID) { $0.currentBookmarkID = stopID }
        transitioning = false
        endTimer()
        let finished = "Autoplay finished. There was no remaining audio in the saved position"
        finishSessionRecap(.completed, reason: finished)
        phase = .completed
        message = finished
        player.refresh()
        return true
    }

    private func advance(skipped: Bool, episodeFinished: Bool = false) {
        guard let tours, let player, let tourID, let stopID = currentStopID else {
            interrupt("Autoplay is no longer available")
            return
        }
        guard verifyTourAndBookmarks() else { return }
        let nextIndex = index + 1
        let nextID = stopIDs.indices.contains(nextIndex) ? stopIDs[nextIndex] : nil
        let atEpisodeEnd = episodeFinished || (player.duration > 0 && player.currentTime >= player.duration - 0.05)
        if sleepTimerPreventsContinuing(to: nextID, episodeEnded: atEpisodeEnd) {
            recordFinishedStopBeforeSleep(skipped: skipped)
            interrupt(
                "The sleep timer stopped playback at the end of the episode. Autoplay stopped",
                recapOutcome: nextID == nil ? .completed : .interrupted
            )
            return
        }

        syncSessionListening()
        transitioning = true
        let saved = tours.update(tourID) { tour in
            guard let itemIndex = tour.items.firstIndex(where: { $0.bookmarkID == stopID }) else {
                throw BookmarkTourError.invalid("This stop is no longer in the bookmark tour")
            }
            if tour.autoplaySettings.completion == .updateReviewStatus {
                tour.items[itemIndex].status = skipped ? .skipped : .reviewed
                if !skipped {
                    tour.items[itemIndex].listenAgain = nil
                }
            }
            tour.currentBookmarkID = nextID ?? stopID
        }
        if saved {
            expectedTour = tours.saved.tour(tourID)
        }
        transitioning = false

        guard saved else {
            interrupt("Could not save autoplay progress: " + (tours.errorText ?? "Unknown error"))
            return
        }

        sessionRecorder?.finishStop(
            stopID,
            skipped: skipped,
            updatedStatus: expectedTour?.autoplaySettings.completion == .updateReviewStatus
        )

        if nextID != nil {
            let breakDuration = expectedTour?.autoplaySettings.breakDuration ?? 0
            if breakDuration > 0 && !skipped {
                beginBreak(seconds: breakDuration, episodeEnded: atEpisodeEnd)
                return
            }
            index = nextIndex
            _ = playCurrent()
            return
        }

        if !episodeFinished && player.currentTrack?.id == trackID && !skipped {
            let boundary = startPosition + limit
            if player.currentTime > boundary && player.duration > 0 {
                _ = player.seek(to: min(boundary, player.duration))
            }
        }
        pauseOwnedPlayback(includeChangedTrack: episodeFinished)
        endTimer()
        elapsed = min(elapsed, limit)
        let finished = "Autoplay finished. Played through \(stopIDs.count) \(stopIDs.count == 1 ? "stop" : "stops")"
        finishSessionRecap(.completed, reason: finished)
        phase = .completed
        message = finished
    }

    private func captureCounters() {
        guard let controller = player?.controller else { return }
        seekCount = controller.userSeekCount
        stopCount = controller.playbackStopCount
        finishedCount = controller.finishedPlaybackCount
        sleepCount = controller.sleepStoppedFinishCount
        sleepPauseCount = controller.sleepPauseCount
        errorCount = controller.errorHistory.count
        lastErrorID = controller.errorHistory.last?.id
    }

    private func pausePlayer(_ player: PlayerViewModel) -> Bool {
        if player.isPlaying {
            _ = player.controller.pause()
        }
        player.refresh()
        return !player.isPlaying
    }

    private func pauseCurrentTrackIfOwned() {
        guard let player else { return }
        if player.currentTrack?.id == trackID {
            _ = pausePlayer(player)
        }
    }

    private func pauseOwnedPlayback(includeChangedTrack: Bool = false) {
        guard let player else { return }
        if includeChangedTrack || trackID == nil || player.currentTrack?.id == trackID {
            _ = pausePlayer(player)
        }
    }

    private func recordFinishedStopBeforeSleep(skipped: Bool = false) {
        guard !isOnBreak, let stopID = currentStopID,
              sessionRecorder?.playback(of: stopID) == .listening else { return }
        syncSessionListening()
        sessionRecorder?.finishStop(stopID, skipped: skipped, updatedStatus: false)
    }

    private func interruptForSleepTimer() {
        let reason = "The sleep timer stopped playback. Autoplay stopped"
        guard phase == .playing, let player, let recorder = sessionRecorder,
              let stopID = currentStopID, recorder.playback(of: stopID) == .listening,
              player.controller.userSeekCount == seekCount else {
            interrupt(reason)
            return
        }
        let controller = player.controller
        var finished = false
        if controller.finishedPlaybackCount != finishedCount {
            finished = controller.finishedPlaybackCount == finishedCount + 1
                && controller.lastFinishedTrackID == trackID
                && controller.playbackStopCount == stopCount + 1
        } else if controller.playbackStopCount == stopCount, player.currentTrack?.id == trackID {
            let position = player.currentTime
            let delta = position - lastPosition
            if position.isFinite && delta >= -0.5 {
                let listened = elapsed + max(0, delta)
                finished = listened + 0.001 >= limit
                    || (player.duration > 0 && position >= player.duration - 0.05)
            }
        }
        if finished {
            recordFinishedStopBeforeSleep()
        }
        interrupt(
            reason,
            recapOutcome: finished && nextStopID == nil ? .completed : .interrupted
        )
    }

    private func interrupt(
        _ reason: String,
        pause: Bool = true,
        recapOutcome: BookmarkTourRecapOutcome = .interrupted
    ) {
        syncSessionListening()
        captureResumePosition()
        if pause {
            pauseOwnedPlayback()
        }
        if !hasUnsavedBreakReview {
            savedBreakReview = nil
        }
        endTimer()
        finishSessionRecap(recapOutcome, reason: reason)
        phase = .interrupted
        message = reason
    }

    func observeSessionChanges() {
        guard let tours, let id = sessionRecorder?.tourID, !tours.loadFailed,
              let tour = tours.saved.tour(id) else { return }
        sessionRecorder?.observe(tour)
    }

    private func syncSessionListening() {
        guard let recorder = sessionRecorder, let id = currentStopID,
              recorder.playback(of: id) == .listening else { return }
        var seconds = elapsed
        if phase == .playing, let player {
            let controller = player.controller
            if controller.userSeekCount == seekCount {
                if controller.finishedPlaybackCount == finishedCount + 1,
                   controller.lastFinishedTrackID == trackID {
                    if recorder.currentDuration > lastPosition {
                        seconds += recorder.currentDuration - lastPosition
                    }
                } else if player.currentTrack?.id == trackID {
                    let delta = player.currentTime - lastPosition
                    if delta.isFinite && delta > 0 {
                        seconds += delta
                    }
                }
            }
        }
        sessionRecorder?.setListening(id, seconds: min(max(0, seconds), limit))
    }

    private func captureResumePosition() {
        guard let recorder = sessionRecorder, let id = currentStopID,
              recorder.playback(of: id) == .listening else { return }
        var position = lastPosition
        var seconds = elapsed
        if phase == .playing, let player {
            let controller = player.controller
            if controller.userSeekCount == seekCount,
               controller.playbackStopCount == stopCount,
               controller.finishedPlaybackCount == finishedCount,
               player.currentTrack?.id == trackID {
                let current = player.currentTime
                let delta = current - lastPosition
                if current.isFinite && delta.isFinite && delta > 0 {
                    position = current
                    seconds += delta
                }
            }
        }
        if !position.isFinite || position < 0 {
            position = startPosition.isFinite ? max(0, startPosition) : 0
        }
        var left = max(0, limit - max(0, seconds))
        var duration = recorder.currentDuration
        if let player, player.currentTrack?.id == trackID,
           player.duration.isFinite, player.duration > 0 {
            duration = player.duration
        }
        if duration.isFinite && duration > 0 {
            position = min(position, duration)
            left = min(left, max(0, duration - position))
        }
        sessionRecorder?.setResumePosition(
            id,
            position: position,
            remaining: left,
            start: max(segmentStartPosition, position + left - 600)
        )
    }

    private func finishSessionRecap(_ outcome: BookmarkTourRecapOutcome, reason: String) {
        guard sessionRecorder != nil, let tours else { return }
        observeSessionChanges()
        if let player {
            sessionRecorder?.observeBookmarks { player.bookmarkStore.bookmark(id: $0) }
        }
        guard let recorder = sessionRecorder else { return }
        var unsaved: BookmarkTourUnsavedNote?
        var retained: BookmarkTourCheckpointNoteDraft?
        if hasUnsavedBreakReview, let saved = savedBreakReview,
           breakNote.trimmingCharacters(in: .whitespacesAndNewlines) != saved.note {
            unsaved = BookmarkTourUnsavedNote(
                bookmarkID: saved.stopID,
                text: breakNote.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            retained = BookmarkTourCheckpointNoteDraft(
                stopID: saved.stopID,
                bookmarkID: saved.stopID,
                text: breakNote,
                originalTourNote: saved.note,
                originalBookmarkNote: saved.bookmarkNote
            )
        }
        if unsaved == nil, let draft = editorNoteDraft {
            let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let savedNote = tours.saved.tour(recorder.tourID)?.items.first(where: { $0.id == draft.stopID })?.reflection
            if savedNote != text {
                unsaved = BookmarkTourUnsavedNote(bookmarkID: draft.bookmarkID, text: text)
                retained = draft
            }
        }
        var recap = recorder.finish(
            outcome: outcome,
            reason: reason,
            at: tours.now(),
            unsavedNote: unsaved
        )
        recap.retainedNoteDraft = retained
        sessionRecorder = nil
        pendingPositions = [:]
        editorNoteDraft = nil
        editorDraftIsLatest = false
        checkpointReady = false
        lastCheckpoint = nil
        lastRecap = recap
        retainedRecapID = hasUnsavedBreakReview ? recap.id : nil
        tours.recaps.record(recap)
        tours.finishCheckpoint(for: recap.id)
    }

    private func updateRetainedRecap(_ saved: BreakReview) {
        guard let tours, let id = retainedRecapID else { return }
        retainedRecapID = nil
        guard var recap = tours.recaps.allSessions.first(where: { $0.id == id }),
              let item = tours.saved.tour(saved.tourID)?.items.first(where: { $0.id == saved.stopID }),
              let index = recap.stops.firstIndex(where: { $0.id == saved.stopID }) else { return }
        recap.stops[index].note = item.reflection
        recap.stops[index].status = item.status
        recap.stops[index].listenAgain = item.listenAgain == true
        recap.unsavedNote = nil
        recap.retainedNoteDraft = nil
        if lastRecap?.id == id {
            lastRecap = recap
        }
        tours.recaps.replace(recap)
    }

    func synchronizeRecapNote(_ recap: BookmarkTourSessionRecap, bookmarkID: UUID, resolved: Bool) {
        if lastRecap?.id == recap.id {
            lastRecap = recap
        }
        guard !isActive, retainedRecapID == recap.id,
              let saved = savedBreakReview, saved.stopID == bookmarkID else { return }
        if resolved {
            retainedRecapID = nil
            clearBreakReview()
        } else if let draft = recap.recapNoteDraft {
            breakNote = draft.text
        }
    }

    private func failStart(_ reason: String) -> Bool {
        endTimer()
        phase = .interrupted
        message = reason
        return false
    }

    private func startTimer() {
        guard automaticTimer, timer == nil else { return }
        let value = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(value, forMode: .common)
        timer = value
    }

    private func endTimer() {
        timer?.invalidate()
        timer = nil
    }
}

@MainActor
private extension BookmarkTourAutoplayModel {
    func sleepTimerPreventsContinuing(to nextID: UUID?, episodeEnded: Bool) -> Bool {
        guard let player else { return false }
        let timer = player.controller.sleepTimer
        guard timer.isActive else { return false }
        let changesEpisode = nextID.flatMap { expectedBookmarks[$0] }.map { $0.trackID != trackID } ?? false
        switch timer.mode {
        case .endOfTrack:
            return episodeEnded || changesEpisode
        case .episodeCount:
            return timer.remainingEpisodes <= 1 && (episodeEnded || changesEpisode)
        case .endOfChapter, .endOfQueue:
            return episodeEnded
        case .countdown, .clockTime:
            return false
        }
    }

    func beginBreak(seconds: Int, episodeEnded: Bool) {
        guard let player, let tours, let tourID, let stopID = currentStopID,
              let item = tours.saved.tour(tourID)?.items.first(where: { $0.bookmarkID == stopID }) else {
            interrupt("Autoplay is no longer available")
            return
        }
        if episodeEnded {
            pauseOwnedPlayback(includeChangedTrack: true)
        }
        guard player.currentTrack?.id == trackID else {
            interrupt("The playing episode changed. Autoplay stopped")
            return
        }
        guard pausePlayer(player) else {
            interrupt("Could not pause audio for the break. Autoplay stopped")
            return
        }
        if !episodeEnded {
            let boundary = startPosition + limit
            if player.currentTime > boundary && player.duration > 0 {
                _ = player.seek(to: min(boundary, player.duration))
            }
        }
        guard player.controller.errorHistory.count == errorCount,
              player.controller.errorHistory.last?.id == lastErrorID else {
            interrupt("A playback error occurred. Autoplay stopped")
            return
        }
        captureCounters()
        stage += 1
        elapsed = min(elapsed, limit)
        breakEpisodeEnded = episodeEnded
        breakElapsed = 0
        breakLimit = Double(seconds)
        breakLastClock = breakClock()
        breakNote = item.reflection
        breakStatus = item.status
        breakListenAgain = item.listenAgain == true
        breakReviewError = nil
        savedBreakReview = BreakReview(
            tourID: tourID,
            stopID: stopID,
            note: item.reflection,
            status: item.status,
            listenAgain: item.listenAgain == true,
            bookmarkNote: player.bookmarkStore.bookmark(id: stopID)?.note ?? ""
        )
        phase = .resting
        message = "Break started. Write a note or change the review status before the next stop"
        checkpointReady = true
        saveCheckpoint()
        player.refresh()
    }

    func verifyBreakPlayback() -> Bool {
        guard let player else { return false }
        guard verifyPlaybackCounters(allowFinished: false) else { return false }
        guard player.currentTrack?.id == trackID else {
            interrupt("The playing episode changed. Autoplay stopped")
            return false
        }
        guard !player.isPlaying else {
            interrupt("Playback was resumed outside autoplay. Autoplay stopped")
            return false
        }
        if sleepTimerPreventsContinuing(to: nil, episodeEnded: breakEpisodeEnded) {
            interrupt("The sleep timer stopped playback at the end of the episode. Autoplay stopped")
            return false
        }
        return true
    }

    func tickBreak() {
        guard verifyBreakPlayback() else { return }
        let now = breakClock()
        let delta = now - breakLastClock
        breakLastClock = now
        if phase == .resting && delta.isFinite && delta > 0 {
            breakElapsed = min(breakLimit, breakElapsed + delta)
        }
        if phase == .resting && breakElapsed + 0.001 >= breakLimit {
            finishBreak()
        }
    }

    func finishBreak() {
        guard isOnBreak else { return }
        guard verifyTourAndBookmarks(), verifyBreakPlayback() else { return }
        guard let nextID = nextStopID else {
            interrupt("The next stop is no longer available. Autoplay stopped")
            return
        }
        if sleepTimerPreventsContinuing(to: nextID, episodeEnded: breakEpisodeEnded) {
            interrupt("The sleep timer is set to stop at the end of this episode. Autoplay stopped")
            return
        }
        if hasUnsavedBreakReview {
            guard breakNote.trimmingCharacters(in: .whitespacesAndNewlines).count <= 1000 else {
                phase = .restPaused
                breakReviewError = "A tour note can contain up to 1,000 characters"
                message = "Break paused. Shorten the note before continuing"
                return
            }
            guard persistBreakReview(interruptOnFailure: true) else { return }
        }
        checkpointReady = false
        clearBreakReview()
        index += 1
        _ = playCurrent()
    }

    @discardableResult
    func persistBreakReview(interruptOnFailure: Bool) -> Bool {
        guard let tours, let saved = savedBreakReview else { return false }
        guard hasUnsavedBreakReview else {
            breakReviewError = nil
            return true
        }
        let note = breakNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard note.count <= 1000 else {
            breakReviewError = "A tour note can contain up to 1,000 characters"
            return false
        }
        let activeBreak = isOnBreak
        if activeBreak {
            guard verifyTourAndBookmarks() else { return false }
        }
        guard !tours.loadFailed else {
            breakReviewError = "Recover saved bookmark tours before saving this note"
            return false
        }
        let status = breakStatus
        let listenAgain = breakListenAgain
        let previousTransitioning = transitioning
        transitioning = true
        let success = tours.update(saved.tourID, status: "Saved bookmark tour break review") { tour in
            guard let itemIndex = tour.items.firstIndex(where: { $0.bookmarkID == saved.stopID }) else {
                throw BookmarkTourError.invalid("This stop is no longer in the bookmark tour")
            }
            let item = tour.items[itemIndex]
            guard item.reflection == saved.note, item.status == saved.status,
                  (item.listenAgain == true) == saved.listenAgain else {
                throw BookmarkTourError.invalid("This stop's note or review status changed. The unsaved note was kept")
            }
            tour.items[itemIndex].reflection = note
            tour.items[itemIndex].status = status
            tour.items[itemIndex].listenAgain = listenAgain ? true : nil
        }
        if success && activeBreak {
            expectedTour = tours.saved.tour(saved.tourID)
        }
        transitioning = previousTransitioning
        guard success else {
            let reason = "Could not save the break review: " + (tours.errorText ?? "Unknown error")
            breakReviewError = reason
            if interruptOnFailure {
                interrupt(reason)
            }
            return false
        }
        if editorNoteDraft?.stopID == saved.stopID {
            editorNoteDraft = nil
            editorDraftIsLatest = false
        }
        if activeBreak {
            breakNote = note
            savedBreakReview = BreakReview(
                tourID: saved.tourID,
                stopID: saved.stopID,
                note: note,
                status: status,
                listenAgain: listenAgain,
                bookmarkNote: player.map { $0.bookmarkStore.bookmark(id: saved.stopID)?.note ?? "" }
            )
            breakReviewError = nil
            saveCheckpoint()
        } else {
            updateRetainedRecap(saved)
            clearBreakReview()
        }
        return true
    }

    func clearBreakReview() {
        savedBreakReview = nil
        breakNote = ""
        breakStatus = .pending
        breakListenAgain = false
        breakReviewError = nil
    }

    func endBreakForStopping() {
        guard isOnBreak else { return }
        if hasUnsavedBreakReview {
            _ = persistBreakReview(interruptOnFailure: false)
        }
        if !hasUnsavedBreakReview {
            clearBreakReview()
        }
    }
}

@MainActor
public extension BookmarkTourAutoplayModel {
    func pauseBreak() {
        guard phase == .resting else { return }
        let previous = stage
        tick()
        guard phase == .resting, stage == previous else { return }
        phase = .restPaused
        message = "Break paused. Resume the break when you are ready"
        saveCheckpoint()
    }

    func resumeBreak() {
        guard phase == .restPaused else { return }
        tick()
        guard phase == .restPaused else { return }
        guard breakNote.trimmingCharacters(in: .whitespacesAndNewlines).count <= 1000 else {
            breakReviewError = "A tour note can contain up to 1,000 characters"
            return
        }
        breakLastClock = breakClock()
        phase = .resting
        message = nil
        saveCheckpoint()
    }

    @discardableResult
    func extendBreak(by seconds: Int = 10) -> Bool {
        guard isOnBreak else { return false }
        let previous = stage
        tick()
        guard isOnBreak, stage == previous else { return false }
        guard (1...600).contains(seconds) else {
            message = "Choose an extension between 1 and 600 seconds"
            return false
        }
        guard breakLimit < 600 else {
            message = "This break cannot be extended further"
            return false
        }
        let next = min(600, breakLimit + Double(seconds))
        let added = next - breakLimit
        breakLimit = next
        saveCheckpoint()
        message = "Extended this break by \(Int(added.rounded(.up))) seconds"
        return true
    }

    func continueAfterBreak() {
        guard isOnBreak else { return }
        let previous = stage
        tick()
        guard isOnBreak, stage == previous else { return }
        finishBreak()
    }

    @discardableResult
    func saveBreakReview() -> Bool {
        if isOnBreak {
            guard verifyTourAndBookmarks(), verifyBreakPlayback() else { return false }
            return persistBreakReview(interruptOnFailure: true)
        }
        guard hasRetainedBreakReview else { return false }
        return persistBreakReview(interruptOnFailure: false)
    }

    func discardRetainedBreakReview() {
        guard !isOnBreak else { return }
        clearBreakReview()
    }
}

@MainActor
extension BookmarkTourAutoplayModel {
    var hasCheckpointSession: Bool {
        sessionRecorder != nil
    }

    func saveCheckpointAfterChange() {
        guard !transitioning else { return }
        saveCheckpoint()
    }

    private func saveCheckpoint() {
        guard checkpointReady, !transitioning, isActive,
              let tours, let url = tours.checkpointURL,
              let stopID = currentStopID, sessionRecorder != nil else { return }
        let checkpointPhase: BookmarkTourCheckpointPhase
        switch phase {
        case .playing: checkpointPhase = .playing
        case .paused: checkpointPhase = .paused
        case .resting: checkpointPhase = .resting
        case .restPaused: checkpointPhase = .restPaused
        case .idle, .completed, .interrupted: return
        }
        if !isOnBreak && sessionRecorder?.playback(of: stopID) != .listening {
            return
        }
        observeSessionChanges()
        syncSessionListening()
        captureResumePosition()
        if let player {
            sessionRecorder?.observeBookmarks { player.bookmarkStore.bookmark(id: $0) }
        }
        guard let recorder = sessionRecorder else { return }
        var unsaved: BookmarkTourUnsavedNote?
        if hasUnsavedBreakReview, let saved = savedBreakReview,
           breakNote.trimmingCharacters(in: .whitespacesAndNewlines) != saved.note {
            unsaved = BookmarkTourUnsavedNote(
                bookmarkID: saved.stopID,
                text: breakNote.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        let reason = isOnBreak
            ? "The app closed unexpectedly during a note break. The last saved session was recovered"
            : "The app closed unexpectedly during autoplay. The last saved position was recovered"
        var recap = recorder.finish(
            outcome: .interrupted,
            reason: reason,
            at: tours.now(),
            unsavedNote: unsaved
        )
        recap.recoveredFromCheckpoint = true

        func safe(_ value: TimeInterval) -> TimeInterval {
            value.isFinite ? max(0, value) : 0
        }

        let current = recap.stops.first { $0.id == stopID }
        let position = isOnBreak ? safe(lastPosition) : (current?.pausedAtTime ?? safe(lastPosition))
        let left = isOnBreak ? safe(breakLimit - breakElapsed) : (current?.remainingSeconds ?? 0)
        let settings = expectedTour?.autoplaySettings ?? recap.autoplay ?? BookmarkTourAutoplaySettings()
        let draft = currentCheckpointNoteDraft()
        if let draft {
            recap.unsavedNote = BookmarkTourUnsavedNote(
                bookmarkID: draft.bookmarkID,
                text: draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        var checkpoint = BookmarkTourCheckpoint(
            savedAt: recap.endedAt,
            phase: checkpointPhase,
            stopIDs: stopIDs,
            index: index,
            currentStopID: stopID,
            audioPosition: position,
            remainingSeconds: left,
            elapsed: safe(elapsed),
            limit: safe(limit),
            breakElapsed: isOnBreak ? safe(breakElapsed) : 0,
            breakLimit: isOnBreak ? safe(breakLimit) : 0,
            breakNote: isOnBreak ? breakNote : "",
            breakStatus: isOnBreak ? breakStatus : nil,
            breakListenAgain: isOnBreak ? breakListenAgain : false,
            settings: settings,
            recap: recap
        )
        checkpoint.noteDraft = draft
        if checkpointWriteURL == url, let previous = lastCheckpoint,
           previous.hasSameProgress(as: checkpoint), tours.hasCheckpointFile {
            return
        }
        do {
            try tours.writeCheckpoint(checkpoint)
            lastCheckpoint = checkpoint
            checkpointWriteURL = url
            if tours.checkpointError != nil {
                tours.setCheckpointError(nil)
            }
        } catch {
            lastCheckpoint = nil
            tours.setCheckpointError(
                "Could not save the autoplay checkpoint: \(error.localizedDescription). Playback continues, but recent progress may not be recovered if the app closes unexpectedly."
            )
        }
    }
}

@MainActor
extension BookmarkTourAutoplayModel {
    func currentCheckpointNoteDraft() -> BookmarkTourCheckpointNoteDraft? {
        guard isActive else { return nil }
        var breakDraft: BookmarkTourCheckpointNoteDraft?
        if isOnBreak, let saved = savedBreakReview, saved.stopID == currentStopID,
           breakNote.trimmingCharacters(in: .whitespacesAndNewlines)
            != saved.note.trimmingCharacters(in: .whitespacesAndNewlines) {
            breakDraft = BookmarkTourCheckpointNoteDraft(
                stopID: saved.stopID,
                bookmarkID: saved.stopID,
                text: breakNote,
                originalTourNote: saved.note,
                originalBookmarkNote: saved.bookmarkNote
            )
        }
        if let editorNoteDraft {
            if editorDraftIsLatest || breakDraft == nil {
                return editorNoteDraft
            }
        }
        return breakDraft
    }

    func updateEditorNoteDraft(tourID editedTourID: UUID, stopID: UUID, original: String, text: String) {
        guard isActive, tourID == editedTourID,
              let tours,
              let item = tours.saved.tour(editedTourID)?.items.first(where: { $0.id == stopID }),
              sessionRecorder != nil else { return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines)
            == original.trimmingCharacters(in: .whitespacesAndNewlines) {
            clearEditorNoteDraft(stopID: stopID)
            return
        }
        let baseline: String?
        if let previous = editorNoteDraft, previous.stopID == item.id,
           previous.bookmarkID == item.bookmarkID {
            baseline = previous.originalBookmarkNote
        } else {
            baseline = player.map { $0.bookmarkStore.bookmark(id: item.bookmarkID)?.note ?? "" }
        }
        editorNoteDraft = BookmarkTourCheckpointNoteDraft(
            stopID: item.id,
            bookmarkID: item.bookmarkID,
            text: text,
            originalTourNote: original,
            originalBookmarkNote: baseline
        )
        editorDraftIsLatest = true
        saveCheckpointAfterChange()
    }

    func clearEditorNoteDraft(stopID: UUID) {
        guard editorNoteDraft?.stopID == stopID else { return }
        editorNoteDraft = nil
        editorDraftIsLatest = false
        saveCheckpointAfterChange()
    }
}
