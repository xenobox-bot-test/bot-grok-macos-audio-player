import Foundation

public enum WeeklyStudyError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum WeeklyStudyActivity: String, Codable, CaseIterable, Sendable, Identifiable {
    case listening
    case study

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .listening: return "Listening"
        case .study: return "Study"
        }
    }
}

public struct WeeklyStudyGoal: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var showKey: String?
    public var showName: String
    public var dailyListeningMinutes: Int
    public var dailyStudyMinutes: Int
    public var weeklyListeningMinutes: Int
    public var weeklyStudyMinutes: Int
    public var weeklyEpisodes: Int
    public var weekdays: [Int]
    public var maximumDailyMinutes: Int
    public var paused: Bool
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        showKey: String?,
        showName: String,
        dailyListeningMinutes: Int = 20,
        dailyStudyMinutes: Int = 10,
        weeklyListeningMinutes: Int = 100,
        weeklyStudyMinutes: Int = 50,
        weeklyEpisodes: Int = 2,
        weekdays: [Int] = [2, 3, 4, 5, 6],
        maximumDailyMinutes: Int = 120,
        paused: Bool = false,
        createdAt: Date
    ) {
        self.id = id
        self.showKey = showKey
        self.showName = showName
        self.dailyListeningMinutes = dailyListeningMinutes
        self.dailyStudyMinutes = dailyStudyMinutes
        self.weeklyListeningMinutes = weeklyListeningMinutes
        self.weeklyStudyMinutes = weeklyStudyMinutes
        self.weeklyEpisodes = weeklyEpisodes
        self.weekdays = weekdays
        self.maximumDailyMinutes = maximumDailyMinutes
        self.paused = paused
        self.createdAt = createdAt
    }

    public func matches(showKey candidate: String) -> Bool {
        showKey == nil || showKey == candidate
    }

    public func validate() throws {
        guard !showName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, showName.count <= 300 else {
            throw WeeklyStudyError.invalid("Choose a show for this goal")
        }
        guard (0...1_440).contains(dailyListeningMinutes),
              (0...1_440).contains(dailyStudyMinutes),
              (0...10_080).contains(weeklyListeningMinutes),
              (0...10_080).contains(weeklyStudyMinutes),
              (0...100).contains(weeklyEpisodes),
              (1...1_440).contains(maximumDailyMinutes) else {
            throw WeeklyStudyError.invalid("Enter valid listening, study and episode targets")
        }
        guard dailyListeningMinutes + dailyStudyMinutes > 0 else {
            throw WeeklyStudyError.invalid("Set at least one daily listening or study target")
        }
        guard weeklyListeningMinutes + weeklyStudyMinutes + weeklyEpisodes > 0 else {
            throw WeeklyStudyError.invalid("Set at least one weekly target")
        }
        guard !weekdays.isEmpty, Set(weekdays).count == weekdays.count,
              weekdays.allSatisfy({ (1...7).contains($0) }) else {
            throw WeeklyStudyError.invalid("Choose at least one study day")
        }
        guard dailyListeningMinutes + dailyStudyMinutes <= maximumDailyMinutes else {
            throw WeeklyStudyError.invalid("Daily targets cannot exceed the maximum daily time")
        }
        guard createdAt.timeIntervalSinceReferenceDate.isFinite else {
            throw WeeklyStudyError.invalid("The goal has an invalid creation date")
        }
    }
}

public struct WeeklyStudyEntry: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var date: Date
    public var trackID: UUID?
    public var trackTitle: String
    public var showKey: String
    public var activity: WeeklyStudyActivity
    public var seconds: TimeInterval
    public var completedEpisodes: Int
    public var automatic: Bool
    public var note: String

    public init(id: UUID = UUID(), date: Date, trackID: UUID?, trackTitle: String, showKey: String, activity: WeeklyStudyActivity, seconds: TimeInterval, completedEpisodes: Int = 0, automatic: Bool = false, note: String = "") {
        self.id = id
        self.date = date
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.showKey = showKey
        self.activity = activity
        self.seconds = seconds
        self.completedEpisodes = completedEpisodes
        self.automatic = automatic
        self.note = note
    }
}

public struct WeeklyStudyTotals: Equatable, Sendable {
    public var listeningSeconds: TimeInterval
    public var studySeconds: TimeInterval
    public var completedEpisodes: Int

