import Foundation
import AudioPlayerCore

enum AudioToolPlaybackEvent {
    case tick
    case completed
    case interrupted(String, failed: Bool)
}

@MainActor
final class AudioToolPlaybackDriver {
    weak var player: PlayerViewModel?
    private(set) var isActive = false
    private(set) var position: TimeInterval = 0
    private(set) var segment: AudioToolSegment?
    var onEvent: ((AudioToolPlaybackEvent) -> Void)?

    private var monitor: Task<Void, Never>?
    private var token = UUID()
    private var expectedLoad = 0
    private var expectedFinish = 0
    private var expectedStop = 0
    private var expectedSeek = 0
    private var observedExternalSeek = 0
    private(set) var externalSeekCount = 0
    var pendingDiscontinuity = false
    private var coverageSeekCount = 0

    private func noteDiscontinuity(_ count: Int) {
        if count != coverageSeekCount {
            coverageSeekCount = count
            pendingDiscontinuity = true
        }
    }
    private var expectedSleep = 0
    private var transitioning = false

    deinit { monitor?.cancel() }

    var isPlaying: Bool {
        isActive && ownsPlayer && (player?.isPlaying ?? false)
    }

    private var ownsPlayer: Bool {
        guard let player, let segment else { return false }
        return player.activeAudioToolDriver === self &&
            player.currentTrack?.id == segment.trackID &&
            player.controller.chapterAudioLoadCount == expectedLoad
    }

