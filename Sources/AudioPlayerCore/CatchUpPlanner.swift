import Foundation

public enum CatchUpScope: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case unplayedAndInProgress
    case inProgressOnly
    case unplayedOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unplayedAndInProgress: return "Unplayed & In Progress"
        case .inProgressOnly: return "In Progress Only"
        case .unplayedOnly: return "Unplayed Only"
        }
    }

    public func includes(_ status: ListeningStatus) -> Bool {
        switch self {
        case .unplayedAndInProgress:
            return status == .unplayed || status == .inProgress
        case .inProgressOnly:
            return status == .inProgress
        case .unplayedOnly:
            return status == .unplayed
        }
    }
}

public enum CatchUpPriority: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case almostFinishedFirst
    case shortestFirst
    case longestFirst
    case byShow
    case alphabetical

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .almostFinishedFirst: return "Almost Finished First"
        case .shortestFirst: return "Shortest First"
        case .longestFirst: return "Longest First"
        case .byShow: return "By Show"
        case .alphabetical: return "Title A–Z"
        }
    }
}

public struct CatchUpPlannerPreferences: Codable, Equatable, Hashable, Sendable {
    public var dailyMinutes: Int
    public var scope: CatchUpScope
    public var priority: CatchUpPriority
    public var usePlaybackSpeeds: Bool

    public static let standard = CatchUpPlannerPreferences(
        dailyMinutes: CatchUpPlanner.defaultDailyMinutes,
        scope: .unplayedAndInProgress,
        priority: .almostFinishedFirst,
        usePlaybackSpeeds: true
    )

    public init(
        dailyMinutes: Int = CatchUpPlanner.defaultDailyMinutes,
        scope: CatchUpScope = .unplayedAndInProgress,
        priority: CatchUpPriority = .almostFinishedFirst,
        usePlaybackSpeeds: Bool = true
    ) {
        self.dailyMinutes = CatchUpPlanner.clampedDailyMinutes(dailyMinutes)
        self.scope = scope
        self.priority = priority
        self.usePlaybackSpeeds = usePlaybackSpeeds
    }

    private enum CodingKeys: String, CodingKey {
        case dailyMinutes
        case scope
        case priority
        case usePlaybackSpeeds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let minutes = ((try? container.decodeIfPresent(Int.self, forKey: .dailyMinutes)) ?? nil) ?? CatchUpPlanner.defaultDailyMinutes
        let scopeRaw = ((try? container.decodeIfPresent(String.self, forKey: .scope)) ?? nil) ?? ""
        let priorityRaw = ((try? container.decodeIfPresent(String.self, forKey: .priority)) ?? nil) ?? ""
        let speeds = ((try? container.decodeIfPresent(Bool.self, forKey: .usePlaybackSpeeds)) ?? nil) ?? true
        dailyMinutes = CatchUpPlanner.clampedDailyMinutes(minutes)
        scope = CatchUpScope(rawValue: scopeRaw) ?? .unplayedAndInProgress
        priority = CatchUpPriority(rawValue: priorityRaw) ?? .almostFinishedFirst
        usePlaybackSpeeds = speeds
    }
}

public enum CatchUpPlannerError: Error, Equatable, Sendable {
    case invalidDailyMinutes
    case nothingToQueue
    case nothingToCopy
    case noDailyGoalSet

    public var message: String {
        switch self {
        case .invalidDailyMinutes:
            return "Enter daily minutes between \(CatchUpPlanner.minimumDailyMinutes) and \(CatchUpPlanner.maximumDailyMinutes)"
        case .nothingToQueue:
            return "There are no scheduled episodes to add to Up Next"
        case .nothingToCopy:
            return "There are no episodes in this catch-up plan to copy"
        case .noDailyGoalSet:
            return "Set a daily listening goal in Statistics first"
        }
    }
}

