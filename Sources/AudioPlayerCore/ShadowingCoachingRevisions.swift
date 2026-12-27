import Foundation

public enum ShadowingCoachingRevisionEnd: String, Codable, Sendable {
    case edited
    case deleted
    case restored

    public var title: String {
        switch self {
        case .edited: return "Edited"
        case .deleted: return "Deleted"
        case .restored: return "Replaced by a restored version"
        }
    }
}

public struct ShadowingCoachingRevision: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var number: Int
    public var note: ShadowingCoachingNote
    public var endedAt: Date
    public var end: ShadowingCoachingRevisionEnd
}

public extension ShadowingCard {
    static var maximumCoachingRevisions: Int { 50 }

    var nextCoachingVersionNumber: Int {
        (coachingRevisions?.last?.number ?? 0) + 1
    }

    mutating func archiveCoachingNote(at date: Date, end: ShadowingCoachingRevisionEnd) throws {
        guard date.timeIntervalSinceReferenceDate.isFinite else {
            throw SpeakerMapError.invalid("The coaching note date is invalid")
        }
        guard let existing = coachingNote else { return }
        try existing.validate()
        let number = nextCoachingVersionNumber
        guard number < Int.max else {
            throw SpeakerMapError.invalid("This coaching note has too many versions. Clear its revision history to continue")
        }
        var revisions = coachingRevisions ?? []
        revisions.append(ShadowingCoachingRevision(
            id: UUID(),
            number: number,
            note: existing,
            endedAt: date,
            end: end
        ))
        if revisions.count > Self.maximumCoachingRevisions {
            revisions.removeFirst(revisions.count - Self.maximumCoachingRevisions)
        }
        coachingRevisions = revisions
    }

    func validateCoachingRevisions() throws {
        let revisions = coachingRevisions ?? []
        guard revisions.count <= Self.maximumCoachingRevisions,
              Set(revisions.map { $0.id }).count == revisions.count else {
            throw SpeakerMapError.invalid("The saved coaching revision history is invalid")
        }
        var previous = 0
        for revision in revisions {
            try revision.note.validate()
            guard revision.number > previous, revision.number < Int.max,
                  revision.endedAt.timeIntervalSinceReferenceDate.isFinite else {
                throw SpeakerMapError.invalid("The saved coaching revision history contains an invalid version or date")
            }
            previous = revision.number
        }
    }
}

public extension SpeakerShadowingState {
    mutating func restoreCoachingRevision(
        _ revision: ShadowingCoachingRevision,
        for key: ShadowingReviewKey,
        expectedTurn: SpeakerTurn,
        expectedNote: ShadowingCoachingNote?,
        at date: Date
    ) throws {
        guard date.timeIntervalSinceReferenceDate.isFinite else {
            throw SpeakerMapError.invalid("The coaching note date is invalid")
        }
        guard let deckIndex = decks.firstIndex(where: { $0.id == key.deckID }),
              let cardIndex = decks[deckIndex].cards.firstIndex(where: { $0.id == key.cardID }) else {
            throw SpeakerMapError.invalid("This card or its practice deck no longer exists")
        }
        var card = decks[deckIndex].cards[cardIndex]
        guard card.turn == expectedTurn else {
            throw SpeakerMapError.invalid("This card changed in Speaker Map. Review the current card before restoring a coaching note")
        }
        guard card.coachingNote == expectedNote else {
            throw SpeakerMapError.invalid("This coaching note changed. Review the current note before restoring another version")
        }
        guard card.coachingRevisions?.contains(revision) == true else {
            throw SpeakerMapError.invalid("This coaching version is no longer available")
        }
        try revision.note.validate()
        try card.archiveCoachingNote(at: date, end: .restored)
        var restored = ShadowingCoachingNote(
            focus: revision.note.focus,
            text: revision.note.text,
            createdAt: card.coachingNote?.createdAt ?? date,
            updatedAt: date,
            turn: card.turn
        )
        if let existing = card.coachingNote {
            restored.identity = existing.identity
        } else {
            restored.identity = UUID()
        }
        restored.revision = UUID()
        restored.restoredFrom = revision.number
        card.coachingNote = restored
        decks[deckIndex].cards[cardIndex] = card
    }

    mutating func clearCoachingRevisions(
        for key: ShadowingReviewKey,
        expected: [ShadowingCoachingRevision],
        expectedNote: ShadowingCoachingNote?
    ) throws {
        guard let deckIndex = decks.firstIndex(where: { $0.id == key.deckID }),
              let cardIndex = decks[deckIndex].cards.firstIndex(where: { $0.id == key.cardID }) else {
            throw SpeakerMapError.invalid("This card or its practice deck no longer exists")
        }
        let card = decks[deckIndex].cards[cardIndex]
        guard (card.coachingRevisions ?? []) == expected, card.coachingNote == expectedNote else {
            throw SpeakerMapError.invalid("The coaching revision history changed. Review it before clearing")
        }
        guard !expected.isEmpty else {
            throw SpeakerMapError.invalid("This card has no previous coaching versions")
        }
        decks[deckIndex].cards[cardIndex].coachingRevisions = nil
        decks[deckIndex].cards[cardIndex].coachingNote?.restoredFrom = nil
    }
}

public struct ShadowingCoachingVersionResult: Identifiable, Equatable, Sendable {
    public var id: Int { number }
    public var number: Int
    public var note: ShadowingCoachingNote
    public var revision: ShadowingCoachingRevision?
    public var score = ShadowingCoachingScore()
    public var ignoredAttempts = 0
    public var outdated = false
    public var changeFromPrevious: Int?

    public var isCurrent: Bool { revision == nil }

    public var status: String {
        guard let revision else { return "Current" }
        return revision.end.title
    }