    func preflight(_ segment: AudioToolSegment, at time: TimeInterval) throws -> AudioTrack {
        guard let player else {
            throw AudioToolError.invalid("The player is not connected")
        }
        let track = try segment.validate(in: player.library)
        guard time.isFinite, time >= segment.start, time < segment.end else {
            throw AudioToolError.invalid("Choose a position inside the audio segment")
        }
        if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
            throw AudioToolError.invalid("The audio file for \(track.title) is missing")
        }
        return track
    }

    func start(_ segment: AudioToolSegment, at time: TimeInterval, autoplay: Bool = true) throws {
        let track = try preflight(segment, at: time)
        guard let player else { throw AudioToolError.invalid("The player is not connected") }
        end(pause: true)
        let tools = player.chapterPlaylists
        if tools.isActive { tools.stop() }
        if tools.loopPractice.isActive { tools.loopPractice.stop() }
        tools.cueAlbums.relinquish()
        tools.plsPlaylists.relinquish()
        tools.recordingComparisons.relinquish()
        if let other = player.activeAudioToolDriver, other !== self {
            other.interrupt("Playback ended because another player tool started", pause: false, failed: false)
        }
        tools.pendingAlerts.quickChoices.stopPreview(resume: false)

        transitioning = true
        defer {
            transitioning = false
            player.refresh()
        }
        let controller = player.controller
        controller.clearChapterRepeat()
        controller.clearSegmentLoop()
        if let queued = controller.queue.first(where: { $0.id == track.id }), queued.url != track.url {
            _ = controller.removeFromQueue(id: track.id)
        }
        if !controller.queue.contains(where: { $0.id == track.id }) {
            _ = controller.enqueue(track)
        }
        player.relinquishRegisteredAudioTools()
        guard controller.load(trackID: track.id) else {
            throw AudioToolError.invalid("Could not open \(track.title)")
        }
        if controller.duration.isFinite, controller.duration > 0, segment.end > controller.duration + 0.05 {
            throw AudioToolError.invalid("The audio file for \(track.title) is shorter than expected")
        }
        guard controller.play(), controller.seek(to: time) else {
            _ = controller.pause()
            throw AudioToolError.invalid("Could not play \(track.title)")
        }
        if !autoplay { _ = controller.pause() }

        self.segment = segment
        position = time
        pendingDiscontinuity = false
        isActive = true
        player.activeAudioToolDriver = self
        recordCounters()
        let currentToken = UUID()
        token = currentToken
        controller.chapterPlaylistFinishHandler = { [weak self] in
            guard let self, self.token == currentToken else { return }
            self.check()
        }
        startMonitoring()
    }

    private func detectExternalSeek() {
        guard isActive, ownsPlayer, let player else { return }
        if player.controller.userSeekCount != observedExternalSeek {
            observedExternalSeek = player.controller.userSeekCount
            externalSeekCount += 1
        }
    }

    func capture() {
        detectExternalSeek()
        guard isActive, ownsPlayer, let player, let segment else { return }
        guard player.controller.finishedPlaybackCount == expectedFinish else { return }
        let time = player.currentTime
        if time.isFinite {
            noteDiscontinuity(player.controller.userSeekCount)
            position = min(segment.end, max(segment.start, time))
        }
    }

    func end(pause: Bool) {
        guard isActive else { return }
        capture()
        monitor?.cancel()
        monitor = nil
        token = UUID()
        let owned = ownsPlayer
        isActive = false
        if let player, player.activeAudioToolDriver === self {
            player.activeAudioToolDriver = nil
            let tools = player.chapterPlaylists
            let otherOwner = tools.isActive || tools.loopPractice.isActive || tools.cueAlbums.isActive ||
                tools.plsPlaylists.isActive || tools.recordingComparisons.isActive
            if !otherOwner {
                player.controller.chapterPlaylistFinishHandler = nil
                if pause && owned && player.isPlaying {
                    _ = player.controller.pause()
                }
            }
        }
        player?.refresh()
    }

    func interrupt(_ message: String, pause: Bool, failed: Bool) {
        guard isActive else { return }
        end(pause: pause)
        onEvent?(.interrupted(message, failed: failed))
    }

    func releaseIfPlayerChanged() {
        guard isActive, !transitioning, player != nil else { return }
        if !ownsPlayer {
            interrupt("Playback ended because other audio was opened", pause: false, failed: false)
        }
    }

    func togglePause() throws {
        check()
        guard isActive, ownsPlayer, let player else {
            throw AudioToolError.invalid("Start playback first")
        }
        capture()
        if player.isPlaying {
            guard player.controller.pause() else {
                throw AudioToolError.invalid("Could not pause playback")
            }
        } else {
            detectExternalSeek()
            guard player.controller.play(), player.controller.seek(to: position) else {
                interrupt("Could not resume playback", pause: true, failed: true)
                throw AudioToolError.invalid("Could not resume playback")
            }
            coverageSeekCount = player.controller.userSeekCount
            expectedSeek = player.controller.userSeekCount
            observedExternalSeek = player.controller.userSeekCount
        }
        player.refresh()
    }

    func seek(to time: TimeInterval) throws {
        guard isActive, ownsPlayer, let player, let segment else {
            throw AudioToolError.invalid("Start playback before seeking")
        }
        guard time.isFinite, time >= segment.start, time < segment.end else {
            throw AudioToolError.invalid("Choose a position inside the audio segment")
        }
        detectExternalSeek()
        guard player.controller.seek(to: time) else {
            throw AudioToolError.invalid("Could not move to that position")
        }
        position = time
        expectedSeek = player.controller.userSeekCount
        observedExternalSeek = player.controller.userSeekCount
        coverageSeekCount = player.controller.userSeekCount
        player.refresh()
    }

    func check() {
        guard isActive, !transitioning, let player, let segment else { return }
        let controller = player.controller
        let tools = player.chapterPlaylists
        if tools.isActive || tools.loopPractice.isActive || tools.cueAlbums.isActive ||
            tools.plsPlaylists.isActive || tools.recordingComparisons.isActive {
            interrupt("Playback ended because another player tool started", pause: false, failed: false)
            return
        }
        guard ownsPlayer else {
            interrupt("Playback ended because other audio was opened", pause: false, failed: false)
            return
        }
        detectExternalSeek()
        if controller.sleepPauseCount + controller.sleepStoppedFinishCount != expectedSleep {
            interrupt("Playback stopped by the sleep timer", pause: true, failed: false)
            return
        }
        if case .failed = controller.state {
            interrupt("The audio could not be played. Check its audio file", pause: false, failed: true)
            return
        }
        if controller.finishedPlaybackCount != expectedFinish {
            noteDiscontinuity(controller.userSeekCount)
            player.consumeChapterPlaylistFinishedTracks()
            position = segment.end
            end(pause: false)
            onEvent?(.completed)
            return
        }
        if controller.playbackStopCount != expectedStop || controller.state == .stopped || controller.state == .idle {
            interrupt("Playback stopped", pause: false, failed: false)
            return
        }
        let time = player.currentTime
        guard time.isFinite else {
            interrupt("The current playback time is unavailable", pause: true, failed: true)
            return
        }
        if controller.userSeekCount != expectedSeek {
            noteDiscontinuity(controller.userSeekCount)
            expectedSeek = controller.userSeekCount
            if time < segment.start - 0.05 || time >= segment.end {
                interrupt("Playback ended because you moved outside the segment", pause: false, failed: false)
                return
            }
        }
        if time >= segment.end {
            position = segment.end
            completeWithinSegment()
            return
        }
        if time < segment.start - 0.5 {
            interrupt("Playback ended because the audio moved before the segment", pause: false, failed: false)
            return
        }
        position = max(segment.start, time)
        onEvent?(.tick)
    }

    private func completeWithinSegment() {
        let saved = position
        end(pause: true)
        position = saved
        onEvent?(.completed)
    }

    private func recordCounters() {
        guard let controller = player?.controller else { return }
        expectedLoad = controller.chapterAudioLoadCount
        expectedFinish = controller.finishedPlaybackCount
        expectedStop = controller.playbackStopCount
        expectedSeek = controller.userSeekCount
        observedExternalSeek = controller.userSeekCount
        coverageSeekCount = controller.userSeekCount
        expectedSleep = controller.sleepPauseCount + controller.sleepStoppedFinishCount
    }

    private func startMonitoring() {
        monitor?.cancel()
        monitor = nil
        guard let player, player.chapterPlaylists.automaticMonitoring else { return }
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 150_000_000)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.check()
                if !self.isActive { return }
            }
        }
    }
}

@MainActor
func writeAudioToolExport(_ data: Data, to url: URL, player: PlayerViewModel?, storage: URL?) throws {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard url.isFileURL else {
        throw AudioToolError.invalid("Choose a local destination")
    }
    let destination = url.standardizedFileURL.resolvingSymlinksInPath()
    let protected = (player?.library.map(\.url) ?? []) + (storage.map { [$0, $0.appendingPathExtension("corrupt")] } ?? [])
    guard !protected.contains(where: { $0.standardizedFileURL.resolvingSymlinksInPath() == destination }) else {
        throw AudioToolError.invalid("Choose a different file so that audio and saved data are not overwritten")
    }
    try data.write(to: url, options: .atomic)
}

func readAudioToolImport(_ url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard url.isFileURL else {
        throw AudioToolError.invalid("Choose a local file")
    }
    let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
    guard values.isRegularFile == true, let size = values.fileSize, size <= 10_000_000 else {
        throw AudioToolError.invalid("Choose a file smaller than 10 MB")
    }
    let data = try Data(contentsOf: url)
    guard data.count <= 10_000_000 else {
        throw AudioToolError.invalid("Choose a file smaller than 10 MB")
    }
    return data
}