public struct CatchUpEpisodeInput: Equatable, Hashable, Sendable {
    public var trackID: UUID
    public var title: String
    public var showKey: String
    public var showName: String
    public var rawDuration: TimeInterval
    public var resumePosition: TimeInterval
    public var playbackRate: Float
    public var status: ListeningStatus

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        rawDuration: TimeInterval,
        resumePosition: TimeInterval = 0,
        playbackRate: Float = 1.0,
        status: ListeningStatus = .unplayed
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.rawDuration = rawDuration
        self.resumePosition = resumePosition
        self.playbackRate = playbackRate
        self.status = status
    }
}

public struct CatchUpEpisode: Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID { trackID }
    public var trackID: UUID
    public var title: String
    public var showKey: String
    public var showName: String
    public var rawDuration: TimeInterval
    public var rawRemainingSeconds: TimeInterval
    public var effectiveRemainingSeconds: TimeInterval
    public var playbackRate: Float
    public var status: ListeningStatus
    public var progressFraction: Double

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        rawDuration: TimeInterval,
        rawRemainingSeconds: TimeInterval,
        effectiveRemainingSeconds: TimeInterval,
        playbackRate: Float,
        status: ListeningStatus,
        progressFraction: Double
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.rawDuration = rawDuration
        self.rawRemainingSeconds = rawRemainingSeconds
        self.effectiveRemainingSeconds = effectiveRemainingSeconds
        self.playbackRate = playbackRate
        self.status = status
        self.progressFraction = progressFraction
    }
}

public struct CatchUpShowBacklog: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { showKey }
    public var showKey: String
    public var showName: String
    public var unplayedCount: Int
    public var inProgressCount: Int
    public var totalRemainingSeconds: TimeInterval
    public var effectiveRemainingSeconds: TimeInterval
    public var estimatedDays: Int

    public var totalEpisodeCount: Int {
        unplayedCount + inProgressCount
    }

    public init(
        showKey: String,
        showName: String,
        unplayedCount: Int,
        inProgressCount: Int,
        totalRemainingSeconds: TimeInterval,
        effectiveRemainingSeconds: TimeInterval,
        estimatedDays: Int
    ) {
        self.showKey = showKey
        self.showName = showName
        self.unplayedCount = unplayedCount
        self.inProgressCount = inProgressCount
        self.totalRemainingSeconds = totalRemainingSeconds
        self.effectiveRemainingSeconds = effectiveRemainingSeconds
        self.estimatedDays = estimatedDays
    }
}

public struct CatchUpDaySlice: Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var trackID: UUID
    public var title: String
    public var showName: String
    public var allocatedSeconds: TimeInterval
    public var totalEffectiveSeconds: TimeInterval
    public var partNumber: Int
    public var totalParts: Int
    public var status: ListeningStatus
    public var progressFraction: Double

    public var isSplit: Bool {
        totalParts > 1
    }

    public init(
        id: String,
        trackID: UUID,
        title: String,
        showName: String,
        allocatedSeconds: TimeInterval,
        totalEffectiveSeconds: TimeInterval,
        partNumber: Int,
        totalParts: Int,
        status: ListeningStatus,
        progressFraction: Double
    ) {
        self.id = id
        self.trackID = trackID
        self.title = title
        self.showName = showName
        self.allocatedSeconds = allocatedSeconds
        self.totalEffectiveSeconds = totalEffectiveSeconds
        self.partNumber = partNumber
        self.totalParts = totalParts
        self.status = status
        self.progressFraction = progressFraction
    }
}

public struct CatchUpDayPlan: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { dayKey }
    public var dayNumber: Int
    public var dayKey: String
    public var date: Date
    public var slices: [CatchUpDaySlice]
    public var scheduledSeconds: TimeInterval

    public var episodeIDs: [UUID] {
        var seen = Set<UUID>()
        return slices.compactMap { slice in
            seen.insert(slice.trackID).inserted ? slice.trackID : nil
        }
    }

    public init(
        dayNumber: Int,
        dayKey: String,
        date: Date,
        slices: [CatchUpDaySlice],
        scheduledSeconds: TimeInterval
    ) {
        self.dayNumber = dayNumber
        self.dayKey = dayKey
        self.date = date
        self.slices = slices
        self.scheduledSeconds = scheduledSeconds
    }
}

