import Foundation

public enum ShadowingCoachingBasis: String, Codable, CaseIterable, Identifiable, Sendable {
    case original
    case latestEdit

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: return "When the note was created"
        case .latestEdit: return "When the note was last edited"
        }
    }
}

public enum ShadowingCoachingOutcome: String, Codable, CaseIterable, Identifiable, Sendable {
    case improved
    case maintained
    case stillDifficult
    case notPracticed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .improved: return "Improved"
        case .maintained: return "Maintained"
        case .stillDifficult: return "Still difficult"
        case .notPracticed: return "Not practiced since note"
        }
    }

    public var priority: Int {
        switch self {
        case .stillDifficult: return 0
        case .notPracticed: return 1
        case .maintained: return 2
        case .improved: return 3
        }
    }
}

public enum ShadowingCoachingImpactFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case needsPractice
    case improved
    case maintained
    case stillDifficult
    case notPracticed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All coached cards"
        case .needsPractice: return "Cards needing practice"
        case .improved: return ShadowingCoachingOutcome.improved.title
        case .maintained: return ShadowingCoachingOutcome.maintained.title
        case .stillDifficult: return ShadowingCoachingOutcome.stillDifficult.title
        case .notPracticed: return ShadowingCoachingOutcome.notPracticed.title
        }
    }

    public func includes(_ outcome: ShadowingCoachingOutcome) -> Bool {
        switch self {
        case .all: return true
        case .needsPractice: return outcome == .stillDifficult || outcome == .notPracticed
        case .improved: return outcome == .improved
        case .maintained: return outcome == .maintained
        case .stillDifficult: return outcome == .stillDifficult
        case .notPracticed: return outcome == .notPracticed
        }
    }

    public func canPractice(_ outcome: ShadowingCoachingOutcome) -> Bool {
        guard includes(outcome) else { return false }
        switch self {
        case .all, .needsPractice:
            return outcome == .stillDifficult || outcome == .notPracticed
        case .maintained, .stillDifficult, .notPracticed:
            return true
        case .improved:
            return false
        }
    }
}

public struct ShadowingCoachingImpactPreferences: Codable, Equatable, Sendable {
    public var basis: ShadowingCoachingBasis = .original
    public var focus: ShadowingCoachingFocus?
    public var filter: ShadowingCoachingImpactFilter = .all
    public var limit = 10
    public var includeRevisions: Bool? = nil
    public var recovery: ShadowingCoachingRecoveryPreferences? = nil

    public var showsRevisions: Bool { includeRevisions ?? true }

    public init() {}

    public func validate() throws {
        guard (1...50).contains(limit) else {
            throw SpeakerMapError.invalid("Choose between 1 and 50 cards for coaching practice")
        }
        try recovery?.validate()
    }
}

public struct ShadowingCoachingContext: Codable, Equatable, Sendable {
    public var hasNote: Bool
    public var identity: UUID?
    public var revision: UUID?
    public var createdAt: Date?
    public var updatedAt: Date?
    public var generation: Int

    public init(note: ShadowingCoachingNote?, generation: Int) {
        hasNote = note != nil
        identity = note?.identity
        revision = note?.revision
        createdAt = note?.createdAt
        updatedAt = note?.updatedAt
        self.generation = generation
    }

    public func follows(_ note: ShadowingCoachingNote, basis: ShadowingCoachingBasis) -> Bool {
        guard hasNote else { return false }
        let sameNote: Bool
        if let noteIdentity = note.identity {
            sameNote = identity == noteIdentity
        } else {
            sameNote = identity == nil && createdAt == note.createdAt
        }
        guard sameNote else { return false }
        switch basis {
        case .original:
            return true
        case .latestEdit:
            if let noteRevision = note.revision {
                return revision == noteRevision
            }
            return revision == nil && updatedAt == note.updatedAt
        }
    }
}

public struct ShadowingCoachingScore: Equatable, Sendable {
    public var attempts = 0
    public var successes = 0
    public var lastRating: ShadowingRating?

    public init() {}

    public mutating func add(_ rating: ShadowingRating) {
        attempts += 1
        if rating == .good || rating == .easy {
            successes += 1
        }
        lastRating = rating
    }

    public mutating func add(_ other: ShadowingCoachingScore) {
        attempts += other.attempts
        successes += other.successes
        if let rating = other.lastRating {
            lastRating = rating
        }
    }

    public var rate: Double? {
        attempts == 0 ? nil : Double(successes) / Double(attempts)
    }

    public var description: String {
        guard let rate else { return "No practice" }
        return "\(Int((rate * 100).rounded()))% (\(successes)/\(attempts))"
    }

