import Foundation

public struct ReviewMonth: Codable, Hashable, Comparable, Identifiable, Sendable {
    public let year: Int
    public let month: Int
    public var id: String { String(format: "%04d-%02d", year, month) }

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let day = PodcastActionDay(date, calendar: calendar)
        self.init(year: day.year, month: day.month)
    }

    public init(_ day: PodcastActionDay) {
        self.init(year: day.year, month: day.month)
    }

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    public var start: PodcastActionDay { PodcastActionDay(year: year, month: month, day: 1) }

    public var dayCount: Int {
        guard isValid else { return 0 }
        let calendar = Self.utc
        return calendar.range(of: .day, in: .month, for: start.date(calendar: calendar))?.count ?? 0
    }

    public var end: PodcastActionDay {
        PodcastActionDay(year: year, month: month, day: max(1, dayCount))
    }

    public var isValid: Bool {
        (1900...9999).contains(year) && (1...12).contains(month)
    }

    public var title: String {
        let names = ["January", "February", "March", "April", "May", "June",
                     "July", "August", "September", "October", "November", "December"]
        guard (1...12).contains(month) else { return id }
        return "\(names[month - 1]) \(year)"
    }

    public func offset(by months: Int) -> ReviewMonth {
        let total = year * 12 + (month - 1) + months
        let newYear = Int(floor(Double(total) / 12.0))
        return ReviewMonth(year: newYear, month: total - newYear * 12 + 1)
    }

    public func contains(_ day: PodcastActionDay) -> Bool {
        day.year == year && day.month == month
    }

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        contains(PodcastActionDay(date, calendar: calendar))
    }

    public func overlaps(_ week: ReviewWeek) -> Bool {
        week.start <= end && week.end >= start
    }

    public var weeks: [ReviewWeek] {
        guard isValid else { return [] }
        var result: [ReviewWeek] = []
        var week = ReviewWeek(start.date(calendar: Self.utc), calendar: Self.utc)
        while week.start <= end {
            result.append(week)
            week = week.offset(by: 1)
        }
        return result
    }

    public static func < (lhs: ReviewMonth, rhs: ReviewMonth) -> Bool {
        lhs.year == rhs.year ? lhs.month < rhs.month : lhs.year < rhs.year
    }
}

public struct MonthlyEpisodeReflection: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(week.id)-\(reflection.id.uuidString)" }
    public var week: ReviewWeek
    public var reflection: WeeklyEpisodeReflection
}

public struct MonthlyEpisode: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var source: PodcastGlossarySource
    public var completed: Int = 0
    public var carriedOver: Int = 0
    public var reflections: [MonthlyEpisodeReflection] = []

    public var averageImpact: Double? {
        guard !reflections.isEmpty else { return nil }
        let total = reflections.reduce(0) { $0 + $1.reflection.impact }
        return Double(total) / Double(reflections.count)
    }

    public var blockedCount: Int {
        reflections.filter { $0.reflection.outcome == .blocked }.count
    }
}

public struct MonthlyWeekSummary: Codable, Equatable, Sendable, Identifiable {
    public var id: String { week.id }
    public var week: ReviewWeek
    public var completed: Int
    public var goal: Int
    public var weeklyCompleted: Int
    public var hasReview: Bool
    public var finalized: Bool
    public var crossesBoundary: Bool
    public var wins: String
    public var challenges: String
    public var nextFocus: String
    public var reflectionCount: Int
}

public struct MonthlyPattern: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var occurrences: Int
    public var weeks: [ReviewWeek]
    public var examples: [String]
    public var sources: [PodcastGlossarySource]

    public var isRecurring: Bool { occurrences > 1 }
}

public struct MonthlyFocus: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var notes: String
    public var source: PodcastGlossarySource?
    public var linkedActionID: UUID?

    public init(
        id: UUID = UUID(),
        title: String = "",
        notes: String = "",
        source: PodcastGlossarySource? = nil,
        linkedActionID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.source = source
        self.linkedActionID = linkedActionID
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 300 else {
            throw WeeklyReviewError.invalid("Enter a focus item of 1 to 300 characters")
        }
        guard notes.count <= 5_000 else {
            throw WeeklyReviewError.invalid("Keep focus notes within 5,000 characters")
        }
        try source?.validate()
    }
}

