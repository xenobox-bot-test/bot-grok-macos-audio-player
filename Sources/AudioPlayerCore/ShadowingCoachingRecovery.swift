import Foundation

public enum ShadowingCoachingRecoveryScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case active
    case deleted

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All notes"
        case .active: return "Active notes"
        case .deleted: return "Deleted notes"
        }
    }
}

public enum ShadowingCoachingRecoverySort: String, Codable, CaseIterable, Identifiable, Sendable {
    case largestDrop
    case recentChange
    case speaker

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .largestDrop: return "Largest drop"
        case .recentChange: return "Most recent change"
        case .speaker: return "Speaker"
        }
    }
}

public struct ShadowingCoachingRecoveryPreferences: Codable, Equatable, Sendable {
    public var scope: ShadowingCoachingRecoveryScope = .all
    public var sort: ShadowingCoachingRecoverySort = .largestDrop
    public var minimumAttempts = 1
    public var minimumDrop = 0

    public init() {}

    public func validate() throws {
        guard (1...20).contains(minimumAttempts) else {
            throw SpeakerMapError.invalid("Choose between 1 and 20 practice attempts for coaching comparisons")
        }
        guard (0...100).contains(minimumDrop) else {
            throw SpeakerMapError.invalid("Choose a minimum drop between 0 and 100 percentage points")
        }
    }
}

public struct ShadowingCoachingRecoveryDismissal: Codable, Equatable, Sendable {
    public var key: ShadowingReviewKey
    public var note: ShadowingCoachingNote?
    public var turn: SpeakerTurn
    public var revisionIDs: [UUID]

    public func matches(_ suggestion: ShadowingCoachingRecoverySuggestion) -> Bool {
        key == suggestion.id
            && note == suggestion.entry.card.coachingNote
            && turn == suggestion.entry.card.turn
            && suggestion.candidates.allSatisfy { candidate in
                guard let revision = candidate.revision else { return false }
                return revisionIDs.contains(revision.id)
            }
    }
}

public struct ShadowingCoachingRecoverySuggestion: Identifiable, Equatable, Sendable {
    public var id: ShadowingReviewKey { entry.key }
    public var entry: ShadowingReviewEntry
    public var speaker: String
    public var episode: String
    public var currentScore: ShadowingCoachingScore
    public var changedAt: Date
    public var candidates: [ShadowingCoachingVersionResult]

    public var isDeleted: Bool { entry.card.coachingNote == nil }

    public func candidate(_ revisionID: UUID?) -> ShadowingCoachingVersionResult? {
        if let revisionID, let chosen = candidates.first(where: { $0.revision?.id == revisionID }) {
            return chosen
        }
        return candidates.first
    }

    public func drop(for version: ShadowingCoachingVersionResult) -> Double {
        ((version.score.rate ?? 0) - (currentScore.rate ?? 0)) * 100
    }

    public func dropDescription(for version: ShadowingCoachingVersionResult) -> String {
        let value = drop(for: version)
        let rounded = Int(value.rounded())
        if rounded == 0 && value > 0 { return "Less than 1 percentage point lower" }
        let unit = rounded == 1 ? "percentage point" : "percentage points"
        return "\(rounded) \(unit) lower"
    }

    public func hasSameComparison(as other: ShadowingCoachingRecoverySuggestion) -> Bool {
        id == other.id
            && entry.card.turn == other.entry.card.turn
            && entry.card.coachingNote == other.entry.card.coachingNote
            && entry.card.coachingRevisions == other.entry.card.coachingRevisions
            && currentScore == other.currentScore
            && changedAt == other.changedAt
            && candidates.count == other.candidates.count
            && candidates.allSatisfy { other.candidates.contains($0) }
    }

    public func request(_ revisionID: UUID? = nil) -> ShadowingCoachingRecoveryRequest? {
        guard let previous = candidate(revisionID), previous.revision != nil else { return nil }
        return ShadowingCoachingRecoveryRequest(suggestion: self, previous: previous)
    }
}

