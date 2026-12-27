import Combine
import Foundation
import AudioPlayerCore

public enum BookmarkTourAutoplayPhase: Equatable, Sendable {
    case idle
    case playing
    case paused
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

    public var automaticTimer = true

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

    public var isActive: Bool { phase == .playing || phase == .paused }

    public var currentStopID: UUID? {
        guard tourID != nil, stopIDs.indices.contains(index) else { return nil }
        return stopIDs[index]
    }

    public var remaining: TimeInterval {
        let left = max(0, limit - elapsed)
        guard isActive, let player, player.currentTrack?.id == trackID, player.duration > 0 else {
            return left
        }
        return min(left, max(0, player.duration - player.currentTime))
    }

    public var canExtend: Bool {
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
        guard let tours else { return false }
        if isActive {
            stop()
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
        let selected = tour.items.dropFirst(startIndex).filter {
            !settings.onlyUnreviewed || $0.status == .pending || $0.listenAgain == true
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

        self.player = player
        tourID = id
        stopIDs = ids
        index = 0
        expectedTour = tour
        expectedBookmarks = locations
        trackID = nil
        message = nil
        tours.errorText = nil
        phase = .playing
        guard playCurrent() else { return false }
        startTimer()
        return true
    }

    public func pause() {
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
        player.refresh()
    }

    public func resume() {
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
        player.refresh()
    }

    @discardableResult
    public func extend(by seconds: Int = 10) -> Bool {
        guard isActive else { return false }
        let previousIndex = index
        tick()
        guard isActive, index == previousIndex, let player else { return false }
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
        message = "Extended this stop by \(Int(added.rounded(.up))) seconds"
        return true
    }

    public func skip() {
        guard isActive else { return }
        let previousIndex = index
        tick()
        guard isActive, index == previousIndex else { return }
        advance(skipped: true)
    }

    public func stop() {
        guard isActive else { return }
        pauseOwnedPlayback()
        endTimer()
        phase = .idle
        message = "Autoplay stopped"
    }

    public func tick() {
        guard isActive, !transitioning, let player else { return }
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
            interrupt("The sleep timer stopped playback. Autoplay stopped")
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
        endTimer()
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
            interrupt("The sleep timer stopped playback. Autoplay stopped")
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
        transitioning = true
        let played = tours.play(stopID, in: tourID, player: player)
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
        trackID = location.trackID
        expectedTour = tour
        startPosition = player.currentTime
        lastPosition = player.currentTime
        elapsed = 0
        limit = Double(tour.autoplaySeconds(for: stopID))
        captureCounters()

        if player.duration > 0 && player.currentTime >= player.duration {
            interrupt("This bookmark is at the end of the audio file. Autoplay stopped")
            return false
        }
        phase = .playing
        message = nil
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

        if nextID != nil {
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
        phase = .completed
        elapsed = min(elapsed, limit)
        message = "Autoplay finished. Played through \(stopIDs.count) \(stopIDs.count == 1 ? "stop" : "stops")"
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

    private func interrupt(_ reason: String, pause: Bool = true) {
        if pause {
            pauseOwnedPlayback()
        }
        endTimer()
        phase = .interrupted
        message = reason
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
