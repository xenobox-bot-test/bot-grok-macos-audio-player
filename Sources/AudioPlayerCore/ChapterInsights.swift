import Foundation

public struct ChapterListeningInterval: Codable, Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval

    public init(start: TimeInterval, end: TimeInterval) {
        self.start = start
        self.end = end
    }

    public static func merged(_ intervals: [ChapterListeningInterval]) -> [ChapterListeningInterval] {
        let sorted = intervals.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var result: [ChapterListeningInterval] = []
        for interval in sorted {
            if let last = result.last, interval.start <= last.end + 0.01 {
                result[result.count - 1].end = max(last.end, interval.end)
            } else {
                result.append(interval)
            }
        }
        return result
    }
}

public struct ChapterListeningRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var day: String
    public var trackID: UUID
    public var chapterID: UUID?
    public var episodeTitle: String
    public var chapterTitle: String
    public var chapterStart: TimeInterval
    public var chapterEnd: TimeInterval
    public var playlistID: UUID?
    public var playlistName: String?
    public var audioSeconds: TimeInterval
    public var listeningSeconds: TimeInterval
    public var intervals: [ChapterListeningInterval]

    public var chapterKey: String {
        trackID.uuidString + ":" + (chapterID?.uuidString ?? "episode")
    }
}

public enum ChapterInsightsPeriod: String, Codable, CaseIterable, Identifiable, Sendable {
    case today
    case sevenDays
    case thirtyDays
    case allTime
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: return "Today"
        case .sevenDays: return "Last 7 Days"
        case .thirtyDays: return "Last 30 Days"
        case .allTime: return "All Time"
        case .custom: return "Custom Range"
        }
    }
}

public enum ChapterInsightsSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case playlists
    case library

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Listening"
        case .playlists: return "Chapter Playlists"
        case .library: return "Regular Listening"
        }
    }
}

public struct ChapterInsightsState: StudyPersistedState {
    public var records: [ChapterListeningRecord] = []
    public var period: ChapterInsightsPeriod = .sevenDays
    public var source: ChapterInsightsSource = .all
    public var trackFilter: UUID?
    public var customStart: Date?
    public var customEnd: Date?
    public var weeklyMinutesGoal = 120
    public var weeklyChaptersGoal = 10
    public var completionThreshold = 0.9
    public var recordingEnabled = true

    public init() {}

    public func validate() throws {
        guard (1...10_080).contains(weeklyMinutesGoal),
              (1...1_000).contains(weeklyChaptersGoal),
              completionThreshold.isFinite,
              completionThreshold >= 0.5, completionThreshold <= 1 else {
            throw ChapterPlaylistError.invalid("The saved chapter listening goals are invalid")
        }
        if period == .custom {
            guard let customStart, let customEnd, customStart <= customEnd else {
                throw ChapterPlaylistError.invalid("Choose a start date that is on or before the end date")
            }
        }
        guard Set(records.map { $0.id }).count == records.count else {
            throw ChapterPlaylistError.invalid("The saved chapter listening history contains duplicates")
        }
        for record in records {
            guard record.audioSeconds.isFinite, record.audioSeconds >= 0,
                  record.listeningSeconds.isFinite, record.listeningSeconds >= 0,
                  record.chapterStart.isFinite, record.chapterEnd.isFinite,
                  record.chapterStart >= 0, record.chapterEnd > record.chapterStart,
                  record.intervals.allSatisfy({
                      $0.start.isFinite && $0.end.isFinite
                          && $0.start >= record.chapterStart && $0.end <= record.chapterEnd
                          && $0.end >= $0.start
                  }) else {
                throw ChapterPlaylistError.invalid("The saved chapter listening history is invalid")
            }
        }
    }
}

public struct ChapterInsightsSegment: Equatable, Sendable {
    public var trackID: UUID
    public var chapterID: UUID?
    public var episodeTitle: String
    public var chapterTitle: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(trackID: UUID, chapterID: UUID?, episodeTitle: String, chapterTitle: String, start: TimeInterval, end: TimeInterval) {
        self.trackID = trackID
        self.chapterID = chapterID
        self.episodeTitle = episodeTitle
        self.chapterTitle = chapterTitle
        self.start = start
        self.end = end
    }
}