    public static func change(before: ShadowingCoachingScore, after: ShadowingCoachingScore) -> Int? {
        guard let old = before.rate, let new = after.rate else { return nil }
        return Int(((new - old) * 100).rounded())
    }

    public static func changeDescription(before: ShadowingCoachingScore, after: ShadowingCoachingScore) -> String {
        guard let change = change(before: before, after: after) else { return "No comparison yet" }
        if change == 0 { return "No change" }
        let unit = abs(change) == 1 ? "percentage point" : "percentage points"
        return "\(change > 0 ? "+" : "")\(change) \(unit)"
    }
}

public struct ShadowingCoachingImpactCard: Identifiable, Equatable, Sendable {
    public var id: ShadowingReviewKey { entry.key }
    public var entry: ShadowingReviewEntry
    public var note: ShadowingCoachingNote
    public var speaker: String
    public var episode: String
    public var boundary: Date
    public var before = ShadowingCoachingScore()
    public var after = ShadowingCoachingScore()
    public var ignoredAttempts = 0
    public var revisions = ShadowingCoachingRevisionComparison()

    public var noteIsOutdated: Bool { note.turn != entry.card.turn }

    public var outcome: ShadowingCoachingOutcome {
        guard let latest = after.lastRating else { return .notPracticed }
        guard latest == .good || latest == .easy else { return .stillDifficult }
        guard let old = before.rate, let new = after.rate else { return .improved }
        if new > old { return .improved }
        if new == old { return .maintained }
        return .stillDifficult
    }

    public var changeDescription: String {
        ShadowingCoachingScore.changeDescription(before: before, after: after)
    }
}

public struct ShadowingCoachingFocusImpact: Identifiable, Equatable, Sendable {
    public var id: ShadowingCoachingFocus { focus }
    public var focus: ShadowingCoachingFocus
    public var cards = 0
    public var improved = 0
    public var maintained = 0
    public var stillDifficult = 0
    public var notPracticed = 0
    public var before = ShadowingCoachingScore()
    public var after = ShadowingCoachingScore()
}

public struct ShadowingCoachingImpactPlan: Equatable, Sendable {
    public var items: [ShadowingReviewItem] = []
    public var cards: [ShadowingCoachingImpactCard] = []
    public var estimatedTime: TimeInterval = 0
    public var unavailable = 0
}

public struct ShadowingCoachingImpactReport: Equatable, Sendable {
    public var basis: ShadowingCoachingBasis = .original
    public var cards: [ShadowingCoachingImpactCard] = []
    public var excludedCards = 0
    public var deletedRevisionCards: [ShadowingDeletedCoachingCard] = []

    public init() {}

    public func visibleDeletedRevisionCards(_ preferences: ShadowingCoachingImpactPreferences) -> [ShadowingDeletedCoachingCard] {
        deletedRevisionCards.filter { card in
            guard let focus = preferences.focus else { return true }
            return (card.entry.card.coachingRevisions ?? []).contains { $0.note.focus == focus }
        }
    }

    public func focusedCards(_ focus: ShadowingCoachingFocus?) -> [ShadowingCoachingImpactCard] {
        guard let focus else { return cards }
        return cards.filter { $0.note.focus == focus }
    }

    public func visibleCards(_ preferences: ShadowingCoachingImpactPreferences) -> [ShadowingCoachingImpactCard] {
        focusedCards(preferences.focus).filter { preferences.filter.includes($0.outcome) }
    }

    public func count(_ outcome: ShadowingCoachingOutcome, focus: ShadowingCoachingFocus? = nil) -> Int {
        focusedCards(focus).filter { $0.outcome == outcome }.count
    }

    public var focuses: [ShadowingCoachingFocusImpact] {
        ShadowingCoachingFocus.allCases.compactMap { focus in
            let matching = focusedCards(focus)
            guard !matching.isEmpty else { return nil }
            var result = ShadowingCoachingFocusImpact(focus: focus)
            for card in matching {
                result.cards += 1
                result.before.add(card.before)
                result.after.add(card.after)
                switch card.outcome {
                case .improved: result.improved += 1
                case .maintained: result.maintained += 1
                case .stillDifficult: result.stillDifficult += 1
                case .notPracticed: result.notPracticed += 1
                }
            }
            return result
        }
    }

