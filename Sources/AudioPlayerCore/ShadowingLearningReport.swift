import Foundation

public enum ShadowingPracticeScope: Hashable, Identifiable, Sendable {
    case all
    case speaker(String)
    case episode(String)

    public var id: String {
        switch self {
        case .all: return "all"
        case .speaker(let key): return "speaker:" + key
        case .episode(let key): return "episode:" + key
        }
    }
}

public struct ShadowingLearningTotals: Equatable, Sendable {
    public var attempts = 0
    public var forgotten = 0
    public var difficult = 0
    public var remembered = 0
    public var focused = 0

    public init() {}

    public var difficultyCount: Int { forgotten + difficult }

    public var recallRate: Double? {
        attempts == 0 ? nil : Double(attempts - forgotten) / Double(attempts)
    }

    public var difficultyRate: Double {
        attempts == 0 ? 0 : Double(difficultyCount) / Double(attempts)
    }

    public mutating func add(_ record: ShadowingReviewRecord) {
        attempts += 1
        switch record.rating {
        case .again: forgotten += 1
        case .hard: difficult += 1
        case .good, .easy: remembered += 1
        }
        if record.focused == true { focused += 1 }
    }

    public var recallDescription: String {
        guard let recallRate else { return "—" }
        return "\(Int((recallRate * 100).rounded()))%"
    }
}

public struct ShadowingLearningDay: Identifiable, Equatable, Sendable {
    public var id: Date { date }
    public var date: Date
    public var totals = ShadowingLearningTotals()
}

public struct ShadowingLearningGroup: Identifiable, Equatable, Sendable {
    public var id: String { scope.id }
    public var scope: ShadowingPracticeScope
    public var title: String
    public var totals = ShadowingLearningTotals()
    public var weakCards = 0
}

public struct ShadowingWeakCard: Identifiable, Equatable, Sendable {
    public var id: ShadowingReviewKey { entry.key }
    public var entry: ShadowingReviewEntry
    public var speaker: String
    public var speakerKey: String
    public var episode: String
    public var difficulties: Int
    public var score: Int

    public func matches(_ scope: ShadowingPracticeScope) -> Bool {
        switch scope {
        case .all: return true
        case .speaker(let key): return speakerKey == key
        case .episode(let key): return entry.card.turn.trackID.uuidString == key
        }
    }
}

public struct ShadowingFocusedPlan: Equatable, Sendable {
    public var items: [ShadowingReviewItem] = []
    public var estimatedTime: TimeInterval = 0
    public var unavailable: [ShadowingWeakCard] = []
}

public struct ShadowingLearningReport: Equatable, Sendable {
    public var days: [ShadowingLearningDay] = []
    public var totals = ShadowingLearningTotals()
    public var previous = ShadowingLearningTotals()
    public var uniqueCards = 0
    public var speakers: [ShadowingLearningGroup] = []
    public var episodes: [ShadowingLearningGroup] = []
    public var weakCards: [ShadowingWeakCard] = []
    public var coachingImpact = ShadowingCoachingImpactReport()
    public var coachingPreferences = ShadowingCoachingImpactPreferences()
    public var includeCoachingTranscript = true

    public init() {}

    public var activeDays: Int { days.filter { $0.totals.attempts > 0 }.count }

    public var recallChange: Int? {
        guard let current = totals.recallRate, let old = previous.recallRate else { return nil }
        return Int(((current - old) * 100).rounded())
    }

    public func plan(
        scope: ShadowingPracticeScope,
        limit: Int,
        settings: ShadowingReviewSettings,
        omitted: Set<ShadowingReviewKey> = []
    ) throws -> ShadowingFocusedPlan {
        guard (1...50).contains(limit) else {
            throw SpeakerMapError.invalid("Choose between 1 and 50 cards for focused practice")
        }
        try settings.validate()
        var plan = ShadowingFocusedPlan()
        let budget = Double(settings.sessionMinutes) * 60
        for weak in weakCards where weak.matches(scope) && !omitted.contains(weak.id) {
            if weak.entry.problem != nil {
                plan.unavailable.append(weak)
                continue
            }
            guard plan.items.count < limit else { continue }
            let time = settings.estimatedTime(for: weak.entry.card.turn)
            if !plan.items.isEmpty && plan.estimatedTime + time > budget { continue }
            var item = ShadowingReviewItem(key: weak.id, turn: weak.entry.card.turn, isNew: false)
            item.expectedProgress = ShadowingProgress(weak.entry.card)
            plan.items.append(item)
            plan.estimatedTime += time
        }
        return plan
    }