public struct ChapterInsightsChapter: Identifiable, Equatable, Sendable {
    public var id: String
    public var trackID: UUID
    public var chapterID: UUID?
    public var episodeTitle: String
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var listeningSeconds: TimeInterval
    public var coverage: Double
    public var completed: Bool
}

public struct ChapterInsightsEpisode: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var listeningSeconds: TimeInterval
    public var chapters: Int
    public var completedChapters: Int
    public var coverage: Double
}

public struct ChapterInsightsPlaylist: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var listeningSeconds: TimeInterval
    public var chapters: Int
    public var completedChapters: Int
}

public struct ChapterInsightsDay: Identifiable, Equatable, Sendable {
    public var id: String
    public var listeningSeconds: TimeInterval
}

public struct ChapterInsightsSummary: Equatable, Sendable {
    public var listeningSeconds: TimeInterval = 0
    public var audioSeconds: TimeInterval = 0
    public var chapters: [ChapterInsightsChapter] = []
    public var episodes: [ChapterInsightsEpisode] = []
    public var playlists: [ChapterInsightsPlaylist] = []
    public var days: [ChapterInsightsDay] = []
    public var weeklyListeningSeconds: TimeInterval = 0
    public var weeklyCompletedChapters = 0

    public init() {}

    public var completedChapters: Int { chapters.filter { $0.completed }.count }
    public var completionRate: Double {
        chapters.isEmpty ? 0 : Double(completedChapters) / Double(chapters.count)
    }
}

public enum ChapterInsights {
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    public static func segments(
        track: AudioTrack,
        episodeTitle: String,
        candidates: [ChapterPlaylistCandidate]
    ) -> [ChapterInsightsSegment] {
        let duration = track.duration
        var result: [ChapterInsightsSegment] = []
        for candidate in candidates.sorted(by: { $0.chapter.startTime < $1.chapter.startTime }) {
            let start = candidate.chapter.startTime
            let end = candidate.endTime ?? duration
            guard end > start else { continue }
            if result.isEmpty && start > 0 {
                result.append(ChapterInsightsSegment(
                    trackID: track.id, chapterID: nil, episodeTitle: episodeTitle,
                    chapterTitle: "Before First Chapter", start: 0, end: start
                ))
            }
            result.append(ChapterInsightsSegment(
                trackID: track.id, chapterID: candidate.chapter.id, episodeTitle: episodeTitle,
                chapterTitle: candidate.chapter.title, start: start, end: end
            ))
        }
        if result.isEmpty && duration > 0 {
            result.append(ChapterInsightsSegment(
                trackID: track.id, chapterID: nil, episodeTitle: episodeTitle,
                chapterTitle: "Entire Episode", start: 0, end: duration
            ))
        }
        return result
    }

    public static func record(
        from start: TimeInterval,
        to end: TimeInterval,
        segments: [ChapterInsightsSegment],
        date: Date,
        rate: Float,
        playlist: ChapterPlaylist?,
        calendar: Calendar = .current,
        into state: inout ChapterInsightsState
    ) {
        guard state.recordingEnabled, start.isFinite, end.isFinite, start >= 0, end > start else { return }
        let speed = Double(rate.isFinite && rate > 0 ? rate : 1)
        let day = dayKey(date, calendar: calendar)
        for segment in segments {
            let lower = max(start, segment.start)
            let upper = min(end, segment.end)
            guard upper > lower else { continue }
            let id = [
                day,
                segment.trackID.uuidString,
                segment.chapterID?.uuidString ?? "episode",
                playlist?.id.uuidString ?? "library"
            ].joined(separator: "|")
            let interval = ChapterListeningInterval(start: lower, end: upper)
            if let index = state.records.firstIndex(where: { $0.id == id }) {
                var record = state.records[index]
                if record.chapterStart != segment.start || record.chapterEnd != segment.end {
                    record.chapterStart = segment.start
                    record.chapterEnd = segment.end
                    record.intervals = record.intervals.compactMap { old in
                        let a = max(old.start, segment.start)
                        let b = min(old.end, segment.end)
                        return b > a ? ChapterListeningInterval(start: a, end: b) : nil
                    }
                }
                record.episodeTitle = segment.episodeTitle
                record.chapterTitle = segment.chapterTitle
                record.playlistName = playlist?.name
                record.audioSeconds += upper - lower
                record.listeningSeconds += (upper - lower) / speed
                record.intervals = ChapterListeningInterval.merged(record.intervals + [interval])
                state.records[index] = record
            } else {
                state.records.append(ChapterListeningRecord(
                    id: id,
                    day: day,
                    trackID: segment.trackID,
                    chapterID: segment.chapterID,
                    episodeTitle: segment.episodeTitle,
                    chapterTitle: segment.chapterTitle,
                    chapterStart: segment.start,
                    chapterEnd: segment.end,
                    playlistID: playlist?.id,
                    playlistName: playlist?.name,
                    audioSeconds: upper - lower,
                    listeningSeconds: (upper - lower) / speed,
                    intervals: [interval]
                ))
            }
        }
    }

