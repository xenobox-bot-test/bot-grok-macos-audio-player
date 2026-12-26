import Foundation

public enum MiniPlayerSkipDirection: String, CaseIterable, Identifiable, Sendable {
    case backward
    case forward

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .backward: return "Skip Back"
        case .forward: return "Skip Forward"
        }
    }
}

public enum MiniPlayerSkipTrim {
    public static let skipPresets: [Int] = SkipInterval.presets
    public static let trimPresets: [TimeInterval] = ShowTrimLog.presets

    public static func storedSkipSeconds(_ seconds: Int?) -> Int? {
        guard let seconds, SkipInterval.presets.contains(seconds) else { return nil }
        return seconds
    }

    public static func effectiveSkipSeconds(stored: Int?, shared: MiniPlayerSkipInterval) -> Int {
        storedSkipSeconds(stored) ?? shared.rawValue
    }

    public static func symbolName(backward: Bool, seconds: Int) -> String {
        let base = backward ? "gobackward" : "goforward"
        return seconds == 5 ? base : "\(base).\(seconds)"
    }

    public static func playableStart(introSeconds: TimeInterval, outroSeconds: TimeInterval, duration: TimeInterval) -> TimeInterval {
        ShowTrimTiming.introTarget(introSeconds: introSeconds, outroSeconds: outroSeconds, duration: duration) ?? 0
    }

    public static func playableEnd(introSeconds: TimeInterval, outroSeconds: TimeInterval, duration: TimeInterval) -> TimeInterval {
        ShowTrimTiming.outroStart(outroSeconds: outroSeconds, introSeconds: introSeconds, duration: duration) ?? duration
    }

    public static func playableRangeText(introSeconds: TimeInterval, outroSeconds: TimeInterval, duration: TimeInterval) -> String {
        guard duration.isFinite, duration > 0 else { return MiniPlayerSkipTrimText.rangeUnknown }
        let start = playableStart(introSeconds: introSeconds, outroSeconds: outroSeconds, duration: duration)
        let end = playableEnd(introSeconds: introSeconds, outroSeconds: outroSeconds, duration: duration)
        let length = MiniPlayerTimeText.clock(max(end - start, 0))
        if start <= 0, end >= duration {
            return "Plays the whole episode, \(MiniPlayerTimeText.clock(duration)) long"
        }
        return "Plays \(MiniPlayerTimeText.clock(start)) to \(MiniPlayerTimeText.clock(end)), \(length) of \(MiniPlayerTimeText.clock(duration))"
    }

    public static func badgeText(backwardSeconds: Int, forwardSeconds: Int, introSeconds: TimeInterval, outroSeconds: TimeInterval) -> String {
        var parts = ["-\(backwardSeconds)/+\(forwardSeconds)"]
        let intro = ShowTrim.sanitized(introSeconds)
        let outro = ShowTrim.sanitized(outroSeconds)
        if intro > 0 { parts.append("I \(MiniPlayerTimeText.clock(intro))") }
        if outro > 0 { parts.append("O \(MiniPlayerTimeText.clock(outro))") }
        return parts.joined(separator: " ")
    }

    public static func isHighlighted(backwardSeconds: Int, forwardSeconds: Int, shared: MiniPlayerSkipInterval, introSeconds: TimeInterval, outroSeconds: TimeInterval) -> Bool {
        backwardSeconds != shared.rawValue
            || forwardSeconds != shared.rawValue
            || ShowTrim.sanitized(introSeconds) > 0
            || ShowTrim.sanitized(outroSeconds) > 0
    }
}

public enum MiniPlayerSkipTrimText {
    public static let title = "Skip and Trim"
    public static let idleBadge = "Skip"
    public static let rangeUnknown = "Play this episode to preview the part that plays"
    public static let noShow = "This track has no show, so intro and outro skip are unavailable"
    public static let noTrack = "Choose a track to change skip and trim"
    public static let resetSkipTitle = "Use Shared Skip Interval"
    public static let setIntroNowTitle = "Set Intro to Now"
    public static let setOutroNowTitle = "Set Outro from Now"
    public static let clearIntroTitle = "Clear Intro"
    public static let clearOutroTitle = "Clear Outro"
    public static let clearTrimTitle = "Clear Intro and Outro"
    public static let introClearedStatus = "Intro skip cleared for this show"
    public static let outroClearedStatus = "Outro skip cleared for this show"
    public static let trimClearedStatus = "Intro and outro skip cleared for this show"
    public static let skipResetStatus = "Skip buttons use the shared Mini Player skip interval again"

    public static func skipChangedStatus(direction: MiniPlayerSkipDirection, seconds: Int) -> String {
        switch direction {
        case .backward: return "Mini Player skips back \(seconds) seconds"
        case .forward: return "Mini Player skips forward \(seconds) seconds"
        }
    }

    public static func introSetStatus(_ seconds: TimeInterval) -> String {
        "Intro skip set to \(MiniPlayerTimeText.clock(seconds)) for this show"
    }

    public static func outroSetStatus(_ seconds: TimeInterval) -> String {
        "Outro skip set to the last \(MiniPlayerTimeText.clock(seconds)) for this show"
    }

    public static func skipSummary(backwardSeconds: Int, forwardSeconds: Int) -> String {
        "Back \(backwardSeconds)s, forward \(forwardSeconds)s"
    }

    public static func trimPresetTitle(_ seconds: TimeInterval) -> String {
        MiniPlayerTimeText.clock(seconds)
    }
}