public struct MonthlyIncomingPlan: Codable, Equatable, Sendable {
    public var target: Int?
    public var focus: [MonthlyFocus] = []

    public init() {}
}

public struct MonthlyReviewSnapshot: Codable, Equatable, Sendable {
    public var completed: [WeeklyReviewEntry] = []
    public var carriedOver: [WeeklyReviewEntry] = []
    public var weeks: [MonthlyWeekSummary] = []
    public var episodes: [MonthlyEpisode] = []
    public var blockers: [MonthlyPattern] = []
    public var themes: [MonthlyPattern] = []
    public var dailyCompletions: [Int] = []
    public var incoming = MonthlyIncomingPlan()

    public init() {}

    public var total: Int { completed.count + carriedOver.count }

    public var completionRate: Double {
        total == 0 ? 0 : Double(completed.count) / Double(total)
    }

    public var activeDays: Int { dailyCompletions.filter { $0 > 0 }.count }

    public var averageImpact: Double? {
        var count = 0
        var sum = 0
        for episode in episodes {
            for value in episode.reflections {
                count += 1
                sum += value.reflection.impact
            }
        }
        return count == 0 ? nil : Double(sum) / Double(count)
    }

    public var reviewedWeeks: Int { weeks.filter(\.hasReview).count }

    private struct Document {
        var text: String
        var week: ReviewWeek
        var source: PodcastGlossarySource?
        var phrase: Bool
        var tags: [String]
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "that", "this", "was", "were", "are", "have", "has", "had",
        "but", "not", "you", "your", "from", "they", "them", "their", "there", "then", "than",
        "when", "what", "which", "while", "will", "would", "could", "should", "about", "into",
        "after", "before", "because", "been", "being", "did", "does", "doing", "just", "more",
        "most", "some", "such", "very", "too", "also", "can", "our", "out", "all", "any", "how",
        "who", "why", "its", "it's", "i'm", "don't", "didn't", "can't", "couldn't", "wasn't",
        "one", "two", "get", "got", "let", "make", "made", "much", "many", "again", "still",
        "each", "every", "other", "over", "only", "same", "now", "here", "she", "his", "her",
        "him", "our", "ours", "myself", "really", "want", "wanted", "tried", "try",
        "그리고", "하지만", "그래서", "이번", "다음", "정말", "조금"
    ]

