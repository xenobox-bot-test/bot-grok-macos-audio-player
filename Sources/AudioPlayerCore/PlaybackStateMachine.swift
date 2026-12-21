import Foundation

public enum PlaybackState: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case stopped
    case failed(PlaybackFailure)
}

public enum PlaybackFailure: Equatable, Sendable {
    case fileNotFound
    case unsupportedFormat
    case corruptedFile
    case unknown(String)
}

public enum PlaybackEvent: Equatable, Sendable {
    case load(trackID: UUID)
    case loaded
    case play
    case pause
    case stop
    case finished
    case fail(PlaybackFailure)
    case reset
}

public struct InvalidTransition: Error, Equatable, Sendable {
    public let state: PlaybackState
    public let event: PlaybackEvent
}

public struct PlaybackStateMachine: Equatable, Sendable {
    public private(set) var state: PlaybackState
    public private(set) var currentTrackID: UUID?

    public init(state: PlaybackState = .idle, currentTrackID: UUID? = nil) {
        self.state = state
        self.currentTrackID = currentTrackID
    }

    public var isPlaying: Bool { state == .playing }

    public func canHandle(_ event: PlaybackEvent) -> Bool {
        nextState(for: event) != nil
    }

    @discardableResult
    public mutating func handle(_ event: PlaybackEvent) throws -> PlaybackState {
        guard let next = nextState(for: event) else {
            throw InvalidTransition(state: state, event: event)
        }
        switch event {
        case .load(let trackID):
            currentTrackID = trackID
        case .reset:
            currentTrackID = nil
        default:
            break
        }
        state = next
        return state
    }

    func nextState(for event: PlaybackEvent) -> PlaybackState? {
        switch (state, event) {
        case (_, .reset):
            return .idle
        case (.idle, .load), (.loading, .load), (.playing, .load), (.paused, .load), (.stopped, .load), (.failed(_), .load):
            return .loading
        case (.loading, .loaded):
            return .paused
        case (.loading, .fail(let failure)), (.playing, .fail(let failure)), (.paused, .fail(let failure)):
            return .failed(failure)
        case (.paused, .play), (.stopped, .play):
            return .playing
        case (.playing, .play):
            return .playing
        case (.playing, .pause):
            return .paused
        case (.paused, .pause):
            return .paused
        case (.playing, .stop), (.paused, .stop), (.stopped, .stop):
            return .stopped
        case (.playing, .finished):
            return .stopped
        default:
            return nil
        }
    }
}
