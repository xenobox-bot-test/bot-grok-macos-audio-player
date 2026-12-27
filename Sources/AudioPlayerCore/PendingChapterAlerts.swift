import Foundation

public struct PendingChapterAlertItem: Codable, Equatable, Hashable, Sendable {
    public let chapter: Int
    public let trackID: UUID?

    public init(chapter: Int, trackID: UUID?) {
        self.chapter = chapter
        self.trackID = trackID
    }
}

public struct PendingChapterAlert: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let playlistName: String
    public let destinationName: String?
    public let readyChapters: [Int]
    public let reviewEpisodes: [String]
    public let episodeTitles: [String]
    public let pendingCount: Int
    public let items: [PendingChapterAlertItem]

    public init(
        id: UUID,
        playlistName: String,
        destinationName: String?,
        readyChapters: [Int],
        reviewEpisodes: [String],
        episodeTitles: [String],
        pendingCount: Int,
        items: [PendingChapterAlertItem]
    ) {
        self.id = id
        self.playlistName = playlistName
        self.destinationName = destinationName
        self.readyChapters = readyChapters
        self.reviewEpisodes = reviewEpisodes
        self.episodeTitles = episodeTitles
        self.pendingCount = pendingCount
        self.items = items
    }

    public var isComplete: Bool {
        readyChapters.count == pendingCount && destinationName != nil
    }

    public var headline: String {
        if !readyChapters.isEmpty {
            let count = readyChapters.count
            return "\(count) shared \(count == 1 ? "chapter is" : "chapters are") ready for \(destinationName ?? playlistName)"
        }
        return "Shared chapters for \(destinationName ?? playlistName) need your review"
    }

    public var detail: String {
        var parts: [String] = []
        if !episodeTitles.isEmpty {
            parts.append(episodeTitles.joined(separator: ", "))
        }
        let remaining = pendingCount - readyChapters.count
        if remaining > 0 {
            parts.append("\(remaining) still waiting or needing review")
        }
        if !reviewEpisodes.isEmpty {
            parts.append("Check " + reviewEpisodes.joined(separator: ", "))
        }
        if destinationName == nil {
            parts.append("The destination playlist was deleted. Choose another destination")
        }
        return parts.joined(separator: ". ")
    }
}

public struct PendingChapterAlertSuppression: Codable, Equatable, Sendable {
    public var pendingID: UUID
    public var acknowledged: [PendingChapterAlertItem]
    public var snoozedUntil: Date?

    public init(pendingID: UUID, acknowledged: [PendingChapterAlertItem], snoozedUntil: Date?) {
        self.pendingID = pendingID
        self.acknowledged = acknowledged
        self.snoozedUntil = snoozedUntil
    }

    public func hides(_ alert: PendingChapterAlert, at now: Date) -> Bool {
        guard pendingID == alert.id else { return false }
        let known = Set(acknowledged)
        guard alert.items.allSatisfy({ known.contains($0) }) else { return false }
        if let snoozedUntil {
            return now < snoozedUntil
        }
        return true
    }
}

public enum PendingChapterSnooze: String, CaseIterable, Identifiable, Sendable {
    case fifteenMinutes
    case oneHour
    case tomorrowMorning

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fifteenMinutes: return "In 15 Minutes"
        case .oneHour: return "In 1 Hour"
        case .tomorrowMorning: return "Tomorrow at 9 AM"
        }
    }

    public func date(after now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .fifteenMinutes:
            return now.addingTimeInterval(15 * 60)
        case .oneHour:
            return now.addingTimeInterval(60 * 60)
        case .tomorrowMorning:
            let start = calendar.startOfDay(for: now)
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)
                ?? tomorrow.addingTimeInterval(9 * 60 * 60)
        }
    }
}

public struct PendingChapterAlertPreferences: StudyPersistedState {
    public var enabled = true
    public var onlyCompletePlaylists = false
    public var suppressions: [PendingChapterAlertSuppression] = []

    public init() {}

    public func validate() throws {
        let ids = suppressions.map { $0.pendingID }
        guard Set(ids).count == ids.count else {
            throw ChapterPlaylistError.invalid("The saved shared chapter notifications are invalid")
        }
    }
}
