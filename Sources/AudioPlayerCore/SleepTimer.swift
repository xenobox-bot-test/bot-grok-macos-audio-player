import Foundation

public enum SleepTimerMode: Equatable, Sendable {
    case countdown
    case endOfTrack
    case endOfChapter
    case endOfQueue
    case episodeCount
    case clockTime
}

public enum SleepTimerState: Equatable, Sendable {
    case inactive
    case running
    case expired
}

public enum EpisodeSleepOutcome: Equatable, Sendable {
    case notCounting
    case continuePlaying
    case stop
}

public enum EpisodeSleepCount {
    public static let minimum = 1
    public static let maximum = 20
    public static let presets = [1, 2, 3, 5]

    public static func clamped(_ count: Int) -> Int {
        min(max(count, minimum), maximum)
    }

    public static func menuTitle(for count: Int) -> String {
        count <= 1 ? "After this episode" : "After \(count) episodes"
    }

    public static func statusText(remaining: Int) -> String {
        remaining <= 1 ? "Stops after this episode" : "Stops after \(remaining) episodes"
    }
}

public struct SleepTimer: Equatable, Sendable {
    public private(set) var state: SleepTimerState = .inactive
    public private(set) var mode: SleepTimerMode = .countdown
    public private(set) var remaining: TimeInterval = 0
    public private(set) var scheduledDuration: TimeInterval = 0
    public private(set) var clockTime: SleepClockTime?
    public private(set) var clockTimeIsTomorrow = false
    public private(set) var remainingEpisodes = 0
    public private(set) var scheduledEpisodes = 0

    public init() {}

    public var isActive: Bool { state == .running }

    public mutating func start(duration: TimeInterval) {
        guard duration.isFinite, duration > 0 else {
            cancel()
            return
        }
        mode = .countdown
        remainingEpisodes = 0
        scheduledEpisodes = 0
        clockTime = nil
        clockTimeIsTomorrow = false
        scheduledDuration = duration
        remaining = duration
        state = .running
    }

    public mutating func start(minutes: Double) {
        start(duration: minutes * 60)
    }

    public mutating func startAtClockTime(_ time: SleepClockTime, remaining seconds: TimeInterval, stopsTomorrow: Bool) {
        guard seconds.isFinite, seconds > 0 else {
            cancel()
            return
        }
        mode = .clockTime
        remainingEpisodes = 0
        scheduledEpisodes = 0
        clockTime = time
        clockTimeIsTomorrow = stopsTomorrow
        scheduledDuration = seconds
        remaining = seconds
        state = .running
    }

    public mutating func startAtEndOfTrack() {
        mode = .endOfTrack
        remainingEpisodes = 0
        scheduledEpisodes = 0
        clockTime = nil
        clockTimeIsTomorrow = false
        scheduledDuration = 0
        remaining = 0
        state = .running
    }

    public mutating func startAtEndOfChapter() {
        mode = .endOfChapter
        remainingEpisodes = 0
        scheduledEpisodes = 0
        clockTime = nil
        clockTimeIsTomorrow = false
        scheduledDuration = 0
        remaining = 0
        state = .running
    }

    public mutating func startAtEndOfQueue() {
        mode = .endOfQueue
        remainingEpisodes = 0
        scheduledEpisodes = 0
        clockTime = nil
        clockTimeIsTomorrow = false
        scheduledDuration = 0
        remaining = 0
        state = .running
    }

    @discardableResult
    public mutating func startAfterEpisodes(_ count: Int) -> Bool {
        guard count >= EpisodeSleepCount.minimum else { return false }
        mode = .episodeCount
        clockTime = nil
        clockTimeIsTomorrow = false
        scheduledDuration = 0
        remaining = 0
        remainingEpisodes = EpisodeSleepCount.clamped(count)
        scheduledEpisodes = remainingEpisodes
        state = .running
        return true
    }

    public mutating func episodeDidFinish() -> EpisodeSleepOutcome {
        guard state == .running, mode == .episodeCount else { return .notCounting }
        remainingEpisodes = max(0, remainingEpisodes - 1)
        guard remainingEpisodes == 0 else { return .continuePlaying }
        state = .expired
        return .stop
    }

    @discardableResult
    public mutating func episodeQueueDidEnd() -> Bool {
        guard state == .running, mode == .episodeCount else { return false }
        remainingEpisodes = 0
        state = .expired
        return true
    }

    @discardableResult
    public mutating func addEpisode() -> Bool {
        guard state == .running, mode == .episodeCount, remainingEpisodes < EpisodeSleepCount.maximum else { return false }
        remainingEpisodes += 1
        scheduledEpisodes += 1
        return true
    }

    public var isCountingEpisodes: Bool {
        isActive && mode == .episodeCount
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
        guard state == .running, countsDown, seconds.isFinite, seconds > 0 else { return false }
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
        guard state == .running, countsDown, seconds.isFinite, seconds > 0 else { return false }
        remaining += seconds
        scheduledDuration += seconds
        if mode == .clockTime {
            mode = .countdown
            remainingEpisodes = 0
            scheduledEpisodes = 0
            clockTime = nil
            clockTimeIsTomorrow = false
        }
        return true
    }

    public var countsDown: Bool {
        mode == .countdown || mode == .clockTime
    }

    public mutating func cancel() {
        state = .inactive
        remaining = 0
        scheduledDuration = 0
        mode = .countdown
        remainingEpisodes = 0
        scheduledEpisodes = 0
        clockTime = nil
        clockTimeIsTomorrow = false
    }

    public mutating func acknowledgeExpiration() {
        if state == .expired {
            cancel()
        }
    }
}