    public init(listeningSeconds: TimeInterval = 0, studySeconds: TimeInterval = 0, completedEpisodes: Int = 0) {
        self.listeningSeconds = listeningSeconds
        self.studySeconds = studySeconds
        self.completedEpisodes = completedEpisodes
    }

    public mutating func add(_ entry: WeeklyStudyEntry) {
        switch entry.activity {
        case .listening: listeningSeconds += entry.seconds
        case .study: studySeconds += entry.seconds
        }
        completedEpisodes += entry.completedEpisodes
    }
}

public struct WeeklyStudyDay: Equatable, Sendable, Identifiable {
    public var id: Date { date }
    public let date: Date
    public let isStudyDay: Bool
    public let totals: WeeklyStudyTotals
    public let completed: Bool

    public init(date: Date, isStudyDay: Bool, totals: WeeklyStudyTotals, completed: Bool) {
        self.date = date
        self.isStudyDay = isStudyDay
        self.totals = totals
        self.completed = completed
    }
}

public struct WeeklyStudyAllocation: Equatable, Sendable, Identifiable {
    public var id: Date { date }
    public let date: Date
    public var listeningSeconds: TimeInterval
    public var studySeconds: TimeInterval
    public var episodes: Int

    public init(date: Date, listeningSeconds: TimeInterval = 0, studySeconds: TimeInterval = 0, episodes: Int = 0) {
        self.date = date
        self.listeningSeconds = listeningSeconds
        self.studySeconds = studySeconds
        self.episodes = episodes
    }

    public var totalSeconds: TimeInterval {
        listeningSeconds + studySeconds
    }
}

public struct WeeklyStudyCatchUp: Equatable, Sendable {
    public let allocations: [WeeklyStudyAllocation]
    public let unallocatedListeningSeconds: TimeInterval
    public let unallocatedStudySeconds: TimeInterval
    public let unallocatedEpisodes: Int

    public init(allocations: [WeeklyStudyAllocation], unallocatedListeningSeconds: TimeInterval, unallocatedStudySeconds: TimeInterval, unallocatedEpisodes: Int) {
        self.allocations = allocations
        self.unallocatedListeningSeconds = unallocatedListeningSeconds
        self.unallocatedStudySeconds = unallocatedStudySeconds
        self.unallocatedEpisodes = unallocatedEpisodes
    }

    public var fits: Bool {
        unallocatedListeningSeconds < 1 && unallocatedStudySeconds < 1 && unallocatedEpisodes == 0
    }
}

public struct WeeklyStudyProgress: Equatable, Sendable {
    public let today: WeeklyStudyTotals
    public let week: WeeklyStudyTotals
    public let days: [WeeklyStudyDay]
    public let currentStreak: Int
    public let longestStreak: Int
    public let weeklyCompleted: Bool
    public let fraction: Double
    public let catchUp: WeeklyStudyCatchUp

    public init(today: WeeklyStudyTotals, week: WeeklyStudyTotals, days: [WeeklyStudyDay], currentStreak: Int, longestStreak: Int, weeklyCompleted: Bool, fraction: Double, catchUp: WeeklyStudyCatchUp) {
        self.today = today
        self.week = week
        self.days = days
        self.currentStreak = currentStreak
        self.longestStreak = longestStreak
        self.weeklyCompleted = weeklyCompleted
        self.fraction = fraction
        self.catchUp = catchUp
    }
}

public struct WeeklyStudyState: StudyPersistedState {
    public var goals: [WeeklyStudyGoal]
    public var entries: [WeeklyStudyEntry]
    public var selectedGoalID: UUID?
    public var recordPlaybackAutomatically: Bool

    public init() {
        goals = []
        entries = []
        selectedGoalID = nil
        recordPlaybackAutomatically = true
    }

    public static let unknownShowKey = "unknown-show"

    public static func showKey(for track: AudioTrack) -> String {
        ShowIdentity.key(for: track) ?? unknownShowKey
    }

    public static func calendar(_ base: Calendar = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = base.timeZone
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    public static func weekStart(for date: Date, calendar base: Calendar = .current) -> Date {
        let calendar = Self.calendar(base)
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let offset = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -offset, to: day) ?? day
    }

    public func goal(_ id: UUID) -> WeeklyStudyGoal? {
        goals.first { $0.id == id }
    }