    public func plan(
        preferences: ShadowingCoachingImpactPreferences,
        settings: ShadowingReviewSettings,
        omitted: Set<ShadowingReviewKey> = [],
        only: ShadowingReviewKey? = nil
    ) throws -> ShadowingCoachingImpactPlan {
        try preferences.validate()
        try settings.validate()
        var plan = ShadowingCoachingImpactPlan()
        var seen = Set<UUID>()
        let budget = Double(settings.sessionMinutes) * 60
        for card in cards {
            if let only {
                guard card.id == only, card.outcome != .improved else { continue }
            } else {
                guard preferences.focus == nil || card.note.focus == preferences.focus,
                      preferences.filter.canPractice(card.outcome),
                      !omitted.contains(card.id) else { continue }
            }
            if card.entry.problem != nil {
                plan.unavailable += 1
                continue
            }
            guard plan.items.count < preferences.limit, !seen.contains(card.entry.card.id) else { continue }
            let time = settings.estimatedTime(for: card.entry.card.turn)
            if !plan.items.isEmpty && plan.estimatedTime + time > budget { continue }
            var item = ShadowingReviewItem(key: card.id, turn: card.entry.card.turn, isNew: card.entry.isNew)
            item.expectedProgress = ShadowingProgress(card.entry.card)
            plan.items.append(item)
            plan.cards.append(card)
            plan.estimatedTime += time
            seen.insert(card.entry.card.id)
        }
        return plan
    }

