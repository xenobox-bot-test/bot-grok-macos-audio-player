import Foundation

public enum MiniPlayerSleepChoice: String, CaseIterable, Identifiable, Equatable, Sendable {
    case fifteenMinutes
    case thirtyMinutes
    case fortyFiveMinutes
    case sixtyMinutes
    case endOfTrack
    case endOfChapter
    case endOfQueue

    public var id: String { rawValue }

    public var minutes: Double? {
        switch self {
        case .fifteenMinutes: return 15
        case .thirtyMinutes: return 30
        case .fortyFiveMinutes: return 45
        case .sixtyMinutes: return 60
        case .endOfTrack, .endOfChapter, .endOfQueue: return nil
        }
    }

    public var title: String {
        switch self {
        case .fifteenMinutes: return "15 Minutes"
        case .thirtyMinutes: return "30 Minutes"
        case .fortyFiveMinutes: return "45 Minutes"
        case .sixtyMinutes: return "1 Hour"
        case .endOfTrack: return "End of Track"
        case .endOfChapter: return "End of Chapter"
        case .endOfQueue: return "End of Queue"
        }
    }

    public var startedStatusText: String {
        switch self {
        case .fifteenMinutes: return "Sleep timer set to 15 minutes from the Mini Player"
        case .thirtyMinutes: return "Sleep timer set to 30 minutes from the Mini Player"
        case .fortyFiveMinutes: return "Sleep timer set to 45 minutes from the Mini Player"
        case .sixtyMinutes: return "Sleep timer set to 1 hour from the Mini Player"
        case .endOfTrack: return "Sleep timer stops at the end of this track"
        case .endOfChapter: return "Sleep timer stops at the end of this chapter"
        case .endOfQueue: return "Sleep timer stops at the end of the queue"
        }
    }
}

public enum MiniPlayerSleepText {
    public static let extendMinutes = 5.0
    public static let extendTitle = "Add 5 Minutes"
    public static let cancelTitle = "Turn Off Sleep Timer"
    public static let needsTrack = "Play a track before starting the sleep timer from the Mini Player"
    public static let chapterUnavailable = "This track has no chapter to stop at"
    public static let cannotExtend = "Only a countdown sleep timer can be extended"
    public static let nothingToCancel = "No sleep timer is running"
    public static let cancelled = "Sleep timer turned off from the Mini Player"

    public static func extendedStatusText(remainingText: String?) -> String {
        guard let remainingText, !remainingText.isEmpty else { return "Added 5 minutes to the sleep timer" }
        return "Added 5 minutes to the sleep timer, \(remainingText) left"
    }

    public static func buttonHelp(isActive: Bool, remainingText: String?) -> String {
        guard isActive, let remainingText, !remainingText.isEmpty else { return "Sleep Timer" }
        return "Sleep Timer, \(remainingText)"
    }
}
