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
    public var wrapsAtBoundaries = false

    private let engine: any AudioEngine

    public init(playlist: Playlist = Playlist(), engine: any AudioEngine) {
        self.playlist = playlist
        self.engine = engine
    }

    public var state: PlaybackState { stateMachine.state }

    public var currentTrack: AudioTrack? { playlist.currentTrack }

    public var duration: TimeInterval { engine.duration }

    public var currentTime: TimeInterval { engine.currentTime }

    public var isPlaying: Bool { stateMachine.isPlaying }

    public func setPlaylist(_ newPlaylist: Playlist) {
        playlist = newPlaylist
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
        guard playlist.remove(id: id) != nil else { return false }
        guard wasCurrent else { return true }
        engine.stop()
        _ = try? stateMachine.handle(.reset)
        if wasPlaying, playlist.currentTrack != nil {
            play()
        }
        return true
    }

    @discardableResult
    public func moveInQueue(from source: Int, to destination: Int) -> Bool {
        playlist.move(from: source, to: destination)
    }

    @discardableResult
    public func load(trackID: UUID) -> Bool {
        guard playlist.select(id: trackID), let track = playlist.currentTrack else { return false }
        return loadTrack(track)
    }

    @discardableResult
    public func loadCurrentTrack() -> Bool {
        guard let track = playlist.currentTrack else { return false }
        return loadTrack(track)
    }

    @discardableResult
    public func play() -> Bool {
        if stateMachine.state == .idle {
            guard loadCurrentTrack() else { return false }
        }
        guard stateMachine.canHandle(.play) else { return false }
        let started = engine.play()
        _ = try? stateMachine.handle(.play)
        return started
    }

    @discardableResult
    public func pause() -> Bool {
        guard stateMachine.canHandle(.pause) else { return false }
        engine.pause()
        _ = try? stateMachine.handle(.pause)
        return true
    }

    @discardableResult
    public func togglePlayPause() -> Bool {
        stateMachine.isPlaying ? pause() : play()
    }

    @discardableResult
    public func stop() -> Bool {
        guard stateMachine.canHandle(.stop) else { return false }
        engine.stop()
        _ = try? stateMachine.handle(.stop)
        return true
    }

    @discardableResult
    public func seek(to time: TimeInterval) -> Bool {
        guard engine.isLoaded else { return false }
        switch stateMachine.state {
        case .paused, .playing, .stopped:
            engine.currentTime = PlaybackTime.clamped(time, duration: engine.duration)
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
    }

    public func trackDidFinish() {
        guard stateMachine.canHandle(.finished) else { return }
        _ = try? stateMachine.handle(.finished)
        engine.stop()
    }

    @discardableResult
    public func next() -> TrackNavigationResult {
        advance { $0.selectNext(wraps: self.wrapsAtBoundaries) }
    }

    @discardableResult
    public func previous() -> TrackNavigationResult {
        advance { $0.selectPrevious(wraps: self.wrapsAtBoundaries) }
    }

    private func advance(_ move: (inout Playlist) -> AudioTrack?) -> TrackNavigationResult {
        let wasPlaying = stateMachine.isPlaying
        var candidate = playlist
        guard let track = move(&candidate) else { return .reachedBoundary }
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
        do {
            try stateMachine.handle(.load(trackID: track.id))
        } catch {
            return false
        }
        do {
            try engine.load(url: track.url)
        } catch {
            _ = try? stateMachine.handle(.fail(PlaybackController.failure(for: error)))
            return false
        }
        engine.rate = rate.value
        _ = try? stateMachine.handle(.loaded)
        return true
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