    public func validate() throws {
        guard goals.count <= 100 else {
            throw WeeklyStudyError.invalid("You can save up to 100 study goals")
        }
        guard Set(goals.map(\.id)).count == goals.count else {
            throw WeeklyStudyError.invalid("Saved study goals contain duplicates")
        }
        var shows: Set<String> = []
        for goal in goals {
            try goal.validate()
            let key = goal.showKey.map { "show:" + $0 } ?? "all"
            guard shows.insert(key).inserted else {
                throw WeeklyStudyError.invalid("This show already has a study goal. Edit the existing goal instead")
            }
        }
        guard Set(entries.map(\.id)).count == entries.count else {
            throw WeeklyStudyError.invalid("Saved study activity contains duplicates")
        }
        for entry in entries {
            guard entry.date.timeIntervalSinceReferenceDate.isFinite,
                  entry.seconds.isFinite, entry.seconds >= 0,
                  (0...100).contains(entry.completedEpisodes),
                  entry.note.count <= 1_000 else {
                throw WeeklyStudyError.invalid("Saved study activity contains invalid data")
            }
        }
        if let selectedGoalID, goal(selectedGoalID) == nil {
            throw WeeklyStudyError.invalid("The selected study goal no longer exists")
        }
    }

    public mutating func saveGoal(_ goal: WeeklyStudyGoal) throws {
        try goal.validate()
        var next = self
        var value = goal
        value.weekdays.sort()
        if let index = next.goals.firstIndex(where: { $0.id == goal.id }) {
            next.goals[index] = value
        } else {
            next.goals.append(value)
        }
        next.selectedGoalID = value.id
        try next.validate()
        self = next
    }

    public mutating func deleteGoal(_ id: UUID) throws {
        guard goals.contains(where: { $0.id == id }) else {
            throw WeeklyStudyError.invalid("This study goal no longer exists")
        }
        goals.removeAll { $0.id == id }
        let remaining = goals
        entries.removeAll { entry in
            !remaining.contains { $0.matches(showKey: entry.showKey) }
        }
        if selectedGoalID == id {
            selectedGoalID = goals.first?.id
        }
    }

    public mutating func setPaused(_ id: UUID, paused: Bool) throws {
        guard let index = goals.firstIndex(where: { $0.id == id }) else {
            throw WeeklyStudyError.invalid("This study goal no longer exists")
        }
        goals[index].paused = paused
    }

    @discardableResult
    public mutating func recordAutomatic(track: AudioTrack, seconds: TimeInterval, completed: Int = 0, now: Date, calendar base: Calendar = .current) throws -> Bool {
        guard seconds.isFinite, seconds >= 0, completed >= 0, completed <= 100 else {
            throw WeeklyStudyError.invalid("Playback activity contains invalid time")
        }
        guard recordPlaybackAutomatically else { return false }
        let key = Self.showKey(for: track)
        guard goals.contains(where: { !$0.paused && $0.matches(showKey: key) }) else { return false }
        guard seconds > 0 || completed > 0 else { return false }
        let calendar = Self.calendar(base)
        if let index = entries.lastIndex(where: {
            $0.automatic && $0.trackID == track.id && $0.showKey == key && calendar.isDate($0.date, inSameDayAs: now)
        }) {
            entries[index].seconds += seconds
            entries[index].completedEpisodes = min(100, entries[index].completedEpisodes + completed)
            entries[index].date = max(entries[index].date, now)
        } else {
            entries.append(WeeklyStudyEntry(
                date: now,
                trackID: track.id,
                trackTitle: track.title,
                showKey: key,
                activity: .listening,
                seconds: seconds,
                completedEpisodes: completed,
                automatic: true
            ))
        }
        prune(now: now)
        return true
    }

    private mutating func prune(now: Date) {
        let cutoff = now.addingTimeInterval(-730 * 86_400)
        if let first = entries.first, first.date < cutoff {
            entries.removeAll { $0.date < cutoff }
        }
    }