public struct CatchUpPlan: Equatable, Hashable, Sendable {
    public var episodes: [CatchUpEpisode]
    public var shows: [CatchUpShowBacklog]
    public var days: [CatchUpDayPlan]
    public var totalRawRemainingSeconds: TimeInterval
    public var totalEffectiveRemainingSeconds: TimeInterval
    public var unplayedCount: Int
    public var inProgressCount: Int
    public var dailyMinutes: Int
    public var estimatedDays: Int
    public var projectedFinishDate: Date?

    public var isEmpty: Bool {
        episodes.isEmpty
    }

    public init(
        episodes: [CatchUpEpisode],
        shows: [CatchUpShowBacklog],
        days: [CatchUpDayPlan],
        totalRawRemainingSeconds: TimeInterval,
        totalEffectiveRemainingSeconds: TimeInterval,
        unplayedCount: Int,
        inProgressCount: Int,
        dailyMinutes: Int,
        estimatedDays: Int,
        projectedFinishDate: Date?
    ) {
        self.episodes = episodes
        self.shows = shows
        self.days = days
        self.totalRawRemainingSeconds = totalRawRemainingSeconds
        self.totalEffectiveRemainingSeconds = totalEffectiveRemainingSeconds
        self.unplayedCount = unplayedCount
        self.inProgressCount = inProgressCount
        self.dailyMinutes = dailyMinutes
        self.estimatedDays = estimatedDays
        self.projectedFinishDate = projectedFinishDate
    }
}

public enum CatchUpPlanner {
    public static let minimumDailyMinutes = 5
    public static let maximumDailyMinutes = 600
    public static let defaultDailyMinutes = 45
    public static let dailyMinutePresets = [30, 45, 60, 90]
    public static let ungroupedShowKey = "__ungrouped__"
    public static let ungroupedShowName = "Single Episodes"

    public static func clampedDailyMinutes(_ minutes: Int) -> Int {
        min(max(minutes, minimumDailyMinutes), maximumDailyMinutes)
    }

    public static func parseDailyMinutes(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.allSatisfy(\.isNumber), let value = Int(trimmed) else {
            return nil
        }
        guard value >= minimumDailyMinutes, value <= maximumDailyMinutes else {
            return nil
        }
        return value
    }

