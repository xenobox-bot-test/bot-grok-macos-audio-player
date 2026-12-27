import Foundation

public struct ShadowingFocusedResult: Codable, Equatable, Sendable {
    public var key: ShadowingReviewKey
    public var rating: ShadowingRating
    public var after: ShadowingProgress?

    public init(key: ShadowingReviewKey, rating: ShadowingRating, after: ShadowingProgress?) {
        self.key = key
        self.rating = rating
        self.after = after
    }
}

public enum ShadowingFocusedOutcome: String, CaseIterable, Identifiable, Sendable {
    case improved
    case difficult
    case unpracticed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .improved: return "Improved"
        case .difficult: return "Still Difficult"
        case .unpracticed: return "Skipped or Not Practiced"
        }
    }
}

public struct ShadowingFocusedCardSummary: Identifiable, Equatable, Sendable {
    public var id: ShadowingReviewKey { key }
    public var key: ShadowingReviewKey
    public var turn: SpeakerTurn
    public var before: ShadowingRating?
    public var ratings: [ShadowingRating]
    public var outcome: ShadowingFocusedOutcome
    public var current: ShadowingCard?
    public var problem: String?
    public var changedSinceSession: Bool
    public var followUpBlocked: String?
    public var coachingNote: ShadowingCoachingNote? = nil

    public var canPracticeAgain: Bool {
        outcome != .improved && problem == nil && followUpBlocked == nil && current != nil
    }

    public var ratingDescription: String {
        let initial = before?.title ?? "Not practiced"
        if ratings.isEmpty { return "Before: \(initial). Not rated in this session." }
        return "Before: \(initial). This session: " + ratings.map { $0.title }.joined(separator: " → ")
    }
}

public struct ShadowingFollowUpPlan: Equatable, Sendable {
    public var items: [ShadowingReviewItem] = []
    public var estimatedTime: TimeInterval = 0
    public var deferred: [ShadowingReviewKey] = []

    public init() {}
}

public struct ShadowingFocusedSummary: Equatable, Sendable {
    public var identifier: String
    public var title: String
    public var baseTitle: String
    public var round: Int
    public var startedAt: Date
    public var endedEarly: Bool
    public var reconstructed: Bool
    public var cards: [ShadowingFocusedCardSummary]
    public var excluded: Set<ShadowingReviewKey>
    public var repetitions: Int

    public func cards(_ outcome: ShadowingFocusedOutcome) -> [ShadowingFocusedCardSummary] {
        cards.filter { $0.outcome == outcome }
    }

    public var attempts: Int { cards.reduce(0) { $0 + $1.ratings.count } }

    public func followUpPlan(settings: ShadowingReviewSettings) throws -> ShadowingFollowUpPlan {
        try settings.validate()
        var effective = settings
        effective.repetitions = repetitions
        try effective.validate()
        let candidates = cards.enumerated().filter { $0.element.canPracticeAgain && !excluded.contains($0.element.id) }
        let ordered = candidates.sorted { lhs, rhs in
            let left = priority(lhs.element)
            let right = priority(rhs.element)
            return left == right ? lhs.offset < rhs.offset : left < right
        }
        var plan = ShadowingFollowUpPlan()
        let budget = Double(effective.sessionMinutes) * 60
        for candidate in ordered {
            guard let card = candidate.element.current else { continue }
            let time = effective.estimatedTime(for: card.turn)
            if plan.items.count >= 50 || (!plan.items.isEmpty && plan.estimatedTime + time > budget) {
                plan.deferred.append(candidate.element.id)
                continue
            }
            var item = ShadowingReviewItem(key: candidate.element.key, turn: card.turn, isNew: false)
            item.expectedProgress = ShadowingProgress(card)
            plan.items.append(item)
            plan.estimatedTime += time
        }
        return plan
    }

    private func priority(_ card: ShadowingFocusedCardSummary) -> Int {
        if card.outcome == .unpracticed { return 2 }
        return card.current?.lastRating == .again ? 0 : 1
    }

