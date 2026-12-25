import Foundation

public enum SleepTimerMode: Equatable, Sendable {
    case countdown
    case endOfTrack
    case endOfChapter
    case endOfQueue
}

public enum SleepTimerState: Equatable, Sendable {
    case inactive
    case running
    case expired
}

public struct SleepTimer: Equatable, Sendable {
    public private(set) var state: SleepTimerState = .inactive
    public private(set) var mode: SleepTimerMode = .countdown
    public private(set) var remaining: TimeInterval = 0
    public private(set) var scheduledDuration: TimeInterval = 0

    public init() {}

    public var isActive: Bool { state == .running }

    public mutating func start(duration: TimeInterval) {
        guard duration.isFinite, duration > 0 else {
            cancel()
            return
        }
        mode = .countdown
        scheduledDuration = duration
        remaining = duration
        state = .running
    }

    public mutating func start(minutes: Double) {
        start(duration: minutes * 60)
    }

    public mutating func startAtEndOfTrack() {
        mode = .endOfTrack
        scheduledDuration = 0
        remaining = 0
        state = .running
    }

    public mutating func startAtEndOfChapter() {
        mode = .endOfChapter
        scheduledDuration = 0
        remaining = 0
        state = .running
    }

    public mutating func startAtEndOfQueue() {
        mode = .endOfQueue
        scheduledDuration = 0
        remaining = 0
        state = .running
    }

    @discardableResult
    public mutating func queueDidEnd() -> Bool {
        guard state == .running, mode == .endOfQueue else { return false }
        state = .expired
        return true
    }

    @discardableResult
    public mutating func chapterDidEnd() -> Bool {
        guard state == .running, mode == .endOfChapter else { return false }
        state = .expired
        return true
    }

    @discardableResult
    public mutating func advance(by seconds: TimeInterval) -> Bool {
        guard state == .running, mode == .countdown, seconds.isFinite, seconds > 0 else { return false }
        remaining = max(0, remaining - seconds)
        if remaining == 0 {
            state = .expired
            return true
        }
        return false
    }

    @discardableResult
    public mutating func trackDidFinish() -> Bool {
        guard state == .running, mode == .endOfTrack || mode == .endOfChapter else { return false }
        state = .expired
        return true
    }

    @discardableResult
    public mutating func extend(by seconds: TimeInterval) -> Bool {
        guard state == .running, mode == .countdown, seconds.isFinite, seconds > 0 else { return false }
        remaining += seconds
        scheduledDuration += seconds
        return true
    }

    public mutating func cancel() {
        state = .inactive
        remaining = 0
        scheduledDuration = 0
        mode = .countdown
    }

    public mutating func acknowledgeExpiration() {
        if state == .expired {
            cancel()
        }
    }
}