    public func markdown(calendar: Calendar) -> String {
        guard totals.attempts > 0 || !weakCards.isEmpty || !coachingImpact.cards.isEmpty || (coachingPreferences.showsRevisions && !coachingImpact.visibleDeletedRevisionCards(coachingPreferences).isEmpty) else { return "" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        var lines = [
            "# Speaker Shadowing Learning Report",
            "",
            "Practice attempts: \(totals.attempts)",
            "Different cards: \(uniqueCards)",
            "Active days: \(activeDays) of \(days.count)",
            "Recall: \(totals.recallDescription)",
            "Previous \(days.count) days: \(previous.attempts) attempts, recall \(previous.recallDescription)",
            "",
            "## Daily practice",
            ""
        ]
        for day in days {
            lines.append("- \(formatter.string(from: day.date)): \(day.totals.attempts) attempts, recall \(day.totals.recallDescription)")
        }
        for (heading, groups) in [("Speakers", speakers), ("Episodes", episodes)] {
            lines.append(contentsOf: ["", "## \(heading)", ""])
            if groups.isEmpty { lines.append("No practice recorded") }
            for group in groups {
                lines.append("- \(SpeakerToolText.clean(group.title)): \(group.totals.attempts) attempts, \(group.totals.forgotten) forgotten, \(group.totals.difficult) hard, \(group.weakCards) cards needing practice")
            }
        }
        lines.append(contentsOf: ["", "## Cards needing practice", ""])
        if weakCards.isEmpty { lines.append("No cards need focused practice") }
        for weak in weakCards {
            let turn = weak.entry.card.turn
            let text = turn.text.isEmpty ? "(No transcript)" : SpeakerToolText.clean(turn.text)
            let problem = weak.entry.problem.map { " (Unavailable: \($0))" } ?? ""
            lines.append("- \(SpeakerToolText.clean(weak.speaker)), \(SpeakerToolText.clean(weak.episode)) \(SpeakerMapTime.format(turn.start)): \(text)\(problem)")
        }
        let coaching = coachingImpact.markdown(
            preferences: coachingPreferences,
            calendar: calendar,
            includeTranscript: includeCoachingTranscript
        )
        if !coaching.isEmpty {
            return lines.joined(separator: "\n") + "\n\n" + coaching
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public enum ShadowingLearningAnalyzer {
    public static func report(
        state: SpeakerShadowingState,
        map: SpeakerMapState,
        tracks: [AudioTrack],
        aliases: SpeakerSearchState,
        at date: Date,
        calendar: Calendar,
        dayCount: Int = 7
    ) throws -> ShadowingLearningReport {
        guard [7, 14, 30].contains(dayCount) else {
            throw SpeakerMapError.invalid("Choose a learning report for 7, 14, or 30 days")
        }
        let start = try ShadowingReviewPlanner.day(1 - dayCount, from: date, calendar: calendar)
        let previousStart = try ShadowingReviewPlanner.day(1 - 2 * dayCount, from: date, calendar: calendar)
        var report = ShadowingLearningReport()
        for offset in 0..<dayCount {
            report.days.append(ShadowingLearningDay(
                date: try ShadowingReviewPlanner.day(offset, from: start, calendar: calendar)
            ))
        }
        let dayIndices = Dictionary(uniqueKeysWithValues: report.days.enumerated().map { ($0.element.date, $0.offset) })
        var cards: [ShadowingReviewKey: ShadowingCard] = [:]
        for deck in state.decks {
            for card in deck.cards {
                cards[ShadowingReviewKey(deckID: deck.id, cardID: card.id)] = card
            }
        }
        let turns = Dictionary(map.turns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let episodes = Dictionary(tracks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        var speakers: [ShadowingPracticeScope: ShadowingLearningGroup] = [:]
        var episodeGroups: [ShadowingPracticeScope: ShadowingLearningGroup] = [:]
        var unique = Set<UUID>()
        var difficulties: [ShadowingReviewKey: Int] = [:]
        var forgotten: [ShadowingReviewKey: Int] = [:]

        for record in state.review.history where record.date >= previousStart && record.date <= date {
            if record.date < start {
                report.previous.add(record)
                continue
            }
            guard let index = dayIndices[calendar.startOfDay(for: record.date)] else { continue }
            report.days[index].totals.add(record)
            report.totals.add(record)
            unique.insert(record.key.cardID)
            if record.rating == .again || record.rating == .hard {
                difficulties[record.key, default: 0] += 1
            }
            if record.rating == .again {
                forgotten[record.key, default: 0] += 1
            }
            let turn = record.turn ?? cards[record.key]?.turn ?? turns[record.key.cardID]
            let speaker = turn.map { aliases.canonical($0.speaker) } ?? "Removed card"
            let speakerScope = ShadowingPracticeScope.speaker(turn == nil ? "" : SpeakerToolText.key(speaker))
            let episodeScope = ShadowingPracticeScope.episode(turn?.trackID.uuidString ?? "")
            let episode = turn.map { episodes[$0.trackID] ?? "Missing episode" } ?? "Removed card"
            var speakerGroup = speakers[speakerScope] ?? ShadowingLearningGroup(scope: speakerScope, title: speaker)
            speakerGroup.totals.add(record)
            speakers[speakerScope] = speakerGroup
            var episodeGroup = episodeGroups[episodeScope] ?? ShadowingLearningGroup(scope: episodeScope, title: episode)
            episodeGroup.totals.add(record)
            episodeGroups[episodeScope] = episodeGroup
        }
        report.uniqueCards = unique.count

        var weak: [ShadowingWeakCard] = []
        for entry in ShadowingReviewPlanner.entries(state: state, map: map, tracks: tracks) {
            guard let rating = entry.card.lastRating else { continue }
            let count = difficulties[entry.key] ?? 0
            let score: Int
            switch rating {
            case .again:
                score = 100
            case .hard:
                score = 60
            case .good:
                guard count >= 2, entry.card.streak < 2 else { continue }
                score = 20
            case .easy:
                continue
            }
            let speaker = aliases.canonical(entry.card.turn.speaker)
            weak.append(ShadowingWeakCard(
                entry: entry,
                speaker: speaker,
                speakerKey: SpeakerToolText.key(speaker),
                episode: episodes[entry.card.turn.trackID] ?? "Missing episode",
                difficulties: count,
                score: score + 3 * (forgotten[entry.key] ?? 0) + count
            ))
        }
        weak.sort { lhs, rhs in
            if (lhs.entry.problem == nil) != (rhs.entry.problem == nil) {
                return lhs.entry.problem == nil
            }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.id.id < rhs.id.id
        }
        var seen = Set<UUID>()
        report.weakCards = weak.filter { seen.insert($0.entry.card.id).inserted }
        for item in report.weakCards {
            let speakerScope = ShadowingPracticeScope.speaker(item.speakerKey)
            var speakerGroup = speakers[speakerScope] ?? ShadowingLearningGroup(scope: speakerScope, title: item.speaker)
            speakerGroup.weakCards += 1
            speakers[speakerScope] = speakerGroup
            let episodeScope = ShadowingPracticeScope.episode(item.entry.card.turn.trackID.uuidString)
            var episodeGroup = episodeGroups[episodeScope] ?? ShadowingLearningGroup(scope: episodeScope, title: item.episode)
            episodeGroup.weakCards += 1
            episodeGroups[episodeScope] = episodeGroup
        }
        report.speakers = ordered(Array(speakers.values))
        report.episodes = ordered(Array(episodeGroups.values))
        let preferences = state.review.coachingImpact ?? ShadowingCoachingImpactPreferences()
        try preferences.validate()
        report.coachingPreferences = preferences
        report.includeCoachingTranscript = !state.review.settings.hideTranscript
        report.coachingImpact = try ShadowingCoachingImpactAnalyzer.report(
            state: state,
            map: map,
            tracks: tracks,
            aliases: aliases,
            at: date,
            basis: preferences.basis
        )
        return report
    }

    private static func ordered(_ groups: [ShadowingLearningGroup]) -> [ShadowingLearningGroup] {
        groups.sorted { lhs, rhs in
            if lhs.totals.difficultyCount != rhs.totals.difficultyCount {
                return lhs.totals.difficultyCount > rhs.totals.difficultyCount
            }
            if lhs.weakCards != rhs.weakCards { return lhs.weakCards > rhs.weakCards }
            if lhs.totals.difficultyRate != rhs.totals.difficultyRate {
                return lhs.totals.difficultyRate > rhs.totals.difficultyRate
            }
            return lhs.id < rhs.id
        }
    }
}