    public mutating func saveManualEntry(_ entry: WeeklyStudyEntry, goalID: UUID, now: Date) throws {
        guard let goal = goal(goalID) else {
            throw WeeklyStudyError.invalid("Choose a study goal before logging activity")
        }
        guard !goal.paused else {
            throw WeeklyStudyError.invalid("Resume this study goal before logging activity")
        }
        guard goal.matches(showKey: entry.showKey) else {
            throw WeeklyStudyError.invalid("This episode belongs to a different show")
        }
        guard entry.seconds.isFinite, entry.seconds > 0, entry.seconds <= 86_400 else {
            throw WeeklyStudyError.invalid("Enter a duration greater than zero and no more than 24 hours")
        }
        guard entry.date.timeIntervalSinceReferenceDate.isFinite, entry.date <= now else {
            throw WeeklyStudyError.invalid("Activity cannot be logged in the future")
        }
        guard (0...1).contains(entry.completedEpisodes),
              entry.activity == .listening || entry.completedEpisodes == 0 else {
            throw WeeklyStudyError.invalid("Only a listening entry can mark an episode as completed")
        }
        guard entry.completedEpisodes == 0 || entry.trackID != nil else {
            throw WeeklyStudyError.invalid("Choose the episode you completed")
        }
        guard entry.note.count <= 1_000 else {
            throw WeeklyStudyError.invalid("Notes can have up to 1,000 characters")
        }
        var value = entry
        value.automatic = false
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            guard !entries[index].automatic else {
                throw WeeklyStudyError.invalid("Automatically recorded playback cannot be edited. Delete it and add a corrected entry")
            }
            entries[index] = value
        } else {
            entries.append(value)
        }
    }

    public mutating func deleteEntry(_ id: UUID) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw WeeklyStudyError.invalid("This activity entry no longer exists")
        }
        entries.remove(at: index)
    }

    public func entries(for goal: WeeklyStudyGoal) -> [WeeklyStudyEntry] {
        entries.filter { goal.matches(showKey: $0.showKey) }
    }

    public static func dayCompleted(_ totals: WeeklyStudyTotals, goal: WeeklyStudyGoal) -> Bool {
        totals.listeningSeconds + 0.001 >= Double(goal.dailyListeningMinutes) * 60
            && totals.studySeconds + 0.001 >= Double(goal.dailyStudyMinutes) * 60
    }

    public func progress(for goal: WeeklyStudyGoal, now: Date, calendar base: Calendar = .current) -> WeeklyStudyProgress {
        let calendar = Self.calendar(base)
        let today = calendar.startOfDay(for: now)
        let start = Self.weekStart(for: now, calendar: calendar)
        var byDay: [Date: WeeklyStudyTotals] = [:]
        for entry in entries where goal.matches(showKey: entry.showKey) && entry.date <= now {
            let day = calendar.startOfDay(for: entry.date)
            var totals = byDay[day] ?? WeeklyStudyTotals()
            totals.add(entry)
            byDay[day] = totals
        }

        var days: [WeeklyStudyDay] = []
        var week = WeeklyStudyTotals()
        for offset in 0..<7 {
            let date = calendar.date(byAdding: .day, value: offset, to: start) ?? start
            let totals = byDay[date] ?? WeeklyStudyTotals()
            week.listeningSeconds += totals.listeningSeconds
            week.studySeconds += totals.studySeconds
            week.completedEpisodes += totals.completedEpisodes
            days.append(WeeklyStudyDay(
                date: date,
                isStudyDay: goal.weekdays.contains(calendar.component(.weekday, from: date)),
                totals: totals,
                completed: Self.dayCompleted(totals, goal: goal)
            ))
        }

        let firstRecorded = byDay.keys.min()
        let created = calendar.startOfDay(for: goal.createdAt)
        var cursor = min(firstRecorded ?? created, created)
        let earliest = calendar.date(byAdding: .day, value: -730, to: today) ?? today
        cursor = max(cursor, earliest)
        var running = 0
        var longest = 0
        while cursor <= today {
            let totals = byDay[cursor] ?? WeeklyStudyTotals()
            let active = goal.weekdays.contains(calendar.component(.weekday, from: cursor))
            if Self.dayCompleted(totals, goal: goal) {
                running += 1
                longest = max(longest, running)
            } else if active && cursor != today {
                running = 0
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }

        var fractions: [Double] = []
        if goal.weeklyListeningMinutes > 0 {
            fractions.append(min(1, week.listeningSeconds / (Double(goal.weeklyListeningMinutes) * 60)))
        }
        if goal.weeklyStudyMinutes > 0 {
            fractions.append(min(1, week.studySeconds / (Double(goal.weeklyStudyMinutes) * 60)))
        }
        if goal.weeklyEpisodes > 0 {
            fractions.append(min(1, Double(week.completedEpisodes) / Double(goal.weeklyEpisodes)))
        }
        let fraction = fractions.isEmpty ? 0 : fractions.reduce(0, +) / Double(fractions.count)
        let completed = !fractions.isEmpty && fractions.allSatisfy { $0 >= 1 }
        let catchUp = Self.catchUp(goal: goal, days: days, week: week, today: today)
        return WeeklyStudyProgress(
            today: byDay[today] ?? WeeklyStudyTotals(),
            week: week,
            days: days,
            currentStreak: running,
            longestStreak: longest,
            weeklyCompleted: completed,
            fraction: fraction,
            catchUp: catchUp
        )
    }

    private static func catchUp(goal: WeeklyStudyGoal, days: [WeeklyStudyDay], week: WeeklyStudyTotals, today: Date) -> WeeklyStudyCatchUp {
        var listening = max(0, Double(goal.weeklyListeningMinutes) * 60 - week.listeningSeconds)
        var study = max(0, Double(goal.weeklyStudyMinutes) * 60 - week.studySeconds)
        var episodes = max(0, goal.weeklyEpisodes - week.completedEpisodes)
        let available = goal.paused ? [] : days.filter { $0.date >= today && $0.isStudyDay }
        var allocations: [WeeklyStudyAllocation] = []

        for (index, day) in available.enumerated() {
            let remainingDays = Double(available.count - index)
            let used = day.totals.listeningSeconds + day.totals.studySeconds
            let capacity = max(0, Double(goal.maximumDailyMinutes) * 60 - used)
            var dayListening = listening / remainingDays
            var dayStudy = study / remainingDays
            let requested = dayListening + dayStudy
            if requested > capacity && requested > 0 {
                let scale = capacity / requested
                dayListening *= scale
                dayStudy *= scale
            }
            let dayEpisodes = Int(ceil(Double(episodes) / remainingDays))
            allocations.append(WeeklyStudyAllocation(
                date: day.date,
                listeningSeconds: dayListening,
                studySeconds: dayStudy,
                episodes: dayEpisodes
            ))
            listening = max(0, listening - dayListening)
            study = max(0, study - dayStudy)
            episodes -= dayEpisodes
        }
        return WeeklyStudyCatchUp(
            allocations: allocations,
            unallocatedListeningSeconds: listening,
            unallocatedStudySeconds: study,
            unallocatedEpisodes: episodes
        )
    }

    public func report(for goal: WeeklyStudyGoal, now: Date, calendar: Calendar = .current) -> String {
        let progress = progress(for: goal, now: now, calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = Self.calendar(calendar)
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        func minutes(_ seconds: TimeInterval) -> String {
            String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), seconds / 60)
        }
        var output = [
            "# Weekly Study Plan: \(goal.showName.components(separatedBy: .newlines).joined(separator: " "))",
            "",
            "Week starting \(formatter.string(from: Self.weekStart(for: now, calendar: calendar)))",
            "",
            "- Listening: \(minutes(progress.week.listeningSeconds)) of \(goal.weeklyListeningMinutes) minutes",
            "- Study: \(minutes(progress.week.studySeconds)) of \(goal.weeklyStudyMinutes) minutes",
            "- Completed episodes: \(progress.week.completedEpisodes) of \(goal.weeklyEpisodes)",
            "- Current streak: \(progress.currentStreak)",
            "- Longest streak: \(progress.longestStreak)",
            "",
            "## Remaining Schedule",
            ""
        ]
        for allocation in progress.catchUp.allocations {
            output.append("- \(formatter.string(from: allocation.date)): \(minutes(allocation.listeningSeconds)) minutes listening, \(minutes(allocation.studySeconds)) minutes study, \(allocation.episodes) episodes")
        }
        if !progress.catchUp.fits {
            output.append("")
            output.append("Does not fit this week: \(minutes(progress.catchUp.unallocatedListeningSeconds)) minutes listening, \(minutes(progress.catchUp.unallocatedStudySeconds)) minutes study, \(progress.catchUp.unallocatedEpisodes) episodes")
        }
        return output.joined(separator: "\n") + "\n"
    }
}