    public static func showKeyAndName(for track: AudioTrack) -> (key: String, name: String) {
        if let key = ShowIdentity.key(for: track), let name = ShowIdentity.name(for: track) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return (key, trimmed)
            }
        }
        return (ungroupedShowKey, ungroupedShowName)
    }

    public static func buildPlan(
        inputs: [CatchUpEpisodeInput],
        preferences: CatchUpPlannerPreferences = .standard,
        selectedShowKey: String? = nil,
        startDate: Date = Date(),
        calendar: Calendar = .current
    ) -> CatchUpPlan {
        let dailyMinutes = clampedDailyMinutes(preferences.dailyMinutes)
        let dailySeconds = TimeInterval(dailyMinutes * 60)

        let eligibleEpisodes: [CatchUpEpisode] = inputs.compactMap { input in
            guard preferences.scope.includes(input.status) else { return nil }
            guard input.rawDuration.isFinite, input.rawDuration > 0 else { return nil }
            let clampedResume: TimeInterval
            if input.status == .inProgress, input.resumePosition.isFinite, input.resumePosition > 0 {
                clampedResume = min(input.resumePosition, input.rawDuration)
            } else {
                clampedResume = 0
            }
            let rawRemaining = max(0, input.rawDuration - clampedResume)
            guard rawRemaining > 0 else { return nil }
            let safeRate = PlaybackRate(input.playbackRate).value
            let effectiveRemaining = preferences.usePlaybackSpeeds
                ? rawRemaining / Double(safeRate)
                : rawRemaining
            let progress = min(max(clampedResume / input.rawDuration, 0), 1)
            return CatchUpEpisode(
                trackID: input.trackID,
                title: input.title,
                showKey: input.showKey,
                showName: input.showName,
                rawDuration: input.rawDuration,
                rawRemainingSeconds: rawRemaining,
                effectiveRemainingSeconds: effectiveRemaining,
                playbackRate: safeRate,
                status: input.status,
                progressFraction: progress
            )
        }

        var showBuckets: [String: (name: String, unplayed: Int, inProgress: Int, raw: TimeInterval, effective: TimeInterval)] = [:]
        for episode in eligibleEpisodes {
            var bucket = showBuckets[episode.showKey] ?? (episode.showName, 0, 0, 0, 0)
            if episode.status == .inProgress {
                bucket.inProgress += 1
            } else {
                bucket.unplayed += 1
            }
            bucket.raw += episode.rawRemainingSeconds
            bucket.effective += episode.effectiveRemainingSeconds
            showBuckets[episode.showKey] = bucket
        }

        let shows: [CatchUpShowBacklog] = showBuckets.map { key, bucket in
            let daysForShow = max(1, Int(ceil(bucket.effective / dailySeconds)))
            return CatchUpShowBacklog(
                showKey: key,
                showName: bucket.name,
                unplayedCount: bucket.unplayed,
                inProgressCount: bucket.inProgress,
                totalRemainingSeconds: bucket.raw,
                effectiveRemainingSeconds: bucket.effective,
                estimatedDays: daysForShow
            )
        }.sorted { lhs, rhs in
            if lhs.effectiveRemainingSeconds != rhs.effectiveRemainingSeconds {
                return lhs.effectiveRemainingSeconds > rhs.effectiveRemainingSeconds
            }
            return lhs.showName.localizedCaseInsensitiveCompare(rhs.showName) == .orderedAscending
        }

        let filteredEpisodes: [CatchUpEpisode]
        if let selectedShowKey, !selectedShowKey.isEmpty {
            filteredEpisodes = eligibleEpisodes.filter { $0.showKey == selectedShowKey }
        } else {
            filteredEpisodes = eligibleEpisodes
        }

        let orderedEpisodes = sortedEpisodes(filteredEpisodes, priority: preferences.priority)
        let days = scheduleDays(
            episodes: orderedEpisodes,
            dailySeconds: dailySeconds,
            startDate: startDate,
            calendar: calendar
        )

        let totalRaw = orderedEpisodes.reduce(0) { $0 + $1.rawRemainingSeconds }
        let totalEffective = orderedEpisodes.reduce(0) { $0 + $1.effectiveRemainingSeconds }
        let unplayedCount = orderedEpisodes.filter { $0.status == .unplayed }.count
        let inProgressCount = orderedEpisodes.filter { $0.status == .inProgress }.count

        return CatchUpPlan(
            episodes: orderedEpisodes,
            shows: shows,
            days: days,
            totalRawRemainingSeconds: totalRaw,
            totalEffectiveRemainingSeconds: totalEffective,
            unplayedCount: unplayedCount,
            inProgressCount: inProgressCount,
            dailyMinutes: dailyMinutes,
            estimatedDays: days.count,
            projectedFinishDate: days.last?.date
        )
    }

    private static func sortedEpisodes(_ episodes: [CatchUpEpisode], priority: CatchUpPriority) -> [CatchUpEpisode] {
        episodes.sorted { lhs, rhs in
            switch priority {
            case .almostFinishedFirst:
                let lhsInProgress = lhs.status == .inProgress
                let rhsInProgress = rhs.status == .inProgress
                if lhsInProgress != rhsInProgress {
                    return lhsInProgress
                }
                if lhs.effectiveRemainingSeconds != rhs.effectiveRemainingSeconds {
                    return lhs.effectiveRemainingSeconds < rhs.effectiveRemainingSeconds
                }
            case .shortestFirst:
                if lhs.effectiveRemainingSeconds != rhs.effectiveRemainingSeconds {
                    return lhs.effectiveRemainingSeconds < rhs.effectiveRemainingSeconds
                }
            case .longestFirst:
                if lhs.effectiveRemainingSeconds != rhs.effectiveRemainingSeconds {
                    return lhs.effectiveRemainingSeconds > rhs.effectiveRemainingSeconds
                }
            case .byShow:
                let showOrder = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
                if showOrder != .orderedSame {
                    return showOrder == .orderedAscending
                }
            case .alphabetical:
                break
            }
            let titleOrder = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            return lhs.trackID.uuidString < rhs.trackID.uuidString
        }
    }

    private static func scheduleDays(
        episodes: [CatchUpEpisode],
        dailySeconds: TimeInterval,
        startDate: Date,
        calendar: Calendar
    ) -> [CatchUpDayPlan] {
        guard !episodes.isEmpty, dailySeconds > 0 else { return [] }
        let baseDay = calendar.startOfDay(for: startDate)
        var daySlices: [[CatchUpDaySlice]] = []
        var dayTotals: [TimeInterval] = []

        func ensureDay(_ index: Int) {
            while daySlices.count <= index {
                daySlices.append([])
                dayTotals.append(0)
            }
        }

        var currentDayIndex = 0
        ensureDay(0)

        for episode in episodes {
            let duration = episode.effectiveRemainingSeconds
            guard duration > 0 else { continue }

            let remainingCapacity = dailySeconds - dayTotals[currentDayIndex]
            if duration <= remainingCapacity + 0.001 {
                let slice = CatchUpDaySlice(
                    id: "\(currentDayIndex)-\(episode.trackID.uuidString)-1",
                    trackID: episode.trackID,
                    title: episode.title,
                    showName: episode.showName,
                    allocatedSeconds: duration,
                    totalEffectiveSeconds: duration,
                    partNumber: 1,
                    totalParts: 1,
                    status: episode.status,
                    progressFraction: episode.progressFraction
                )
                daySlices[currentDayIndex].append(slice)
                dayTotals[currentDayIndex] += duration
            } else if duration <= dailySeconds + 0.001 {
                if !daySlices[currentDayIndex].isEmpty {
                    currentDayIndex += 1
                    ensureDay(currentDayIndex)
                }
                let slice = CatchUpDaySlice(
                    id: "\(currentDayIndex)-\(episode.trackID.uuidString)-1",
                    trackID: episode.trackID,
                    title: episode.title,
                    showName: episode.showName,
                    allocatedSeconds: duration,
                    totalEffectiveSeconds: duration,
                    partNumber: 1,
                    totalParts: 1,
                    status: episode.status,
                    progressFraction: episode.progressFraction
                )
                daySlices[currentDayIndex].append(slice)
                dayTotals[currentDayIndex] += duration
            } else {
                if remainingCapacity < 60 && !daySlices[currentDayIndex].isEmpty {
                    currentDayIndex += 1
                    ensureDay(currentDayIndex)
                }
                var pending = duration
                var allocatedSegments: [(dayIndex: Int, seconds: TimeInterval)] = []
                while pending > 0.001 {
                    ensureDay(currentDayIndex)
                    let available = dailySeconds - dayTotals[currentDayIndex]
                    if available < 1 {
                        currentDayIndex += 1
                        continue
                    }
                    let take = min(pending, available)
                    allocatedSegments.append((currentDayIndex, take))
                    dayTotals[currentDayIndex] += take
                    pending -= take
                    if pending > 0.001 {
                        currentDayIndex += 1
                    }
                }
                let totalParts = allocatedSegments.count
                for (offset, segment) in allocatedSegments.enumerated() {
                    let partNumber = offset + 1
                    let slice = CatchUpDaySlice(
                        id: "\(segment.dayIndex)-\(episode.trackID.uuidString)-\(partNumber)",
                        trackID: episode.trackID,
                        title: episode.title,
                        showName: episode.showName,
                        allocatedSeconds: segment.seconds,
                        totalEffectiveSeconds: duration,
                        partNumber: partNumber,
                        totalParts: totalParts,
                        status: episode.status,
                        progressFraction: episode.progressFraction
                    )
                    daySlices[segment.dayIndex].append(slice)
                }
            }
        }

        return daySlices.enumerated().compactMap { index, slices in
            guard !slices.isEmpty else { return nil }
            let date = calendar.date(byAdding: .day, value: index, to: baseDay) ?? baseDay
            let dayKey = ListeningStatisticsLog.dayKey(for: date, calendar: calendar)
            return CatchUpDayPlan(
                dayNumber: index + 1,
                dayKey: dayKey,
                date: date,
                slices: slices,
                scheduledSeconds: dayTotals[index]
            )
        }
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0 min" }
        let totalMinutes = max(1, Int(round(seconds / 60)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 {
            return "\(hours) hr \(minutes) min"
        }
        if hours > 0 {
            return "\(hours) hr"
        }
        return "\(minutes) min"
    }

    public static func dayTitle(for day: CatchUpDayPlan, startDate: Date, calendar: Calendar = .current) -> String {
        let todayKey = ListeningStatisticsLog.dayKey(for: startDate, calendar: calendar)
        if day.dayKey == todayKey {
            return "Day \(day.dayNumber) — Today"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: startDate)),
           ListeningStatisticsLog.dayKey(for: tomorrow, calendar: calendar) == day.dayKey {
            return "Day \(day.dayNumber) — Tomorrow"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MMM d"
        return "Day \(day.dayNumber) — \(formatter.string(from: day.date))"
    }

    public static func formattedDate(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }

    public static func exportText(
        for plan: CatchUpPlan,
        selectedShowName: String? = nil,
        startDate: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        guard !plan.isEmpty else { return "" }
        let heading = selectedShowName.map { "Catch-Up Plan: \($0)" } ?? "Catch-Up Plan: All Shows"
        var lines: [String] = [heading]
        let episodeWord = plan.episodes.count == 1 ? "episode" : "episodes"
        let dayWord = plan.estimatedDays == 1 ? "day" : "days"
        let finishPart = plan.projectedFinishDate.map { " (finish by \(formattedDate($0, calendar: calendar)))" } ?? ""
        lines.append("\(plan.episodes.count) \(episodeWord) · \(formatDuration(plan.totalEffectiveRemainingSeconds)) left · \(plan.dailyMinutes) min/day · \(plan.estimatedDays) \(dayWord)\(finishPart)")
        for day in plan.days {
            lines.append("")
            lines.append("\(dayTitle(for: day, startDate: startDate, calendar: calendar)) (\(formatDuration(day.scheduledSeconds)))")
            for slice in day.slices {
                let partSuffix = slice.isSplit ? " [Part \(slice.partNumber)/\(slice.totalParts)]" : ""
                lines.append("- \(slice.title) (\(slice.showName)) — \(formatDuration(slice.allocatedSeconds))\(partSuffix)")
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension LibrarySnapshot {
    private enum CatchUpPlannerCodingKeys: String, CodingKey {
        case catchUpPlannerPreferences
    }

    static func decodeCatchUpPlannerPreferences(from decoder: Decoder) -> CatchUpPlannerPreferences {
        guard let container = try? decoder.container(keyedBy: CatchUpPlannerCodingKeys.self),
              let value = try? container.decodeIfPresent(CatchUpPlannerPreferences.self, forKey: .catchUpPlannerPreferences) else {
            return .standard
        }
        return value
    }
}
