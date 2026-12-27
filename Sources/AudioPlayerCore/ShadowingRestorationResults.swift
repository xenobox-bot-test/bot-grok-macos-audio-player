import Foundation

public enum ShadowingRestorationOutcome: String, Codable, CaseIterable, Identifiable, Sendable {
    case declined
    case unchanged
    case difficultWithoutBaseline
    case waiting
    case improved
    case successfulWithoutBaseline
    case outdated

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .declined: return "Worse after restoring"
        case .unchanged: return "No improvement after restoring"
        case .difficultWithoutBaseline: return "Still difficult after restoring"
        case .waiting: return "Needs more practice"
        case .improved: return "Improved after restoring"
        case .successfulWithoutBaseline: return "Successful without a baseline"
        case .outdated: return "Speaker turn changed"
        }
    }

    public var isIneffective: Bool {
        self == .declined || self == .unchanged || self == .difficultWithoutBaseline
    }

    public var priority: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

public enum ShadowingRestorationFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case current
    case ineffective
    case improved
    case waiting
    case kept
    case historical

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .current: return "Current restored notes"
        case .ineffective: return "Restorations that did not help"
        case .improved: return "Successful restorations"
        case .waiting: return "Needs more practice"
        case .kept: return "Kept by me"
        case .historical: return "Earlier restorations"
        }
    }
}

public struct ShadowingRestorationDecision: Codable, Equatable, Sendable {
    public var id: String
    public var attempts: Int
    public var successes: Int

    public init(id: String, attempts: Int, successes: Int) {
        self.id = id
        self.attempts = attempts
        self.successes = successes
    }
}

public struct ShadowingRestorationPreferences: Codable, Equatable, Sendable {
    public var filter: ShadowingRestorationFilter = .current
    public var focus: ShadowingCoachingFocus? = nil
    public var minimumAttempts = 2
    public var decisions: [ShadowingRestorationDecision] = []

    public init() {}

    public func validate() throws {
        guard (1...20).contains(minimumAttempts) else {
            throw SpeakerMapError.invalid("Choose between 1 and 20 attempts after restoring a coaching note")
        }
        guard decisions.count <= 5000,
              Set(decisions.map { $0.id }).count == decisions.count,
              decisions.allSatisfy({ !$0.id.isEmpty && $0.attempts >= 0 && $0.successes >= 0 && $0.successes <= $0.attempts }) else {
            throw SpeakerMapError.invalid("The saved decisions for restored coaching notes are invalid")
        }
    }
}

public struct ShadowingRestorationResult: Identifiable, Equatable, Sendable {
    public var id: String
    public var entry: ShadowingReviewEntry
    public var speaker: String
    public var episode: String
    public var restored: ShadowingCoachingVersionResult
    public var before: ShadowingCoachingScore
    public var beforeTitle: String
    public var outcome: ShadowingRestorationOutcome
    public var alternatives: [ShadowingCoachingVersionResult]
    public var kept = false

    public var key: ShadowingReviewKey { entry.key }
    public var isCurrent: Bool { restored.isCurrent }
    public var canReplace: Bool {
        isCurrent && outcome.isIneffective && !alternatives.isEmpty && entry.problem == nil
    }

    public var changeDescription: String {
        ShadowingCoachingScore.changeDescription(before: before, after: restored.score)
    }

    public func alternative(_ revisionID: UUID?) -> ShadowingCoachingVersionResult? {
        if let revisionID {
            return alternatives.first { $0.revision?.id == revisionID }
        }
        return alternatives.first
    }
}

public struct ShadowingRestorationReplacement: Identifiable, Equatable, Sendable {
    public var id: String { result.id }
    public var result: ShadowingRestorationResult
    public var revision: ShadowingCoachingRevision

    public init(result: ShadowingRestorationResult, revision: ShadowingCoachingRevision) {
        self.result = result
        self.revision = revision
    }
}

public struct ShadowingRestorationReport: Equatable, Sendable {
    public var results: [ShadowingRestorationResult] = []

    public init() {}

    public var current: [ShadowingRestorationResult] {
        results.filter { $0.isCurrent }
    }