    public var changeDescription: String {
        guard let changeFromPrevious else { return "No comparison with previous version" }
        if changeFromPrevious == 0 { return "No change from previous version" }
        let unit = abs(changeFromPrevious) == 1 ? "percentage point" : "percentage points"
        return "\(changeFromPrevious > 0 ? "+" : "")\(changeFromPrevious) \(unit) from previous version"
    }
}

public struct ShadowingCoachingRevisionComparison: Equatable, Sendable {
    public var versions: [ShadowingCoachingVersionResult] = []
    public var withoutNote = ShadowingCoachingScore()
    public var deletedPeriods: [Int: ShadowingCoachingScore] = [:]

    public init() {}

    public var highestSuccessIDs: Set<Int> {
        let comparable = versions.filter { !$0.outdated && $0.score.attempts > 0 }
        guard comparable.count >= 2,
              let highest = comparable.compactMap({ $0.score.rate }).max() else { return [] }
        return Set(comparable.filter { $0.score.rate == highest }.map { $0.id })
    }

    public func markdownLines(formatter: DateFormatter) -> [String] {
        guard versions.contains(where: { $0.revision != nil }) else { return [] }
        var lines = ["  - Coaching revision history:"]
        let highest = highestSuccessIDs
        for version in versions {
            let start = formatter.string(from: version.note.updatedAt)
            let period: String
            if let revision = version.revision {
                period = "\(start) to \(formatter.string(from: revision.endedAt))"
            } else {
                period = "since \(start)"
            }
            var heading = "    - Version \(version.number) (\(version.status), \(version.note.focus.title), \(period)): \(version.score.description)"
            if highest.contains(version.id) {
                heading += "; highest success rate"
            }
            if version.changeFromPrevious != nil {
                heading += "; \(version.changeDescription)"
            }
            if let restored = version.note.restoredFrom {
                heading += "; restored from version \(restored)"
            }
            lines.append(heading)
            for part in version.note.text.components(separatedBy: "\n") {
                let cleaned = SpeakerToolText.clean(part)
                if !cleaned.isEmpty {
                    lines.append("      \(cleaned)")
                }
            }
            if version.outdated {
                lines.append("      This version was written for a different speaker turn")
            }
            if version.ignoredAttempts > 0 {
                lines.append("      Ignored \(version.ignoredAttempts) attempts recorded for a different speaker turn")
            }
        }
        if withoutNote.attempts > 0 {
            lines.append("    - Practice after deleting a coaching note: \(withoutNote.description)")
        }
        return lines
    }
}

public struct ShadowingDeletedCoachingCard: Identifiable, Equatable, Sendable {
    public var id: ShadowingReviewKey { entry.key }
    public var entry: ShadowingReviewEntry
    public var speaker: String
    public var episode: String
    public var comparison: ShadowingCoachingRevisionComparison

    public var lastFocus: ShadowingCoachingFocus? {
        entry.card.coachingRevisions?.last?.note.focus
    }
}

public enum ShadowingCoachingRevisionAnalyzer {
    public static func compare(
        card: ShadowingCard,
        records: [ShadowingReviewRecord],
        at date: Date
    ) throws -> ShadowingCoachingRevisionComparison {
        try card.validateCoachingRevisions()
        var result = ShadowingCoachingRevisionComparison()
        for revision in card.coachingRevisions ?? [] {
            result.versions.append(ShadowingCoachingVersionResult(
                number: revision.number,
                note: revision.note,
                revision: revision,
                outdated: revision.note.turn != card.turn
            ))
        }
        if let note = card.coachingNote {
            try note.validate()
            result.versions.append(ShadowingCoachingVersionResult(
                number: card.nextCoachingVersionNumber,
                note: note,
                revision: nil,
                outdated: note.turn != card.turn
            ))
        }
        guard !result.versions.isEmpty else { return result }
        let versions = result.versions
        for record in records where record.date <= date {
            var matched: Int?
            var deletedPeriod = false
            if let context = record.coachingContext {
                if context.hasNote {
                    matched = versions.firstIndex { context.follows($0.note, basis: .latestEdit) }
                } else {
                    deletedPeriod = versions.contains {
                        $0.revision?.end == .deleted && record.date >= ($0.revision?.endedAt ?? date)
                    }
                }
            } else {
                for index in versions.indices.reversed() {
                    let version = versions[index]
                    guard record.date > version.note.updatedAt else { continue }
                    if let revision = version.revision, record.date > revision.endedAt {
                        if revision.end == .deleted {
                            deletedPeriod = true
                        }
                        break
                    }
                    matched = index
                    break
                }
            }
            if let index = matched {
                let turn = versions[index].note.turn
                let sameTurn = record.turn.map { $0 == turn } ?? (record.text == turn.text)
                if sameTurn {
                    result.versions[index].score.add(record.rating)
                } else {
                    result.versions[index].ignoredAttempts += 1
                }
            } else if deletedPeriod {
                let sameTurn = record.turn.map { $0 == card.turn } ?? (record.text == card.turn.text)
                if sameTurn {
                    result.withoutNote.add(record.rating)
                    let latest = versions.reversed().compactMap { $0.revision }.first { $0.endedAt <= record.date }
                    if let latest, latest.end == .deleted {
                        result.deletedPeriods[latest.number, default: ShadowingCoachingScore()].add(record.rating)
                    }
                }
            }
        }
        for index in result.versions.indices where index > 0 {
            let previous = result.versions[index - 1]
            let current = result.versions[index]
            if previous.number + 1 == current.number,
               previous.note.turn == current.note.turn {
                result.versions[index].changeFromPrevious = ShadowingCoachingScore.change(
                    before: previous.score,
                    after: current.score
                )
            }
        }
        return result
    }
}