    public static func range(
        for state: ChapterInsightsState,
        now: Date,
        calendar: Calendar = .current
    ) -> (start: String, end: String)? {
        let today = calendar.startOfDay(for: now)
        switch state.period {
        case .today:
            let key = dayKey(today, calendar: calendar)
            return (key, key)
        case .sevenDays, .thirtyDays:
            let offset = state.period == .sevenDays ? -6 : -29
            let start = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            return (dayKey(start, calendar: calendar), dayKey(today, calendar: calendar))
        case .allTime:
            return nil
        case .custom:
            let start = state.customStart ?? today
            let end = state.customEnd ?? today
            return (dayKey(start, calendar: calendar), dayKey(end, calendar: calendar))
        }
    }

    private static func chapterSummaries(
        _ records: [ChapterListeningRecord],
        threshold: Double
    ) -> [ChapterInsightsChapter] {
        let grouped = Dictionary(grouping: records, by: { $0.chapterKey })
        var result: [ChapterInsightsChapter] = []
        for (key, values) in grouped {
            let ordered = values.sorted { $0.day < $1.day }
            guard let latest = ordered.last else { continue }
            let intervals = values.flatMap { $0.intervals }.compactMap { interval -> ChapterListeningInterval? in
                let start = max(interval.start, latest.chapterStart)
                let end = min(interval.end, latest.chapterEnd)
                return end > start ? ChapterListeningInterval(start: start, end: end) : nil
            }
            let covered = ChapterListeningInterval.merged(intervals).reduce(0) { $0 + ($1.end - $1.start) }
            let length = latest.chapterEnd - latest.chapterStart
            let coverage = length > 0 ? min(1, max(0, covered / length)) : 0
            result.append(ChapterInsightsChapter(
                id: key,
                trackID: latest.trackID,
                chapterID: latest.chapterID,
                episodeTitle: latest.episodeTitle,
                title: latest.chapterTitle,
                start: latest.chapterStart,
                end: latest.chapterEnd,
                listeningSeconds: values.reduce(0) { $0 + $1.listeningSeconds },
                coverage: coverage,
                completed: coverage + 0.000_001 >= threshold
            ))
        }
        return result.sorted {
            if $0.episodeTitle != $1.episodeTitle {
                return $0.episodeTitle.localizedCaseInsensitiveCompare($1.episodeTitle) == .orderedAscending
            }
            if $0.trackID != $1.trackID { return $0.trackID.uuidString < $1.trackID.uuidString }
            return $0.start < $1.start
        }
    }