    public func visible(
        preferences: ShadowingRestorationPreferences,
        search: String = "",
        includeTranscript: Bool = false
    ) -> [ShadowingRestorationResult] {
        let tokens = search.split(whereSeparator: { $0.isWhitespace }).map { SpeakerMapTime.key(String($0)) }
        return results.filter { result in
            switch preferences.filter {
            case .current:
                guard result.isCurrent else { return false }
            case .ineffective:
                guard result.isCurrent, result.outcome.isIneffective, !result.kept else { return false }
            case .improved:
                guard result.isCurrent,
                      result.outcome == .improved || result.outcome == .successfulWithoutBaseline else { return false }
            case .waiting:
                guard result.isCurrent, result.outcome == .waiting else { return false }
            case .kept:
                guard result.isCurrent, result.kept else { return false }
            case .historical:
                guard !result.isCurrent else { return false }
            }
            if let focus = preferences.focus, result.restored.note.focus != focus { return false }
            guard !tokens.isEmpty else { return true }
            var fields = [
                result.speaker, result.episode, result.entry.deckName,
                result.restored.note.text, result.restored.note.focus.title
            ]
            if includeTranscript { fields.append(result.entry.card.turn.text) }
            let haystack = SpeakerMapTime.key(fields.joined(separator: "\n"))
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    public func markdown(
        preferences: ShadowingRestorationPreferences,
        search: String = "",
        includeTranscript: Bool
    ) throws -> String {
        try preferences.validate()
        let shown = visible(preferences: preferences, search: search, includeTranscript: includeTranscript)
        guard !shown.isEmpty else {
            throw SpeakerMapError.invalid("No restored coaching notes match the current filters")
        }
        var lines = [
            "# Results After Restoring Coaching Notes",
            "",
            "Filter: " + preferences.filter.title,
            "Minimum attempts after restoring: \(preferences.minimumAttempts)",
            "Success means a Good or Easy rating. Only retained practice is compared.",
            ""
        ]
        if let focus = preferences.focus {
            lines.insert("Focus: " + focus.title, at: 3)
        }
        for result in shown {
            let turn = result.entry.card.turn
            lines.append("## \(SpeakerToolText.clean(result.speaker)), \(SpeakerToolText.clean(result.episode)) \(SpeakerMapTime.format(turn.start)), deck \(SpeakerToolText.clean(result.entry.deckName))")
            lines.append("")
            if includeTranscript {
                lines.append(turn.text.isEmpty ? "(No transcript)" : SpeakerToolText.clean(turn.text))
            } else {
                lines.append("Transcript hidden")
            }
            lines.append("")
            let source = result.restored.note.restoredFrom.map { " from version \($0)" } ?? ""
            lines.append("- Version \(result.restored.number), restored\(source) (\(result.restored.status), \(result.restored.note.focus.title))")
            lines.append("  - \(SpeakerToolText.clean(result.restored.note.text))")
            lines.append("- \(result.beforeTitle): \(result.before.description)")
            lines.append("- After restoring: \(result.restored.score.description)")
            lines.append("- Result: \(result.outcome.title) (\(result.changeDescription))")
            if result.kept {
                lines.append("- Kept by the user")
            }
            if let problem = result.entry.problem {
                lines.append("- Unavailable: \(SpeakerToolText.clean(problem))")
            }
            if result.canReplace {
                for alternative in result.alternatives {
                    lines.append("- Alternative version \(alternative.number) (\(alternative.note.focus.title)): \(alternative.score.description)")
                    lines.append("  - \(SpeakerToolText.clean(alternative.note.text))")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public extension ShadowingCoachingImpactReport {
    var hasRestoredCoachingNotes: Bool {
        cards.contains { card in
            card.note.restoredFrom != nil || (card.entry.card.coachingRevisions ?? []).contains { $0.note.restoredFrom != nil }
        } || deletedRevisionCards.contains { card in
            (card.entry.card.coachingRevisions ?? []).contains { $0.note.restoredFrom != nil }
        }
    }

    func restorationResults(preferences: ShadowingRestorationPreferences) throws -> ShadowingRestorationReport {
        try preferences.validate()
        var report = ShadowingRestorationReport()

        func consider(
            entry: ShadowingReviewEntry,
            speaker: String,
            episode: String,
            comparison: ShadowingCoachingRevisionComparison
        ) {
            let card = entry.card
            for (index, version) in comparison.versions.enumerated() where version.note.restoredFrom != nil {
                var before = ShadowingCoachingScore()
                var beforeTitle = "Before restoring"
                if index > 0 {
                    let previous = comparison.versions[index - 1]
                    if let revision = previous.revision, previous.number + 1 == version.number {
                        if revision.end == .deleted {
                            before = comparison.deletedPeriods[revision.number] ?? ShadowingCoachingScore()
                            beforeTitle = "Before restoring, without a note"
                        } else if revision.end == .restored && previous.note.turn == version.note.turn {
                            before = previous.score
                            beforeTitle = "Before restoring, version \(previous.number)"
                        }
                    }
                }
                let after = version.score
                let outcome: ShadowingRestorationOutcome
                if version.outdated || version.note.turn != card.turn {
                    outcome = .outdated
                } else if after.attempts < preferences.minimumAttempts {
                    outcome = .waiting
                } else if let old = before.rate, let new = after.rate {
                    if new > old {
                        outcome = .improved
                    } else if new < old {
                        outcome = .declined
                    } else {
                        outcome = .unchanged
                    }
                } else if (after.rate ?? 0) >= 0.5 {
                    outcome = .successfulWithoutBaseline
                } else {
                    outcome = .difficultWithoutBaseline
                }

                var alternatives: [ShadowingCoachingVersionResult] = []
                if version.isCurrent {
                    let candidates = comparison.versions.filter { candidate in
                        candidate.revision != nil && !candidate.outdated && candidate.note.turn == card.turn
                            && !(candidate.note.text == version.note.text && candidate.note.focus == version.note.focus)
                    }.sorted { lhs, rhs in
                        let left = lhs.score.rate ?? -1
                        let right = rhs.score.rate ?? -1
                        if left != right { return left > right }
                        if lhs.score.attempts != rhs.score.attempts { return lhs.score.attempts > rhs.score.attempts }
                        return lhs.number > rhs.number
                    }
                    for candidate in candidates {
                        let duplicate = alternatives.contains {
                            $0.note.text == candidate.note.text && $0.note.focus == candidate.note.focus
                        }
                        if !duplicate { alternatives.append(candidate) }
                    }
                }
                let identity = version.note.revision?.uuidString ?? "version-\(version.number)"
                let id = entry.key.id + ":" + identity
                let kept = version.isCurrent && preferences.decisions.contains {
                    $0.id == id && $0.attempts == after.attempts && $0.successes == after.successes
                }
                report.results.append(ShadowingRestorationResult(
                    id: id,
                    entry: entry,
                    speaker: speaker,
                    episode: episode,
                    restored: version,
                    before: before,
                    beforeTitle: beforeTitle,
                    outcome: outcome,
                    alternatives: alternatives,
                    kept: kept
                ))
            }
        }

        for card in cards {
            consider(entry: card.entry, speaker: card.speaker, episode: card.episode, comparison: card.revisions)
        }
        for card in deletedRevisionCards {
            consider(entry: card.entry, speaker: card.speaker, episode: card.episode, comparison: card.comparison)
        }
        report.results.sort { lhs, rhs in
            if lhs.outcome.priority != rhs.outcome.priority {
                return lhs.outcome.priority < rhs.outcome.priority
            }
            if lhs.restored.note.updatedAt != rhs.restored.note.updatedAt {
                return lhs.restored.note.updatedAt > rhs.restored.note.updatedAt
            }
            return lhs.id < rhs.id
        }
        return report
    }
}

public extension SpeakerShadowingState {
    mutating func replaceRestoredCoachingNotes(
        _ replacements: [ShadowingRestorationReplacement],
        at date: Date
    ) throws {
        guard !replacements.isEmpty else {
            throw SpeakerMapError.invalid("Choose at least one restored coaching note to replace")
        }
        guard Set(replacements.map { $0.result.key }).count == replacements.count else {
            throw SpeakerMapError.invalid("Choose only one alternative for each card")
        }
        var next = self
        for replacement in replacements {
            let result = replacement.result
            guard result.canReplace,
                  result.alternatives.contains(where: { $0.revision == replacement.revision }) else {
                throw SpeakerMapError.invalid("This restored coaching note cannot be replaced with the selected version")
            }
            guard let card = next.reviewCard(result.key),
                  card.turn == result.entry.card.turn,
                  card.coachingNote == result.restored.note,
                  card.coachingRevisions == result.entry.card.coachingRevisions else {
                throw SpeakerMapError.invalid("A restored coaching note changed. Review the current results before replacing it")
            }
            try next.restoreCoachingRevision(
                replacement.revision,
                for: result.key,
                expectedTurn: result.entry.card.turn,
                expectedNote: result.restored.note,
                at: date
            )
            next.review.restorationPreferences?.decisions.removeAll { $0.id == result.id }
        }
        self = next
    }
}