    public func markdown(
        tracks: [AudioTrack],
        filter: ShadowingCoachingQuery? = nil,
        includeTranscriptInSearch: Bool = false
    ) -> String {
        var lines = [
            "# Focused Practice Summary",
            "",
            "Practice: \(SpeakerToolText.clean(title))",
            "Round: \(round)",
            "Status: \(endedEarly ? "Finished early" : "Completed")",
            "Rated attempts: \(attempts)"
        ]
        if reconstructed {
            lines.append("This summary was reconstructed from the available review history.")
        }
        var exported = cards
        if let filter, filter.isActive {
            exported = filteredCards(filter, tracks: tracks, includeTranscript: includeTranscriptInSearch)
            lines.append("Filtered cards: \(exported.count) of \(cards.count)")
            if filter.filter != .all {
                lines.append("Coaching filter: \(filter.filter.title)")
            }
            if let focus = filter.focus {
                lines.append("Coaching focus: \(focus.title)")
            }
            let search = SpeakerToolText.clean(filter.text)
            if !search.isEmpty {
                lines.append("Search: \(search)")
            }
        }
        for outcome in ShadowingFocusedOutcome.allCases {
            let group = exported.filter { $0.outcome == outcome }
            lines.append(contentsOf: ["", "## \(outcome.title) (\(group.count))", ""])
            if group.isEmpty { lines.append("None") }
            for card in group {
                let episode = tracks.first(where: { $0.id == card.turn.trackID })?.title ?? "Missing episode"
                let text = card.turn.text.isEmpty ? "(No transcript)" : SpeakerToolText.clean(card.turn.text)
                lines.append("- \(SpeakerToolText.clean(card.turn.speaker)), \(SpeakerToolText.clean(episode)) \(SpeakerMapTime.format(card.turn.start)): \(text)")
                lines.append("  - \(card.ratingDescription)")
                if let coaching = card.coachingNote {
                    lines.append(contentsOf: coaching.markdownLines)
                    if let current = card.current, coaching.turn != current.turn {
                        lines.append("  - Coaching note was written before this speaker turn changed")
                    }
                }
                if let problem = card.problem ?? card.followUpBlocked {
                    lines.append("  - \(SpeakerToolText.clean(problem))")
                } else if card.changedSinceSession {
                    lines.append("  - Card progress changed after this session")
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public extension ShadowingReviewSession {
    var focusedIdentifier: String {
        if let focusedID { return focusedID.uuidString }
        return "legacy-\(startedAt.timeIntervalSinceReferenceDate)"
    }
}

public extension SpeakerShadowingState {
    func focusedResults(for session: ShadowingReviewSession) -> [ShadowingFocusedResult] {
        if let results = session.focusedResults { return results }
        var remaining: [ShadowingReviewKey: Int] = [:]
        for item in session.items.prefix(max(0, session.position)) {
            remaining[item.key, default: 0] += 1
        }
        var results: [ShadowingFocusedResult] = []
        for record in review.history.reversed() where record.focused == true && record.date >= session.startedAt {
            guard results.count < session.reviewed else { break }
            guard let count = remaining[record.key], count > 0 else { continue }
            results.append(ShadowingFocusedResult(key: record.key, rating: record.rating, after: nil))
            remaining[record.key] = count - 1
        }
        return Array(results.reversed())
    }

    func focusedSession(_ identifier: String) -> ShadowingReviewSession? {
        if let session = review.session, session.focusedTitle != nil, session.focusedIdentifier == identifier {
            return session
        }
        return review.focusedArchive?.first { $0.focusedIdentifier == identifier }
    }

    mutating func updateFocusedSession(_ identifier: String, _ body: (inout ShadowingReviewSession) throws -> Void) throws {
        if var session = review.session, session.focusedTitle != nil, session.focusedIdentifier == identifier {
            try body(&session)
            review.session = session
            return
        }
        if var archive = review.focusedArchive, let index = archive.firstIndex(where: { $0.focusedIdentifier == identifier }) {
            try body(&archive[index])
            review.focusedArchive = archive
            return
        }
        throw SpeakerMapError.invalid("This focused practice summary is no longer available")
    }

    mutating func archiveCurrentFocusedSession() {
        guard var previous = review.session, previous.focusedTitle != nil else { return }
        if !previous.isFinished {
            guard previous.position > 0 else { return }
            previous.focusedStoppedAt = previous.position
            previous.position = previous.items.count
        }
        if previous.focusedResults == nil {
            previous.focusedResults = focusedResults(for: previous)
            previous.focusedReconstructed = true
        }
        var archive = review.focusedArchive ?? []
        archive.removeAll { $0.focusedIdentifier == previous.focusedIdentifier }
        archive.insert(previous, at: 0)
        if archive.count > 10 {
            archive = Array(archive.prefix(10))
        }
        review.focusedArchive = archive
    }

    func focusedSummary(
        identifier: String,
        map: SpeakerMapState,
        tracks: [AudioTrack],
        at date: Date
    ) throws -> ShadowingFocusedSummary {
        guard let session = focusedSession(identifier), let title = session.focusedTitle else {
            throw SpeakerMapError.invalid("This focused practice summary is no longer available")
        }
        guard session.isFinished else {
            throw SpeakerMapError.invalid("Finish this focused practice before viewing its summary")
        }
        let results = focusedResults(for: session)
        let grouped = Dictionary(grouping: results, by: { $0.key })
        let postponed = Set(session.focusedPostponed ?? [])
        var seen = Set<ShadowingReviewKey>()
        var cards: [ShadowingFocusedCardSummary] = []
        for item in session.items where seen.insert(item.key).inserted {
            let recorded = grouped[item.key] ?? []
            let ratings = recorded.map { $0.rating }
            let outcome: ShadowingFocusedOutcome
            if let last = ratings.last {
                switch last {
                case .good, .easy: outcome = .improved
                case .again, .hard: outcome = .difficult
                }
            } else {
                outcome = .unpracticed
            }
            let card = reviewCard(item.key)
            var problem: String?
            if let card {
                if review.settings.excludedDeckIDs.contains(item.key.deckID) {
                    problem = "Practice deck is excluded from daily reviews"
                } else if card.suspended {
                    problem = "Card is suspended"
                } else if card.turn != item.turn || !map.turns.contains(item.turn) {
                    problem = "This turn changed or was removed in Speaker Map"
                } else if let track = tracks.first(where: { $0.id == card.turn.trackID }) {
                    if track.duration > 0, card.turn.end > track.duration {
                        problem = "This turn is beyond the end of the episode"
                    }
                } else {
                    problem = "Episode is no longer in the library"
                }
            } else {
                problem = "Card or practice deck was removed"
            }

            let baseline = recorded.last?.after ?? (recorded.isEmpty ? item.expectedProgress : nil)
            let changed: Bool
            if let card, let baseline {
                changed = ShadowingProgress(card) != baseline
            } else if let card, let last = ratings.last {
                changed = card.lastRating != last
            } else {
                changed = false
            }

            var blocked: String?
            if let card, problem == nil, outcome != .improved {
                if card.lastRating == .good || card.lastRating == .easy {
                    blocked = "Remembered in later practice"
                } else if card.lastRating == nil {
                    blocked = "Card progress was reset"
                } else if postponed.contains(item.key), let due = card.dueAt, due > date {
                    blocked = "Postponed until \(due.formatted(date: .abbreviated, time: .shortened))"
                }
            }
            cards.append(ShadowingFocusedCardSummary(
                key: item.key,
                turn: item.turn,
                before: item.expectedProgress?.lastRating,
                ratings: ratings,
                outcome: outcome,
                current: card,
                problem: problem,
                changedSinceSession: changed,
                followUpBlocked: blocked,
                coachingNote: card?.coachingNote
            ))
        }
        let round = session.focusedRound ?? 1
        return ShadowingFocusedSummary(
            identifier: identifier,
            title: title,
            baseTitle: session.focusedBaseTitle ?? title,
            round: round,
            startedAt: session.startedAt,
            endedEarly: session.focusedStoppedAt != nil,
            reconstructed: session.focusedResults == nil || session.focusedReconstructed == true,
            cards: cards,
            excluded: Set(session.focusedFollowUpExcluded ?? []),
            repetitions: session.focusedFollowUpRepetitions ?? review.settings.repetitions
        )
    }
}