public struct ShadowingCoachingRecoveryRequest: Equatable, Identifiable, Sendable {
    public var id: ShadowingReviewKey { suggestion.id }
    public var suggestion: ShadowingCoachingRecoverySuggestion
    public var previous: ShadowingCoachingVersionResult
}

public struct ShadowingCoachingRecoveryResult: Equatable, Sendable {
    public var suggestions: [ShadowingCoachingRecoverySuggestion] = []
    public var dismissed: [ShadowingCoachingRecoverySuggestion] = []
    public var waitingForPractice = 0

    public init() {}

    public func markdown(
        requests: [ShadowingCoachingRecoveryRequest]? = nil,
        includeTranscript: Bool
    ) -> String {
        let chosen = requests ?? suggestions.compactMap { $0.request() }
        var lines = ["# Better Previous Coaching Notes", ""]
        lines.append("Success means a Good or Easy rating. Only retained practice for the current speaker turn is compared.")
        lines.append("")
        for request in chosen {
            let suggestion = request.suggestion
            let turn = suggestion.entry.card.turn
            let transcript: String
            if includeTranscript {
                transcript = turn.text.isEmpty ? "(No transcript)" : SpeakerToolText.clean(turn.text)
            } else {
                transcript = "Transcript hidden"
            }
            lines.append("## \(SpeakerToolText.clean(suggestion.speaker)), \(SpeakerToolText.clean(suggestion.episode)) \(SpeakerMapTime.format(turn.start)), deck \(SpeakerToolText.clean(suggestion.entry.deckName))")
            lines.append("")
            lines.append(transcript)
            lines.append("")
            if let note = suggestion.entry.card.coachingNote {
                lines.append("- Current note (\(note.focus.title)): \(suggestion.currentScore.description)")
                lines.append("  - \(SpeakerToolText.clean(note.text))")
            } else {
                lines.append("- Practice after deleting the coaching note: \(suggestion.currentScore.description)")
            }
            lines.append("- Suggested version \(request.previous.number) (\(request.previous.note.focus.title)): \(request.previous.score.description)")
            lines.append("  - \(SpeakerToolText.clean(request.previous.note.text))")
            lines.append("- Difference: \(suggestion.dropDescription(for: request.previous))")
            let alternatives = suggestion.candidates.filter { $0.id != request.previous.id }
            for alternative in alternatives {
                lines.append("- Other previous version \(alternative.number) (\(alternative.note.focus.title)): \(alternative.score.description)")
                lines.append("  - \(SpeakerToolText.clean(alternative.note.text))")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

public extension ShadowingCoachingImpactReport {
    var hasCoachingRevisionHistory: Bool {
        !deletedRevisionCards.isEmpty || cards.contains { !($0.entry.card.coachingRevisions ?? []).isEmpty }
    }

    func coachingRecovery(
        preferences: ShadowingCoachingImpactPreferences,
        search: String = "",
        includeTranscript: Bool = false,
        dismissals: [ShadowingCoachingRecoveryDismissal] = []
    ) -> ShadowingCoachingRecoveryResult {
        let options = preferences.recovery ?? ShadowingCoachingRecoveryPreferences()
        var result = ShadowingCoachingRecoveryResult()
        let tokens = search.split(whereSeparator: { $0.isWhitespace }).map { SpeakerMapTime.key(String($0)) }

        func consider(
            entry: ShadowingReviewEntry,
            speaker: String,
            episode: String,
            comparison: ShadowingCoachingRevisionComparison
        ) {
            let card = entry.card
            let deleted = card.coachingNote == nil
            if options.scope == .active && deleted { return }
            if options.scope == .deleted && !deleted { return }
            let currentScore: ShadowingCoachingScore
            let changedAt: Date
            if let note = card.coachingNote {
                guard note.turn == card.turn,
                      let current = comparison.versions.first(where: { $0.isCurrent }) else { return }
                currentScore = current.score
                changedAt = note.updatedAt
            } else {
                guard let last = card.coachingRevisions?.last else { return }
                currentScore = comparison.withoutNote
                changedAt = last.endedAt
            }

            let currentMatches = preferences.focus == nil || card.coachingNote?.focus == preferences.focus
            var previous = comparison.versions.filter { version in
                guard version.revision != nil, !version.outdated,
                      version.note.turn == card.turn,
                      version.score.attempts >= options.minimumAttempts else { return false }
                if let note = card.coachingNote,
                   note.text == version.note.text, note.focus == version.note.focus {
                    return false
                }
                return currentMatches || version.note.focus == preferences.focus
            }
            guard !previous.isEmpty else { return }

            func matchesSearch(_ versions: [ShadowingCoachingVersionResult]) -> Bool {
                guard !tokens.isEmpty else { return true }
                var fields = [speaker, episode, entry.deckName]
                if includeTranscript { fields.append(card.turn.text) }
                if let note = card.coachingNote {
                    fields.append(note.text)
                    fields.append(note.focus.title)
                }
                for version in versions {
                    fields.append(version.note.text)
                    fields.append(version.note.focus.title)
                }
                let haystack = SpeakerMapTime.key(fields.joined(separator: "\n"))
                return tokens.allSatisfy { haystack.contains($0) }
            }

            guard currentScore.attempts >= options.minimumAttempts, let currentRate = currentScore.rate else {
                if matchesSearch(previous) { result.waitingForPractice += 1 }
                return
            }
            previous = previous.filter { version in
                guard let rate = version.score.rate, rate > currentRate else { return false }
                return (rate - currentRate) * 100 + 0.0000001 >= Double(options.minimumDrop)
            }
            previous.sort { lhs, rhs in
                let left = lhs.score.rate ?? 0
                let right = rhs.score.rate ?? 0
                if left != right { return left > right }
                if lhs.score.attempts != rhs.score.attempts { return lhs.score.attempts > rhs.score.attempts }
                return lhs.number > rhs.number
            }
            var unique: [ShadowingCoachingVersionResult] = []
            for version in previous {
                let duplicate = unique.contains {
                    $0.note.text == version.note.text && $0.note.focus == version.note.focus
                }
                if !duplicate { unique.append(version) }
            }
            guard !unique.isEmpty, matchesSearch(unique) else { return }
            if !tokens.isEmpty && !matchesSearch([]) {
                let matching = unique.filter { matchesSearch([$0]) }
                if !matching.isEmpty {
                    unique = matching + unique.filter { !matchesSearch([$0]) }
                } else {
                    var common = [speaker, episode, entry.deckName]
                    if includeTranscript { common.append(card.turn.text) }
                    if let note = card.coachingNote {
                        common.append(note.text)
                        common.append(note.focus.title)
                    }
                    let counts = unique.map { version in
                        let haystack = SpeakerMapTime.key(
                            (common + [version.note.text, version.note.focus.title]).joined(separator: "\n")
                        )
                        return tokens.filter { haystack.contains($0) }.count
                    }
                    if let best = counts.max(), let index = counts.firstIndex(of: best), index > 0 {
                        let preferred = unique.remove(at: index)
                        unique.insert(preferred, at: 0)
                    }
                }
            }
            let suggestion = ShadowingCoachingRecoverySuggestion(
                entry: entry,
                speaker: speaker,
                episode: episode,
                currentScore: currentScore,
                changedAt: changedAt,
                candidates: unique
            )
            if dismissals.contains(where: { $0.matches(suggestion) }) {
                result.dismissed.append(suggestion)
            } else {
                result.suggestions.append(suggestion)
            }
        }

        for card in cards {
            consider(entry: card.entry, speaker: card.speaker, episode: card.episode, comparison: card.revisions)
        }
        for card in deletedRevisionCards {
            consider(entry: card.entry, speaker: card.speaker, episode: card.episode, comparison: card.comparison)
        }

        func ordered(
            _ lhs: ShadowingCoachingRecoverySuggestion,
            _ rhs: ShadowingCoachingRecoverySuggestion
        ) -> Bool {
            let leftDrop = lhs.candidates.first.map { lhs.drop(for: $0) } ?? 0
            let rightDrop = rhs.candidates.first.map { rhs.drop(for: $0) } ?? 0
            switch options.sort {
            case .largestDrop:
                if leftDrop != rightDrop { return leftDrop > rightDrop }
            case .recentChange:
                if lhs.changedAt != rhs.changedAt { return lhs.changedAt > rhs.changedAt }
            case .speaker:
                let left = SpeakerMapTime.key(lhs.speaker)
                let right = SpeakerMapTime.key(rhs.speaker)
                if left != right { return left < right }
            }
            if leftDrop != rightDrop { return leftDrop > rightDrop }
            if lhs.changedAt != rhs.changedAt { return lhs.changedAt > rhs.changedAt }
            return lhs.id.id < rhs.id.id
        }
        result.suggestions.sort(by: ordered)
        result.dismissed.sort(by: ordered)
        return result
    }
}

public extension SpeakerShadowingState {
    mutating func restoreCoachingRecovery(
        _ requests: [ShadowingCoachingRecoveryRequest],
        at date: Date
    ) throws {
        guard !requests.isEmpty else {
            throw SpeakerMapError.invalid("Choose at least one coaching note to restore")
        }
        guard Set(requests.map { $0.id }).count == requests.count else {
            throw SpeakerMapError.invalid("Choose only one previous coaching version for each card")
        }
        var next = self
        for request in requests {
            let suggestion = request.suggestion
            guard let revision = request.previous.revision,
                  suggestion.candidates.contains(request.previous),
                  let card = next.reviewCard(suggestion.id) else {
                throw SpeakerMapError.invalid("This coaching suggestion is no longer available")
            }
            guard card.turn == suggestion.entry.card.turn,
                  card.coachingNote == suggestion.entry.card.coachingNote,
                  card.coachingRevisions == suggestion.entry.card.coachingRevisions else {
                throw SpeakerMapError.invalid("A coaching note changed. Review the current suggestions before restoring")
            }
            try next.restoreCoachingRevision(
                revision,
                for: suggestion.id,
                expectedTurn: suggestion.entry.card.turn,
                expectedNote: suggestion.entry.card.coachingNote,
                at: date
            )
            next.review.coachingRecoveryDismissals?.removeAll { $0.key == suggestion.id }
        }
        if next.review.coachingRecoveryDismissals?.isEmpty == true {
            next.review.coachingRecoveryDismissals = nil
        }
        self = next
    }

    mutating func dismissCoachingRecovery(_ suggestion: ShadowingCoachingRecoverySuggestion) throws {
        guard let card = reviewCard(suggestion.id),
              card.turn == suggestion.entry.card.turn,
              card.coachingNote == suggestion.entry.card.coachingNote,
              card.coachingRevisions == suggestion.entry.card.coachingRevisions else {
            throw SpeakerMapError.invalid("This coaching note changed. Review the current suggestion before hiding it")
        }
        let ids = suggestion.candidates.compactMap { $0.revision?.id }
        guard !ids.isEmpty else {
            throw SpeakerMapError.invalid("This coaching suggestion is no longer available")
        }
        var dismissals = review.coachingRecoveryDismissals ?? []
        var combined = ids
        if let existing = dismissals.first(where: {
            $0.key == suggestion.id && $0.note == card.coachingNote && $0.turn == card.turn
        }) {
            for id in existing.revisionIDs where !combined.contains(id) {
                combined.append(id)
            }
        }
        dismissals.removeAll { $0.key == suggestion.id }
        dismissals = dismissals.filter { dismissal in
            guard let saved = reviewCard(dismissal.key) else { return false }
            return saved.coachingNote == dismissal.note && saved.turn == dismissal.turn
        }
        dismissals.append(ShadowingCoachingRecoveryDismissal(
            key: suggestion.id,
            note: card.coachingNote,
            turn: card.turn,
            revisionIDs: combined
        ))
        review.coachingRecoveryDismissals = dismissals
    }
}
