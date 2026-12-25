import Foundation

public struct FinishTimeTrack: Equatable, Sendable {
    public let duration: TimeInterval
    public let startPosition: TimeInterval
    public let rate: Float
    public let introSeconds: TimeInterval
    public let outroSeconds: TimeInterval
    public let keepsPositionInsideOutro: Bool

    public init(
        duration: TimeInterval,
        startPosition: TimeInterval = 0,
        rate: Float,
        introSeconds: TimeInterval = 0,
        outroSeconds: TimeInterval = 0,
        keepsPositionInsideOutro: Bool = false
    ) {
        self.duration = duration
        self.startPosition = startPosition
        self.rate = rate
        self.introSeconds = introSeconds
        self.outroSeconds = outroSeconds
        self.keepsPositionInsideOutro = keepsPositionInsideOutro
    }

    public var listeningSeconds: TimeInterval {
        let length = UpNextTimeLeft.sanitized(duration)
        guard length > 0 else { return 0 }
        var start = min(UpNextTimeLeft.sanitized(startPosition), length)
        if ShowTrimTiming.startsAtBeginning(start),
           let intro = ShowTrimTiming.introTarget(introSeconds: introSeconds, outroSeconds: outroSeconds, duration: length) {
            start = intro
        }
        var end = length
        if !keepsPositionInsideOutro,
           let outro = ShowTrimTiming.outroStart(outroSeconds: outroSeconds, introSeconds: introSeconds, duration: length),
           start < outro {
            end = outro
        }
        return max(0, end - start) / Double(PlaybackRate(rate).value)
    }
}

public struct FinishTimeEstimate: Equatable, Sendable {
    public let currentTrackListeningSeconds: TimeInterval?
    public let queueListeningSeconds: TimeInterval
    public let upcomingTrackCount: Int
    public let repeatsCurrentTrack: Bool

    public init(
        currentTrack: FinishTimeTrack?,
        upcomingTracks: [FinishTimeTrack],
        repeatsCurrentTrack: Bool = false
    ) {
        if let currentTrack, currentTrack.listeningSeconds > 0 {
            currentTrackListeningSeconds = currentTrack.listeningSeconds
        } else {
            currentTrackListeningSeconds = nil
        }
        self.repeatsCurrentTrack = repeatsCurrentTrack
        let upcoming = repeatsCurrentTrack || currentTrack == nil ? [] : upcomingTracks.filter { $0.listeningSeconds > 0 }
        upcomingTrackCount = upcoming.count
        queueListeningSeconds = (currentTrackListeningSeconds ?? 0) + upcoming.reduce(0) { $0 + $1.listeningSeconds }
    }

    public var showsQueueFinish: Bool {
        upcomingTrackCount > 0 && queueListeningSeconds > 0
    }

    public func currentTrackFinish(from now: Date) -> Date? {
        currentTrackListeningSeconds.map { now.addingTimeInterval($0) }
    }

    public func queueFinish(from now: Date) -> Date? {
        showsQueueFinish ? now.addingTimeInterval(queueListeningSeconds) : nil
    }
}

public enum FinishTimeFormatting {
    public static func clockText(
        for date: Date,
        relativeTo now: Date,
        calendar: Calendar = .autoupdatingCurrent,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let time = formatter.string(from: date)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days <= 0 {
            return time
        }
        if days == 1 {
            return time + " tomorrow"
        }
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.locale = locale
        dayFormatter.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return time + " " + dayFormatter.string(from: date)
    }

    public static func currentTrackText(clock: String, isPlaying: Bool) -> String {
        isPlaying ? "Ends \(clock)" : "Ends \(clock) if resumed"
    }

    public static func queueText(clock: String, isPlaying: Bool) -> String {
        isPlaying ? "Queue ends \(clock)" : "Queue ends \(clock) if resumed"
    }
}