    public func markdown(
        preferences: ShadowingCoachingImpactPreferences,
        calendar: Calendar,
        includeTranscript: Bool
    ) -> String {
        let deleted = preferences.showsRevisions ? visibleDeletedRevisionCards(preferences) : []
        guard !cards.isEmpty || excludedCards > 0 || !deleted.isEmpty else { return "" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let scoped = focusedCards(preferences.focus)
        let shown = visibleCards(preferences)
        var lines = [
            "## Coaching Impact",
            "",
            "Compared with: \(basis.title)",
            "Scope: all retained practice history",
            "Focus: \(preferences.focus?.title ?? "All focus areas")",
            "Show: \(preferences.filter.title)",
            "Success: Good or Easy ratings",
            ""
        ]
        let counts = ShadowingCoachingOutcome.allCases.map { outcome in
            "\(outcome.title): \(scoped.filter { $0.outcome == outcome }.count)"
        }
        lines.append(counts.joined(separator: ", "))
        if excludedCards > 0 {
            lines.append("Suspended cards and cards in excluded decks: \(excludedCards)")
        }
        lines.append(contentsOf: ["", "### Success by coaching focus", ""])
        let groups = focuses.filter { preferences.focus == nil || $0.focus == preferences.focus }
        if groups.isEmpty { lines.append("No coached cards") }
        for group in groups {
            lines.append("- \(group.focus.title): \(group.cards) cards, before \(group.before.description), after \(group.after.description), \(ShadowingCoachingScore.changeDescription(before: group.before, after: group.after)); improved \(group.improved), maintained \(group.maintained), still difficult \(group.stillDifficult), not practiced since note \(group.notPracticed)")
        }
        lines.append(contentsOf: ["", "### Coached cards", ""])
        if shown.isEmpty { lines.append("No coached cards match these filters") }
        for card in shown {
            let turn = card.entry.card.turn
            let text = includeTranscript
                ? (turn.text.isEmpty ? "(No transcript)" : SpeakerToolText.clean(turn.text))
                : "Transcript hidden"
            lines.append("- \(SpeakerToolText.clean(card.speaker)), \(SpeakerToolText.clean(card.episode)) \(SpeakerMapTime.format(turn.start)), deck \(SpeakerToolText.clean(card.entry.deckName)): \(text)")
            lines.append("  - \(card.outcome.title). Before: \(card.before.description). After: \(card.after.description). Change: \(card.changeDescription).")
            lines.append("  - Compared from \(formatter.string(from: card.boundary))")
            lines.append(contentsOf: card.note.markdownLines)
            if card.noteIsOutdated {
                lines.append("  - The speaker turn changed after this coaching note was written")
            }
            if preferences.showsRevisions {
                lines.append(contentsOf: card.revisions.markdownLines(formatter: formatter))
            }
            if card.ignoredAttempts > 0 {
                lines.append("  - Ignored \(card.ignoredAttempts) attempts recorded for a different version of this speaker turn")
            }
            if let problem = card.entry.problem {
                lines.append("  - Unavailable: \(SpeakerToolText.clean(problem))")
            }
        }
        if !deleted.isEmpty {
            lines.append(contentsOf: ["", "### Deleted coaching notes", ""])
            for card in deleted {
                let turn = card.entry.card.turn
                let text = includeTranscript
                    ? (turn.text.isEmpty ? "(No transcript)" : SpeakerToolText.clean(turn.text))
                    : "Transcript hidden"
                lines.append("- \(SpeakerToolText.clean(card.speaker)), \(SpeakerToolText.clean(card.episode)) \(SpeakerMapTime.format(turn.start)), deck \(SpeakerToolText.clean(card.entry.deckName)): \(text)")
                lines.append(contentsOf: card.comparison.markdownLines(formatter: formatter))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public enum ShadowingCoachingImpactAnalyzer {
    public static func report(
        state: SpeakerShadowingState,
        map: SpeakerMapState,
        tracks: [AudioTrack],
        aliases: SpeakerSearchState,
        at date: Date,
        basis: ShadowingCoachingBasis = .original
    ) throws -> ShadowingCoachingImpactReport {
        guard date.timeIntervalSinceReferenceDate.isFinite else {
            throw SpeakerMapError.invalid("Could not calculate coaching impact because the current date is invalid")
        }
        var report = ShadowingCoachingImpactReport()
        report.basis = basis
        let episodes = Dictionary(tracks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let generations = Dictionary(state.decks.map { ($0.id, $0.progressGeneration) }, uniquingKeysWith: { first, _ in first })
        var history: [ShadowingReviewKey: [(offset: Int, record: ShadowingReviewRecord)]] = [:]
        for (offset, record) in state.review.history.enumerated() {
            history[record.key, default: []].append((offset, record))
        }
        let entries = ShadowingReviewPlanner.entries(state: state, map: map, tracks: tracks)
        let included = Set(entries.map { $0.key })
        for deck in state.decks {
            for card in deck.cards where card.coachingNote != nil {
                if !included.contains(ShadowingReviewKey(deckID: deck.id, cardID: card.id)) {
                    report.excludedCards += 1
                }
            }
        }
        for entry in entries {
            let hasDeletedHistory = entry.card.coachingNote == nil && !(entry.card.coachingRevisions ?? []).isEmpty
            guard entry.card.coachingNote != nil || hasDeletedHistory else { continue }
            let generation = generations[entry.key.deckID] ?? 0
            var records = history[entry.key] ?? []
            if entry.card.attempts == 0 {
                records = []
            } else if generation > 0 {
                let legacy = records.filter { $0.record.coachingContext == nil }
                let currentCount = records.filter { $0.record.coachingContext?.generation == generation }.count
                let legacyAllowed = max(0, entry.card.attempts - currentCount)
                let allowedLegacy = Set(legacy.suffix(legacyAllowed).map { $0.offset })
                records = records.filter { item in
                    if let context = item.record.coachingContext {
                        return context.generation == generation
                    }
                    return allowedLegacy.contains(item.offset)
                }
            }
            records.sort { lhs, rhs in
                if lhs.record.date != rhs.record.date { return lhs.record.date < rhs.record.date }
                return lhs.offset < rhs.offset
            }
            let comparison = try ShadowingCoachingRevisionAnalyzer.compare(
                card: entry.card,
                records: records.map { $0.record },
                at: date
            )
            guard let note = entry.card.coachingNote else {
                report.deletedRevisionCards.append(ShadowingDeletedCoachingCard(
                    entry: entry,
                    speaker: aliases.canonical(entry.card.turn.speaker),
                    episode: episodes[entry.card.turn.trackID] ?? "Missing episode",
                    comparison: comparison
                ))
                continue
            }
            try note.validate()
            let boundary = basis == .original ? note.createdAt : note.updatedAt
            var impact = ShadowingCoachingImpactCard(
                entry: entry,
                note: note,
                speaker: aliases.canonical(entry.card.turn.speaker),
                episode: episodes[entry.card.turn.trackID] ?? "Missing episode",
                boundary: boundary
            )
            impact.revisions = comparison
            for item in records where item.record.date <= date {
                let record = item.record
                let sameTurn: Bool
                if let turn = record.turn {
                    sameTurn = turn == entry.card.turn
                } else {
                    sameTurn = record.text == entry.card.turn.text
                }
                guard sameTurn else {
                    impact.ignoredAttempts += 1
                    continue
                }
                let follows: Bool
                if let context = record.coachingContext {
                    follows = context.follows(note, basis: basis)
                } else {
                    follows = record.date > boundary
                }
                if follows {
                    impact.after.add(record.rating)
                } else {
                    impact.before.add(record.rating)
                }
            }
            report.cards.append(impact)
        }
        report.cards.sort { lhs, rhs in
            if (lhs.entry.problem == nil) != (rhs.entry.problem == nil) {
                return lhs.entry.problem == nil
            }
            if lhs.outcome.priority != rhs.outcome.priority {
                return lhs.outcome.priority < rhs.outcome.priority
            }
            if lhs.boundary != rhs.boundary { return lhs.boundary < rhs.boundary }
            return lhs.id.id < rhs.id.id
        }
        return report
    }
}