    private static func fragments(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: "\n\r;"))
            .map { PodcastGlossaryText.clean($0) }
            .filter { !$0.isEmpty }
    }

    private static func words(_ text: String) -> [String] {
        let folded = PodcastGlossaryText.key(text)
        return folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { word in
            guard !stopWords.contains(word), !word.allSatisfy({ $0.isNumber }) else { return false }
            let ascii = word.unicodeScalars.allSatisfy { $0.isASCII }
            return word.count >= (ascii ? 3 : 2)
        }
    }

    private static func patterns(_ documents: [Document]) -> [MonthlyPattern] {
        var result: [String: MonthlyPattern] = [:]
        var phraseKeys: Set<String> = []

        func add(_ key: String, label: String, document: Document) {
            if result[key] == nil {
                result[key] = MonthlyPattern(id: key, label: label, occurrences: 0, weeks: [], examples: [], sources: [])
            }
            guard var value = result[key] else { return }
            value.occurrences += 1
            if !value.weeks.contains(document.week) {
                value.weeks.append(document.week)
                value.weeks.sort()
            }
            let example = PodcastGlossaryText.clean(document.text)
            if !example.isEmpty && value.examples.count < 3 && !value.examples.contains(example) {
                value.examples.append(example)
            }
            if let source = document.source,
               !value.sources.contains(where: { $0.trackID == source.trackID && $0.timestamp == source.timestamp }) {
                value.sources.append(source)
            }
            result[key] = value
        }

        var phraseCounts: [String: Int] = [:]
        for document in documents where document.phrase {
            let key = PodcastGlossaryText.key(document.text)
            phraseCounts[key, default: 0] += 1
        }

        for document in documents {
            var seen: Set<String> = []
            func record(_ key: String, _ label: String) {
                if seen.insert(key).inserted {
                    add(key, label: label, document: document)
                }
            }
            for tag in document.tags {
                let cleaned = PodcastGlossaryText.clean(tag)
                if !cleaned.isEmpty {
                    record("tag:" + PodcastGlossaryText.key(cleaned), cleaned)
                }
            }
            let phrase = PodcastGlossaryText.key(document.text)
            if document.phrase && !phrase.isEmpty && (phraseCounts[phrase, default: 0] > 1 || words(document.text).count <= 1) {
                phraseKeys.insert(phrase)
                record("phrase:" + phrase, PodcastGlossaryText.clean(document.text))
            }
            for word in words(document.text) {
                record("word:" + word, word)
            }
        }

        let repeatedPhrases = result.values.filter { $0.id.hasPrefix("phrase:") && $0.occurrences > 1 }
        let filtered = result.values.filter { pattern in
            if pattern.id.hasPrefix("tag:") { return true }
            if pattern.id.hasPrefix("phrase:") {
                return phraseKeys.contains(String(pattern.id.dropFirst("phrase:".count)))
            }
            guard pattern.occurrences > 1 else { return false }
            let covered = repeatedPhrases.contains { phrase in
                phrase.occurrences == pattern.occurrences &&
                    phrase.examples == pattern.examples &&
                    words(phrase.label).contains(pattern.label)
            }
            return !covered
        }

        var output = Array(filtered)
        for document in documents where document.phrase && document.text.count > 0 {
            let key = "phrase:" + PodcastGlossaryText.key(document.text)
            let documentWords = Set(words(document.text))
            let represented = output.contains { pattern in
                pattern.id == key ||
                    (pattern.id.hasPrefix("word:") && documentWords.contains(pattern.label))
            }
            if !represented {
                output.append(MonthlyPattern(
                    id: key,
                    label: document.text,
                    occurrences: 1,
                    weeks: [document.week],
                    examples: [document.text],
                    sources: document.source.map { [$0] } ?? []
                ))
            }
        }
        if output.isEmpty {
            for document in documents where document.phrase {
                let key = "phrase:" + PodcastGlossaryText.key(document.text)
                if !output.contains(where: { $0.id == key }) {
                    if let existing = result[key] {
                        output.append(existing)
                    } else {
                        output.append(MonthlyPattern(
                            id: key,
                            label: document.text,
                            occurrences: 1,
                            weeks: [document.week],
                            examples: [document.text],
                            sources: document.source.map { [$0] } ?? []
                        ))
                    }
                }
            }
        }
        output.sort { a, b in
            if a.occurrences != b.occurrences { return a.occurrences > b.occurrences }
            if a.weeks.count != b.weeks.count { return a.weeks.count > b.weeks.count }
            return a.id < b.id
        }
        return Array(output.prefix(20))
    }

    public static func make(
        month: ReviewMonth,
        actions: [PodcastActionItem],
        weekly: WeeklyReviewState,
        incoming: MonthlyIncomingPlan = MonthlyIncomingPlan(),
        calendar: Calendar = .current
    ) -> MonthlyReviewSnapshot {
        var result = MonthlyReviewSnapshot()
        result.incoming = incoming
        guard month.isValid else { return result }
        result.dailyCompletions = Array(repeating: 0, count: month.dayCount)

        var weeklyByID: [ReviewWeek: WeeklyActionReview] = [:]
        for review in weekly.reviews { weeklyByID[review.week] = review }

        var completedIDs: Set<UUID> = []
        func appendCompleted(_ entry: WeeklyReviewEntry) {
            guard let date = entry.completedAt else { return }
            let day = PodcastActionDay(date, calendar: calendar)
            guard month.contains(day), completedIDs.insert(entry.id).inserted else { return }
            result.completed.append(entry)
            if day.day >= 1 && day.day <= result.dailyCompletions.count {
                result.dailyCompletions[day.day - 1] += 1
            }
        }

        let monthWeeks = month.weeks
        for week in monthWeeks {
            if let frozen = weeklyByID[week]?.snapshot {
                for entry in frozen.completed { appendCompleted(entry) }
            }
        }
        func includesLiveCompletion(_ item: PodcastActionItem, week: ReviewWeek) -> Bool {
            guard item.status == .completed, let date = item.completedAt else { return false }
            guard let weeklyReview = weeklyByID[week], weeklyReview.snapshot != nil else { return true }
            guard let finalizedAt = weeklyReview.finalizedAt else { return false }
            return date >= finalizedAt
        }

        for item in actions where item.status == .completed {
            guard let date = item.completedAt, month.contains(date, calendar: calendar) else { continue }
            let week = ReviewWeek(date, calendar: calendar)
            if includesLiveCompletion(item, week: week) {
                appendCompleted(WeeklyReviewEntry(item, completed: true))
            }
        }

        func wasOpenAtMonthEnd(_ item: PodcastActionItem) -> Bool {
            let created = PodcastActionDay(item.createdAt, calendar: calendar)
            guard created <= month.end else { return false }
            switch item.status {
            case .todo, .inProgress:
                return true
            case .completed:
                if let date = item.completedAt {
                    return PodcastActionDay(date, calendar: calendar) > month.end
                }
                return false
            case .dismissed:
                return PodcastActionDay(item.updatedAt, calendar: calendar) > month.end
            }
        }

        let lastWeek = monthWeeks.last
        if let lastWeek, lastWeek.end == month.end,
           let lastReview = weeklyByID[lastWeek], let frozen = lastReview.snapshot {
            result.carriedOver = frozen.carriedOver.filter { !completedIDs.contains($0.id) }
            if let finalizedAt = lastReview.finalizedAt,
               PodcastActionDay(finalizedAt, calendar: calendar) <= month.end {
                let current = Dictionary(actions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                result.carriedOver.removeAll { entry in
                    guard let item = current[entry.id] else { return false }
                    return !wasOpenAtMonthEnd(item)
                }
                var included = Set(result.carriedOver.map(\.id))
                for item in actions where !completedIDs.contains(item.id) && !included.contains(item.id) {
                    if wasOpenAtMonthEnd(item) {
                        result.carriedOver.append(WeeklyReviewEntry(item, completed: false))
                        included.insert(item.id)
                    }
                }
            }
        } else {
            for item in actions where !completedIDs.contains(item.id) {
                if wasOpenAtMonthEnd(item) {
                    result.carriedOver.append(WeeklyReviewEntry(item, completed: false))
                }
            }
        }

        result.completed.sort { a, b in
            let first = a.completedAt ?? .distantPast
            let second = b.completedAt ?? .distantPast
            return first == second ? a.id.uuidString < b.id.uuidString : first < second
        }
        result.carriedOver.sort { a, b in
            if a.priority != b.priority { return a.priority.rank < b.priority.rank }
            if a.due != b.due {
                guard let first = a.due else { return false }
                guard b.due != nil else { return true }
                return first < (b.due ?? first)
            }
            return a.id.uuidString < b.id.uuidString
        }

        var blockerDocuments: [Document] = []
        var themeDocuments: [Document] = []
        var episodeIndex: [UUID: Int] = [:]

        func index(for source: PodcastGlossarySource) -> Int {
            if let existing = episodeIndex[source.trackID] { return existing }
            let next = result.episodes.count
            episodeIndex[source.trackID] = next
            result.episodes.append(MonthlyEpisode(id: source.trackID, source: source))
            return next
        }

        for entry in result.completed {
            let i = index(for: entry.source)
            result.episodes[i].completed += 1
        }
        for entry in result.carriedOver {
            let i = index(for: entry.source)
            result.episodes[i].carriedOver += 1
        }

        for week in monthWeeks {
            let saved = weeklyByID[week] ?? WeeklyActionReview(week: week)
            let hasReview = !saved.wins.isEmpty || !saved.challenges.isEmpty || !saved.nextFocus.isEmpty ||
                !saved.reflections.isEmpty || saved.isFinalized
            let completed = result.completed.filter { entry in
                guard let date = entry.completedAt else { return false }
                return week.contains(PodcastActionDay(date, calendar: calendar))
            }.count
            var weeklyIDs = Set(saved.snapshot?.completed.map(\.id) ?? [])
            for item in actions where includesLiveCompletion(item, week: week) {
                guard let date = item.completedAt else { continue }
                if week.contains(PodcastActionDay(date, calendar: calendar)) {
                    weeklyIDs.insert(item.id)
                }
            }
            let weeklyCompleted = weeklyIDs.count
            result.weeks.append(MonthlyWeekSummary(
                week: week,
                completed: completed,
                goal: saved.goal,
                weeklyCompleted: weeklyCompleted,
                hasReview: hasReview,
                finalized: saved.isFinalized,
                crossesBoundary: !month.contains(week.start) || !month.contains(week.end),
                wins: saved.wins,
                challenges: saved.challenges,
                nextFocus: saved.nextFocus,
                reflectionCount: saved.reflections.count
            ))

            for text in fragments(saved.challenges) {
                blockerDocuments.append(Document(text: text, week: week, source: nil, phrase: true, tags: []))
            }
            for text in fragments(saved.wins) + fragments(saved.nextFocus) {
                themeDocuments.append(Document(text: text, week: week, source: nil, phrase: false, tags: []))
            }
            for reflection in saved.reflections {
                let i = index(for: reflection.source)
                let previousBest = result.episodes[i].reflections.map { $0.reflection.impact }.max()
                if previousBest == nil || reflection.impact > (previousBest ?? 0) {
                    result.episodes[i].source = reflection.source
                }
                result.episodes[i].reflections.append(MonthlyEpisodeReflection(week: week, reflection: reflection))
                let document = Document(
                    text: reflection.reflection,
                    week: week,
                    source: reflection.source,
                    phrase: reflection.outcome == .blocked,
                    tags: []
                )
                if reflection.outcome == .blocked || reflection.outcome == .partial {
                    blockerDocuments.append(document)
                }
                themeDocuments.append(Document(
                    text: reflection.reflection + " " + reflection.nextStep,
                    week: week,
                    source: reflection.source,
                    phrase: false,
                    tags: []
                ))
            }
        }

        let actionByID = Dictionary(actions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for entry in result.completed + result.carriedOver {
            guard let item = actionByID[entry.id], !item.tags.isEmpty else { continue }
            let date = entry.completedAt ?? item.createdAt
            var week = ReviewWeek(date, calendar: calendar)
            if !month.overlaps(week) {
                week = monthWeeks.first ?? week
            }
            themeDocuments.append(Document(text: "", week: week, source: entry.source, phrase: false, tags: item.tags))
        }

        result.episodes.sort { a, b in
            let first = a.averageImpact ?? 0
            let second = b.averageImpact ?? 0
            if first != second { return first > second }
            if a.completed != b.completed { return a.completed > b.completed }
            let order = a.source.episodeTitle.localizedCaseInsensitiveCompare(b.source.episodeTitle)
            return order == .orderedSame ? a.id.uuidString < b.id.uuidString : order == .orderedAscending
        }
        result.blockers = patterns(blockerDocuments)
        result.themes = patterns(themeDocuments)
        return result
    }
}

public struct MonthlyActionReview: Codable, Equatable, Sendable, Identifiable {
    public let month: ReviewMonth
    public var id: String { month.id }
    public var reflection = ""
    public var lessons = ""
    public var nextTarget = 10
    public var focus: [MonthlyFocus] = []
    public var achievedFocus: [UUID] = []
    public var finalizedAt: Date?
    public var snapshot: MonthlyReviewSnapshot?

    public init(month: ReviewMonth) {
        self.month = month
    }

    public var isFinalized: Bool { finalizedAt != nil }

    public var plan: MonthlyIncomingPlan {
        var value = MonthlyIncomingPlan()
        value.target = nextTarget
        value.focus = focus
        return value
    }

    public func validate() throws {
        guard month.isValid else {
            throw WeeklyReviewError.invalid("The review month is invalid")
        }
        guard reflection.count <= 5_000, lessons.count <= 5_000 else {
            throw WeeklyReviewError.invalid("Keep each monthly note within 5,000 characters")
        }
        guard (1...1_000).contains(nextTarget) else {
            throw WeeklyReviewError.invalid("Choose a monthly goal from 1 to 1,000 actions")
        }
        guard focus.count <= 20, Set(focus.map(\.id)).count == focus.count else {
            throw WeeklyReviewError.invalid("Use up to 20 different focus items for next month")
        }
        for item in focus { try item.validate() }
        guard achievedFocus.count <= 1_000, Set(achievedFocus).count == achievedFocus.count else {
            throw WeeklyReviewError.invalid("The monthly focus progress is invalid")
        }
        guard (finalizedAt == nil) == (snapshot == nil) else {
            throw WeeklyReviewError.invalid("The finalized monthly review does not match its saved snapshot")
        }
        if let finalizedAt, !finalizedAt.timeIntervalSince1970.isFinite {
            throw WeeklyReviewError.invalid("The monthly review contains an invalid date")
        }
        if let snapshot {
            let entries = snapshot.completed + snapshot.carriedOver
            guard entries.count <= 20_000, Set(entries.map(\.id)).count == entries.count,
                  snapshot.dailyCompletions.count == month.dayCount,
                  snapshot.dailyCompletions.allSatisfy({ $0 >= 0 }),
                  Set(snapshot.episodes.map(\.id)).count == snapshot.episodes.count,
                  Set(snapshot.weeks.map(\.id)).count == snapshot.weeks.count,
                  Set(snapshot.blockers.map(\.id)).count == snapshot.blockers.count,
                  Set(snapshot.themes.map(\.id)).count == snapshot.themes.count,
                  Set(snapshot.incoming.focus.map(\.id)).count == snapshot.incoming.focus.count else {
                throw WeeklyReviewError.invalid("The saved monthly snapshot is invalid")
            }
            for entry in entries {
                try entry.source.validate()
                if let date = entry.completedAt, !date.timeIntervalSince1970.isFinite {
                    throw WeeklyReviewError.invalid("The saved monthly snapshot contains an invalid date")
                }
            }
            for episode in snapshot.episodes {
                try episode.source.validate()
                guard Set(episode.reflections.map(\.id)).count == episode.reflections.count else {
                    throw WeeklyReviewError.invalid("The saved monthly snapshot contains duplicate reflections")
                }
                for reflection in episode.reflections {
                    try reflection.reflection.validate()
                }
            }
            for pattern in snapshot.blockers + snapshot.themes {
                for source in pattern.sources { try source.validate() }
            }
            for item in snapshot.incoming.focus { try item.validate() }
        }
    }
}

public struct MonthlyReviewTrend: Identifiable, Equatable, Sendable {
    public var id: String { month.id }
    public let month: ReviewMonth
    public let completed: Int
    public let carriedOver: Int
    public let completionRate: Double
    public let averageImpact: Double?
    public let activeDays: Int
    public let target: Int?
    public let finalized: Bool
}

public struct MonthlyReviewState: StudyPersistedState {
    public var reviews: [MonthlyActionReview] = []

    public init() {}

    public func validate() throws {
        guard reviews.count <= 2_000, Set(reviews.map(\.month)).count == reviews.count else {
            throw WeeklyReviewError.invalid("The saved monthly reviews are invalid or contain too many months")
        }
        for review in reviews { try review.validate() }
    }

    public func review(for month: ReviewMonth) -> MonthlyActionReview {
        reviews.first(where: { $0.month == month }) ?? MonthlyActionReview(month: month)
    }

    public mutating func put(_ review: MonthlyActionReview) throws {
        try review.validate()
        if let index = reviews.firstIndex(where: { $0.month == review.month }) {
            reviews[index] = review
        } else {
            reviews.append(review)
        }
        reviews.sort { $0.month > $1.month }
    }

    public func incomingPlan(for month: ReviewMonth) -> MonthlyIncomingPlan {
        let previous = month.offset(by: -1)
        return reviews.first(where: { $0.month == previous })?.plan ?? MonthlyIncomingPlan()
    }

    public func liveSnapshot(
        for month: ReviewMonth,
        actions: [PodcastActionItem],
        weekly: WeeklyReviewState,
        calendar: Calendar = .current
    ) -> MonthlyReviewSnapshot {
        MonthlyReviewSnapshot.make(
            month: month,
            actions: actions,
            weekly: weekly,
            incoming: incomingPlan(for: month),
            calendar: calendar
        )
    }

    public func snapshot(
        for month: ReviewMonth,
        actions: [PodcastActionItem],
        weekly: WeeklyReviewState,
        calendar: Calendar = .current
    ) -> MonthlyReviewSnapshot {
        review(for: month).snapshot ?? liveSnapshot(for: month, actions: actions, weekly: weekly, calendar: calendar)
    }

    public func trend(
        endingAt month: ReviewMonth,
        count: Int = 6,
        actions: [PodcastActionItem],
        weekly: WeeklyReviewState,
        calendar: Calendar = .current
    ) -> [MonthlyReviewTrend] {
        guard count > 0 else { return [] }
        return (0..<count).reversed().compactMap { offset -> MonthlyReviewTrend? in
            let current = month.offset(by: -offset)
            guard current.isValid else { return nil }
            let saved = review(for: current)
            let data = snapshot(for: current, actions: actions, weekly: weekly, calendar: calendar)
            return MonthlyReviewTrend(
                month: current,
                completed: data.completed.count,
                carriedOver: data.carriedOver.count,
                completionRate: data.completionRate,
                averageImpact: data.averageImpact,
                activeDays: data.activeDays,
                target: data.incoming.target,
                finalized: saved.isFinalized
            )
        }
    }

    public func markdown(
        for month: ReviewMonth,
        actions: [PodcastActionItem],
        weekly: WeeklyReviewState,
        calendar: Calendar = .current
    ) -> String {
        func single(_ value: String) -> String {
            PodcastGlossaryText.markdown(value.components(separatedBy: .newlines).joined(separator: " "))
        }
        func signed(_ value: Int) -> String {
            value > 0 ? "+\(value)" : "\(value)"
        }
        func sourceText(_ source: PodcastGlossarySource) -> String {
            "\(single(source.episodeTitle)) at \(PodcastGlossaryText.timestamp(source.timestamp))"
        }

        let saved = review(for: month)
        let data = snapshot(for: month, actions: actions, weekly: weekly, calendar: calendar)
        let previousMonth = month.offset(by: -1)
        var lines = [
            "# Monthly Action Review: \(month.title)",
            "",
            "Status: \(saved.isFinalized ? "Finalized" : "Draft")",
            "",
            "- Completed: \(data.completed.count)",
            "- Carried over: \(data.carriedOver.count)",
            "- Completion rate: \(Int((data.completionRate * 100).rounded()))%",
            "- Active days: \(data.activeDays)",
            "- Weeks reviewed: \(data.reviewedWeeks) of \(data.weeks.count)"
        ]
        if let average = data.averageImpact {
            lines.append("- Average impact: \(String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), average))/5")
        }
        if let target = data.incoming.target {
            lines.append("- Monthly goal: \(data.completed.count) of \(target) actions")
        }
        lines.append("")

        if previousMonth.isValid {
            let previous = snapshot(for: previousMonth, actions: actions, weekly: weekly, calendar: calendar)
            lines += [
                "## Compared with \(previousMonth.title)",
                "",
                "- Completed: \(signed(data.completed.count - previous.completed.count))",
                "- Carried over: \(signed(data.carriedOver.count - previous.carriedOver.count))",
                "- Completion rate: \(signed(Int((data.completionRate * 100).rounded()) - Int((previous.completionRate * 100).rounded()))) percentage points",
                ""
            ]
        }

        for (title, value) in [("Monthly Reflection", saved.reflection), ("Lessons Learned", saved.lessons)] where !value.isEmpty {
            lines += ["## \(title)", "", single(value), ""]
        }

        if !data.incoming.focus.isEmpty {
            lines += ["## Focus for This Month", ""]
            for focus in data.incoming.focus {
                let linkedDone = focus.linkedActionID.map { id in
                    actions.contains { $0.id == id && $0.status == .completed }
                } ?? false
                let done = saved.achievedFocus.contains(focus.id) || linkedDone
                var line = "- [\(done ? "x" : " ")] \(single(focus.title))"
                if let source = focus.source { line += " (\(sourceText(source)))" }
                lines.append(line)
            }
            lines.append("")
        }

        lines += ["## Weekly Reviews", ""]
        for week in data.weeks {
            var line = "- \(week.week.title): \(week.completed) completed in this month"
            if week.hasReview {
                line += week.finalized ? "; finalized weekly review" : "; weekly review in progress"
            }
            lines.append(line)
            if !week.wins.isEmpty { lines.append("  - Wins: \(single(week.wins))") }
            if !week.challenges.isEmpty { lines.append("  - Challenges: \(single(week.challenges))") }
            if !week.nextFocus.isEmpty { lines.append("  - Next focus: \(single(week.nextFocus))") }
        }
        lines.append("")

        lines += ["## Episodes by Impact", ""]
        if data.episodes.isEmpty { lines.append("No episodes recorded for this month.") }
        for episode in data.episodes {
            lines += ["### \(single(episode.source.episodeTitle))", ""]
            var detail = "\(episode.completed) completed, \(episode.carriedOver) carried over"
            if let impact = episode.averageImpact {
                detail += "; average impact \(String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), impact))/5"
            }
            lines += [detail, ""]
            for entry in data.completed + data.carriedOver where entry.source.trackID == episode.id {
                let check = entry.completedAt == nil ? " " : "x"
                lines.append("- [\(check)] **\(single(entry.title))** at \(PodcastGlossaryText.timestamp(entry.source.timestamp))")
                if !entry.completionNote.isEmpty {
                    lines.append("  - Result: \(single(entry.completionNote))")
                }
            }
            for value in episode.reflections {
                let reflection = value.reflection
                lines.append("")
                lines.append("\(value.week.start.text): \(reflection.outcome.rawValue), impact \(reflection.impact)/5, at \(PodcastGlossaryText.timestamp(reflection.source.timestamp))")
                lines.append("")
                lines.append(single(reflection.reflection))
                if !reflection.nextStep.isEmpty {
                    lines.append("")
                    lines.append("Next step: \(single(reflection.nextStep))")
                }
            }
            lines.append("")
        }

        for (title, values) in [("Blockers", data.blockers), ("Themes", data.themes)] {
            lines += ["## \(title)", ""]
            if values.isEmpty { lines.append("None recorded.") }
            for value in values {
                lines.append("- **\(single(value.label))**: \(value.occurrences) \(value.occurrences == 1 ? "mention" : "mentions") across \(value.weeks.count) \(value.weeks.count == 1 ? "week" : "weeks")")
                for example in value.examples where PodcastGlossaryText.key(example) != PodcastGlossaryText.key(value.label) {
                    lines.append("  - \(single(example))")
                }
            }
            lines.append("")
        }

        lines += [
            "## Plan for \(month.offset(by: 1).title)",
            "",
            "Completion goal: \(saved.nextTarget) actions",
            ""
        ]
        for focus in saved.focus {
            var line = "- **\(single(focus.title))**"
            if let source = focus.source { line += " (\(sourceText(source)))" }
            lines.append(line)
            if !focus.notes.isEmpty { lines.append("  - \(single(focus.notes))") }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension PodcastActionState {
    public mutating func scheduleMonthlyCarryOver(
        _ ids: Set<UUID>,
        from month: ReviewMonth,
        now: Date,
        calendar: Calendar = .current
    ) throws {
        guard !ids.isEmpty else {
            throw WeeklyReviewError.invalid("Select at least one carried-over action")
        }
        let today = PodcastActionDay(now, calendar: calendar)
        let due = max(month.offset(by: 1).start, today)
        guard month.isValid, due.isValid else {
            throw WeeklyReviewError.invalid("Choose a valid due date")
        }
        for id in ids {
            let i = try index(of: id)
            guard items[i].status.isOpen else {
                throw WeeklyReviewError.invalid("Only actions that are still open can be carried forward")
            }
        }
        for i in items.indices where ids.contains(items[i].id) {
            items[i].due = due
            items[i].repeatAnchor = items[i].repeats == .monthly ? due.day : nil
            items[i].updatedAt = now
        }
    }
}