    public static func summary(
        state: ChapterInsightsState,
        now: Date,
        calendar: Calendar = .current
    ) -> ChapterInsightsSummary {
        let selectedRange = range(for: state, now: now, calendar: calendar)
        let records = state.records.filter { record in
            if let selectedRange, record.day < selectedRange.start || record.day > selectedRange.end {
                return false
            }
            if let track = state.trackFilter, record.trackID != track { return false }
            switch state.source {
            case .all: return true
            case .playlists: return record.playlistID != nil
            case .library: return record.playlistID == nil
            }
        }

        var summary = ChapterInsightsSummary()
        summary.listeningSeconds = records.reduce(0) { $0 + $1.listeningSeconds }
        summary.audioSeconds = records.reduce(0) { $0 + $1.audioSeconds }
        summary.chapters = chapterSummaries(records, threshold: state.completionThreshold)

        for (trackID, chapters) in Dictionary(grouping: summary.chapters, by: { $0.trackID }) {
            let total = chapters.reduce(0) { $0 + ($1.end - $1.start) }
            let covered = chapters.reduce(0) { $0 + ($1.end - $1.start) * $1.coverage }
            summary.episodes.append(ChapterInsightsEpisode(
                id: trackID,
                title: chapters[0].episodeTitle,
                listeningSeconds: chapters.reduce(0) { $0 + $1.listeningSeconds },
                chapters: chapters.count,
                completedChapters: chapters.filter { $0.completed }.count,
                coverage: total > 0 ? covered / total : 0
            ))
        }
        summary.episodes.sort {
            if $0.listeningSeconds != $1.listeningSeconds { return $0.listeningSeconds > $1.listeningSeconds }
            return $0.id.uuidString < $1.id.uuidString
        }

        let playlistRecords = records.filter { $0.playlistID != nil }
        for (playlistID, values) in Dictionary(grouping: playlistRecords, by: { $0.playlistID! }) {
            let chapters = chapterSummaries(values, threshold: state.completionThreshold)
            let latest = values.sorted { $0.day < $1.day }.last
            summary.playlists.append(ChapterInsightsPlaylist(
                id: playlistID,
                name: latest?.playlistName ?? "Chapter Playlist",
                listeningSeconds: values.reduce(0) { $0 + $1.listeningSeconds },
                chapters: chapters.count,
                completedChapters: chapters.filter { $0.completed }.count
            ))
        }
        summary.playlists.sort {
            if $0.listeningSeconds != $1.listeningSeconds { return $0.listeningSeconds > $1.listeningSeconds }
            return $0.id.uuidString < $1.id.uuidString
        }

        var daily: [String: TimeInterval] = [:]
        for record in records {
            daily[record.day, default: 0] += record.listeningSeconds
        }
        if state.period == .today || state.period == .sevenDays || state.period == .thirtyDays {
            let count = state.period == .today ? 1 : (state.period == .sevenDays ? 7 : 30)
            let today = calendar.startOfDay(for: now)
            for offset in 0..<count {
                if let date = calendar.date(byAdding: .day, value: -offset, to: today) {
                    let key = dayKey(date, calendar: calendar)
                    if daily[key] == nil { daily[key] = 0 }
                }
            }
        }
        summary.days = daily.map { ChapterInsightsDay(id: $0.key, listeningSeconds: $0.value) }
            .sorted { $0.id < $1.id }

        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let first = dayKey(weekStart, calendar: calendar)
        let last = dayKey(now, calendar: calendar)
        let weekly = state.records.filter { $0.day >= first && $0.day <= last }
        summary.weeklyListeningSeconds = weekly.reduce(0) { $0 + $1.listeningSeconds }
        summary.weeklyCompletedChapters = chapterSummaries(weekly, threshold: state.completionThreshold)
            .filter { $0.completed }.count
        return summary
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0 sec" }
        let total = Int(min(seconds, 1_000_000_000).rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let rest = total % 60
        if hours > 0 { return "\(hours) hr \(minutes) min" }
        if minutes > 0 { return "\(minutes) min \(rest) sec" }
        return "\(rest) sec"
    }

    public static func csv(_ summary: ChapterInsightsSummary) -> String {
        var lines = ["Episode,Chapter,Start Seconds,End Seconds,Listening Seconds,Coverage Percent,Completed"]
        for chapter in summary.chapters {
            let fields = [
                csvField(chapter.episodeTitle),
                csvField(chapter.title),
                String(format: "%.1f", chapter.start),
                String(format: "%.1f", chapter.end),
                String(format: "%.1f", chapter.listeningSeconds),
                String(format: "%.0f", chapter.coverage * 100),
                chapter.completed ? "Yes" : "No"
            ]
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func csvField(_ value: String) -> String {
        var text = value
        if let first = text.first, "=+-@".contains(first) {
            text = "'" + text
        }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
