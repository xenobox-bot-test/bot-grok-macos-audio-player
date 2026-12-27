import Foundation

public enum ReviewHintMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case manual = "Only When I Ask"
    case automatic = "Automatically for Difficult Clips"
    case always = "Always Show Hints"

    public var id: String { rawValue }
}

public struct ReviewHintPreferences: Codable, Equatable, Sendable {
    public var mode: ReviewHintMode = .automatic
    public var difficultyThreshold = 2
    public var hideAfterRecovery = true

    public init() {}

    public func validate() throws {
        guard (1...10).contains(difficultyThreshold) else {
            throw ReviewReplayError.invalid("Choose an automatic hint threshold from 1 to 10")
        }
    }
}

public struct ReviewMemoryCue: Codable, Equatable, Sendable {
    public var key: ReviewRecallKey
    public var text: String
    public var updatedAt: Date
}

public struct ReviewAnnotationLocation: Codable, Equatable, Hashable, Sendable {
    public let playlistID: UUID
    public let clipID: UUID
}

public struct ReviewAnnotationNote: Codable, Equatable, Sendable {
    public let location: ReviewAnnotationLocation
    public var notes: String
}

public struct ReviewAnnotationChange: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var key: ReviewRecallKey
    public let date: Date
    public let beforeNotes: [ReviewAnnotationNote]
    public let afterNotes: [ReviewAnnotationNote]
    public let beforeCue: ReviewMemoryCue?
    public let afterCue: ReviewMemoryCue?
    public let cueChanged: Bool

    public var summary: String {
        if !beforeNotes.isEmpty && cueChanged { return "Notes and memory cue" }
        if !beforeNotes.isEmpty { return "Clip notes" }
        if afterCue == nil { return "Removed memory cue" }
        return beforeCue == nil ? "Added memory cue" : "Memory cue"
    }

    var reversed: ReviewAnnotationChange {
        var before = beforeCue
        var after = afterCue
        before?.key = key
        after?.key = key
        return ReviewAnnotationChange(
            id: id,
            key: key,
            date: date,
            beforeNotes: afterNotes,
            afterNotes: beforeNotes,
            beforeCue: after,
            afterCue: before,
            cueChanged: cueChanged
        )
    }
}

public struct ReviewMemoryCueState: Codable, Equatable, Sendable {
    public static let maximumHistory = 50
    public var preferences = ReviewHintPreferences()
    public var cues: [ReviewMemoryCue] = []
    public var undoHistory: [ReviewAnnotationChange] = []
    public var redoHistory: [ReviewAnnotationChange] = []
    public var hintedReviews: [UUID] = []

    public init() {}

    public func validate() throws {
        try preferences.validate()
        guard Set(cues.map(\.key)).count == cues.count,
              undoHistory.count <= Self.maximumHistory,
              redoHistory.count <= Self.maximumHistory,
              Set(hintedReviews).count == hintedReviews.count else {
            throw ReviewReplayError.invalid("The saved memory cues are invalid")
        }
        for cue in cues {
            try Self.validate(cue)
        }
        for change in undoHistory + redoHistory {
            guard Self.valid(change.key), change.date.timeIntervalSince1970.isFinite,
                  change.beforeNotes.map(\.location) == change.afterNotes.map(\.location),
                  Set(change.beforeNotes.map(\.location)).count == change.beforeNotes.count else {
                throw ReviewReplayError.invalid("The saved memory cue undo history is invalid")
            }
            for note in change.beforeNotes + change.afterNotes {
                guard note.notes.count <= ReviewAnnotationText.maximumNotes else {
                    throw ReviewReplayError.invalid("The saved memory cue undo history is invalid")
                }
            }
            if let cue = change.beforeCue { try Self.validate(cue) }
            if let cue = change.afterCue { try Self.validate(cue) }
        }
    }

    private static func validate(_ cue: ReviewMemoryCue) throws {
        guard valid(cue.key), !cue.text.isEmpty,
              cue.text == (try? ReviewAnnotationText.cue(cue.text)),
              cue.updatedAt.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("A saved memory cue is invalid")
        }
    }

    static func valid(_ key: ReviewRecallKey) -> Bool {
        key.start.isFinite && key.end.isFinite && key.start >= 0 &&
            key.end > key.start && key.end <= 1_000_000
    }
}

public enum ReviewAnnotationText {
    public static let maximumCue = 160
    public static let maximumNotes = 10_000

    public static func cue(_ value: String) throws -> String {
        for scalar in value.unicodeScalars {
            if scalar.properties.generalCategory == .control &&
                !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                throw ReviewReplayError.invalid("The memory cue contains unsupported characters")
            }
        }
        let result = value.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard result.count <= maximumCue else {
            throw ReviewReplayError.invalid("Keep the memory cue to 160 characters or fewer")
        }
        return result
    }

    public static func notes(_ value: String) throws -> String {
        let normalized = value.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let result = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.count <= maximumNotes else {
            throw ReviewReplayError.invalid("Keep clip notes to 10,000 characters or fewer")
        }
        return result
    }

    public static func revealsAnswer(_ cue: String, clip: ReviewReplayClip) -> Bool {
        let value = cue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return false }
        for answer in [clip.title, clip.notes] {
            let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count >= 4 && value.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                return true
            }
        }
        return false
    }

    public static func suggestedCue(for clip: ReviewReplayClip) -> String {
        let source = clip.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? clip.title : clip.notes
        let words = source.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let initials = words.prefix(8).compactMap { word -> String? in
            guard let first = word.first else { return nil }
            return word.count == 1 ? String(first) : String(first) + "…"
        }
        guard !initials.isEmpty else { return "" }
        return String(("First letters: " + initials.joined(separator: " ")).prefix(maximumCue))
    }
}

public struct ReviewAnnotationDraft: Equatable, Sendable {
    public let key: ReviewRecallKey
    public let location: ReviewAnnotationLocation
    public let originalNotes: String
    public let originalCue: String
    public let originalCopies: [ReviewAnnotationNote]
    public var notes: String
    public var cue: String
    public var applyToAllCopies = false
    public var openedFromCoverage = false

    public var hasChanges: Bool {
        notes != originalNotes || cue != originalCue ||
            (applyToAllCopies && originalCopies.contains(where: { $0.notes != notes }))
    }
}

public struct ReviewHintPresentation: Equatable, Sendable {
    public let cue: String?
    public let visible: Bool
    public let automatic: Bool
    public let difficulty: Int
}

public enum ReviewCueFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All Difficult Clips"
    case withCue = "With Memory Cue"
    case withoutCue = "Without Memory Cue"

    public var id: String { rawValue }
}

public struct ReviewCueCoverage: Equatable, Sendable {
    public var total = 0
    public var withCue = 0
    public var difficult = 0
    public var difficultWithCue = 0
    public var automatic = 0
    public var missingDifficult: [ReviewRecallItem] = []
    public var hintedReviews = 0
    public var hintedRemembered = 0
    public var unhintedReviews = 0
    public var unhintedRemembered = 0

    public var fraction: Double {
        total == 0 ? 0 : Double(withCue) / Double(total)
    }

    public var hintedRetention: Double? {
        hintedReviews == 0 ? nil : Double(hintedRemembered) / Double(hintedReviews)
    }

    public var unhintedRetention: Double? {
        unhintedReviews == 0 ? nil : Double(unhintedRemembered) / Double(unhintedReviews)
    }
}

public extension ReviewReplayState {
    var hintPreferences: ReviewHintPreferences {
        memoryCues?.preferences ?? ReviewHintPreferences()
    }

    func memoryCue(for key: ReviewRecallKey) -> ReviewMemoryCue? {
        memoryCues?.cues.first(where: { $0.key == key })
    }

    func annotationNotes(for key: ReviewRecallKey) -> [ReviewAnnotationNote] {
        var result: [ReviewAnnotationNote] = []
        for playlist in playlists {
            for clip in playlist.clips where ReviewRecallKey(clip) == key {
                result.append(ReviewAnnotationNote(
                    location: ReviewAnnotationLocation(playlistID: playlist.id, clipID: clip.id),
                    notes: clip.notes
                ))
            }
        }
        return result
    }

    func annotationDraft(for item: ReviewRecallItem) throws -> ReviewAnnotationDraft {
        let key = item.id
        let copies = annotationNotes(for: key)
        guard !copies.isEmpty else {
            throw ReviewReplayError.invalid("This clip is no longer in your review playlists")
        }
        let preferred = ReviewAnnotationLocation(playlistID: item.playlistID, clipID: item.clip.id)
        guard let target = copies.first(where: { $0.location == preferred }) else {
            throw ReviewReplayError.invalid("This clip changed in its playlist. Open the clip again to edit it")
        }
        return ReviewAnnotationDraft(
            key: key,
            location: target.location,
            originalNotes: target.notes,
            originalCue: memoryCue(for: key)?.text ?? "",
            originalCopies: copies,
            notes: target.notes,
            cue: memoryCue(for: key)?.text ?? ""
        )
    }

    @discardableResult
    mutating func saveAnnotation(_ draft: ReviewAnnotationDraft, at date: Date) throws -> Bool {
        guard date.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The review date is invalid")
        }
        let copies = annotationNotes(for: draft.key)
        guard let current = copies.first(where: { $0.location == draft.location }) else {
            throw ReviewReplayError.invalid("This clip is no longer in its original review playlist")
        }
        let cue = try ReviewAnnotationText.cue(draft.cue)
        let cueChanged = cue != draft.originalCue
        let notesChanged = draft.notes != draft.originalNotes
        let notes = notesChanged || draft.applyToAllCopies
            ? try ReviewAnnotationText.notes(draft.notes)
            : draft.originalNotes

        var targets: [ReviewAnnotationNote] = []
        if draft.applyToAllCopies {
            guard copies == draft.originalCopies else {
                throw ReviewReplayError.invalid("The notes in another playlist changed while you were editing. Cancel and open the clip again")
            }
            targets = copies
        } else if notesChanged {
            guard current.notes == draft.originalNotes else {
                throw ReviewReplayError.invalid("These notes changed while you were editing. Cancel and open the clip again")
            }
            targets = [current]
        }

        let previousCue = memoryCue(for: draft.key)
        if cueChanged && (previousCue?.text ?? "") != draft.originalCue {
            throw ReviewReplayError.invalid("This memory cue changed while you were editing. Cancel and open the clip again")
        }

        let before = targets.filter { $0.notes != notes }
        let after = before.map { ReviewAnnotationNote(location: $0.location, notes: notes) }
        guard !before.isEmpty || cueChanged else { return false }

        var nextCue = previousCue
        if cueChanged {
            nextCue = cue.isEmpty ? nil : ReviewMemoryCue(key: draft.key, text: cue, updatedAt: date)
        }
        let change = ReviewAnnotationChange(
            id: UUID(),
            key: draft.key,
            date: date,
            beforeNotes: before,
            afterNotes: after,
            beforeCue: cueChanged ? previousCue : nil,
            afterCue: cueChanged ? nextCue : nil,
            cueChanged: cueChanged
        )
        var next = self
        try next.applyAnnotation(change)
        var data = next.memoryCues ?? ReviewMemoryCueState()
        data.undoHistory.append(change)
        if data.undoHistory.count > ReviewMemoryCueState.maximumHistory {
            data.undoHistory.removeFirst(data.undoHistory.count - ReviewMemoryCueState.maximumHistory)
        }
        data.redoHistory.removeAll { $0.key == draft.key }
        next.memoryCues = data
        self = next
        return true
    }

    func lastAnnotationChange(for key: ReviewRecallKey, redo: Bool = false) -> ReviewAnnotationChange? {
        let history = redo ? memoryCues?.redoHistory : memoryCues?.undoHistory
        return history?.last(where: { $0.key == key })
    }

    mutating func undoAnnotation(_ key: ReviewRecallKey) throws {
        guard var data = memoryCues,
              let index = data.undoHistory.lastIndex(where: { $0.key == key }) else {
            throw ReviewReplayError.invalid("There is no note or memory cue change to undo for this clip")
        }
        let change = data.undoHistory.remove(at: index)
        data.redoHistory.append(change)
        if data.redoHistory.count > ReviewMemoryCueState.maximumHistory {
            data.redoHistory.removeFirst()
        }
        var next = self
        try next.applyAnnotation(change.reversed)
        var restored = next.memoryCues ?? ReviewMemoryCueState()
        restored.undoHistory = data.undoHistory
        restored.redoHistory = data.redoHistory
        next.memoryCues = restored
        self = next
    }

    mutating func redoAnnotation(_ key: ReviewRecallKey) throws {
        guard var data = memoryCues,
              let index = data.redoHistory.lastIndex(where: { $0.key == key }) else {
            throw ReviewReplayError.invalid("There is no note or memory cue change to redo for this clip")
        }
        let change = data.redoHistory.remove(at: index)
        data.undoHistory.append(change)
        if data.undoHistory.count > ReviewMemoryCueState.maximumHistory {
            data.undoHistory.removeFirst()
        }
        var next = self
        try next.applyAnnotation(change)
        var restored = next.memoryCues ?? ReviewMemoryCueState()
        restored.undoHistory = data.undoHistory
        restored.redoHistory = data.redoHistory
        next.memoryCues = restored
        self = next
    }

    mutating func applyImportedAnnotation(_ change: ReviewAnnotationChange) throws {
        try applyAnnotation(change)
        var data = memoryCues ?? ReviewMemoryCueState()
        data.undoHistory.append(change)
        if data.undoHistory.count > ReviewMemoryCueState.maximumHistory {
            data.undoHistory.removeFirst(data.undoHistory.count - ReviewMemoryCueState.maximumHistory)
        }
        data.redoHistory.removeAll { $0.key == change.key }
        memoryCues = data
    }

    private mutating func applyAnnotation(_ change: ReviewAnnotationChange) throws {
        let copies = annotationNotes(for: change.key)
        guard !copies.isEmpty else {
            throw ReviewReplayError.invalid("This clip is no longer in your review playlists")
        }
        var replacements: [ReviewAnnotationLocation: String] = [:]
        for (before, after) in zip(change.beforeNotes, change.afterNotes) {
            guard let current = copies.first(where: { $0.location == before.location }) else { continue }
            guard current.notes == before.notes else {
                throw ReviewReplayError.invalid("These notes were changed elsewhere, so this edit cannot be restored")
            }
            replacements[before.location] = after.notes
        }
        if !change.beforeNotes.isEmpty && replacements.isEmpty {
            throw ReviewReplayError.invalid("The edited copy of this clip is no longer in your review playlists")
        }
        var data = memoryCues ?? ReviewMemoryCueState()
        if change.cueChanged {
            let current = data.cues.first(where: { $0.key == change.key })
            guard current?.text == change.beforeCue?.text else {
                throw ReviewReplayError.invalid("This memory cue was changed elsewhere, so this edit cannot be restored")
            }
            data.cues.removeAll { $0.key == change.key }
            if var cue = change.afterCue {
                cue.key = change.key
                data.cues.append(cue)
            }
        }
        for p in playlists.indices {
            for c in playlists[p].clips.indices {
                let location = ReviewAnnotationLocation(playlistID: playlists[p].id, clipID: playlists[p].clips[c].id)
                if let notes = replacements[location] {
                    playlists[p].clips[c].notes = notes
                }
            }
        }
        memoryCues = data
    }

    mutating func moveMemoryCue(from old: ReviewRecallKey, to new: ReviewRecallKey) {
        guard old != new, annotationNotes(for: old).isEmpty, var data = memoryCues else { return }
        guard !data.cues.contains(where: { $0.key == new }) else { return }
        if let index = data.cues.firstIndex(where: { $0.key == old }) {
            data.cues[index].key = new
        }
        for index in data.undoHistory.indices where data.undoHistory[index].key == old {
            data.undoHistory[index].key = new
            var before = data.undoHistory[index].beforeCue
            var after = data.undoHistory[index].afterCue
            before?.key = new
            after?.key = new
            let change = data.undoHistory[index]
            data.undoHistory[index] = ReviewAnnotationChange(
                id: change.id, key: new, date: change.date,
                beforeNotes: change.beforeNotes, afterNotes: change.afterNotes,
                beforeCue: before, afterCue: after, cueChanged: change.cueChanged
            )
        }
        for index in data.redoHistory.indices where data.redoHistory[index].key == old {
            let change = data.redoHistory[index]
            var before = change.beforeCue
            var after = change.afterCue
            before?.key = new
            after?.key = new
            data.redoHistory[index] = ReviewAnnotationChange(
                id: change.id, key: new, date: change.date,
                beforeNotes: change.beforeNotes, afterNotes: change.afterNotes,
                beforeCue: before, afterCue: after, cueChanged: change.cueChanged
            )
        }
        memoryCues = data
    }

    func hintPresentation(for key: ReviewRecallKey, override: Bool? = nil) -> ReviewHintPresentation {
        let schedule = recallRecords?.first(where: { $0.key == key })?.schedule
        let history = schedule?.history ?? []
        let forgotten = history.filter { $0.rating == .again }.count
        let difficulty = max(schedule?.lapses ?? 0, forgotten)
        var consecutive = 0
        for attempt in history.reversed() {
            guard attempt.rating == .good || attempt.rating == .easy else { break }
            consecutive += 1
        }
        let preferences = hintPreferences
        guard let cue = memoryCue(for: key)?.text else {
            return ReviewHintPresentation(cue: nil, visible: false, automatic: false, difficulty: difficulty)
        }
        let automatic: Bool
        switch preferences.mode {
        case .manual:
            automatic = false
        case .always:
            automatic = true
        case .automatic:
            automatic = difficulty >= preferences.difficultyThreshold &&
                !(preferences.hideAfterRecovery && consecutive >= 3)
        }
        return ReviewHintPresentation(
            cue: cue,
            visible: override ?? automatic,
            automatic: automatic,
            difficulty: difficulty
        )
    }

    mutating func recordHintedReview(_ event: ReviewInsightEvent) {
        var data = memoryCues ?? ReviewMemoryCueState()
        let retained = Set(insightData().events.map(\.id))
        data.hintedReviews.removeAll { !retained.contains($0) }
        if retained.contains(event.id) && !data.hintedReviews.contains(event.id) {
            data.hintedReviews.append(event.id)
        }
        memoryCues = data
    }

    func filterDifficultClips(_ clips: [ReviewDifficultClip], by filter: ReviewCueFilter) -> [ReviewDifficultClip] {
        let cued = Set((memoryCues?.cues ?? []).map(\.key))
        switch filter {
        case .all:
            return clips
        case .withCue:
            return clips.filter { cued.contains($0.id) }
        case .withoutCue:
            return clips.filter { !cued.contains($0.id) }
        }
    }

    func cueCoverage(
        at date: Date,
        playlistID: UUID? = nil,
        weeksAgo: Int = 0,
        calendar: Calendar = .current
    ) -> ReviewCueCoverage {
        let items = insightItems(playlistID: playlistID)
        let active = items.filter { !$0.isSuspended }
        let report = insightReport(at: date, playlistID: playlistID, weeksAgo: weeksAgo, calendar: calendar)
        let cued = Set((memoryCues?.cues ?? []).map(\.key))
        var result = ReviewCueCoverage()
        result.total = active.count
        result.withCue = active.filter { cued.contains($0.id) }.count
        for difficult in report.difficult where !difficult.item.isSuspended {
            result.difficult += 1
            if cued.contains(difficult.id) {
                result.difficultWithCue += 1
            } else {
                result.missingDifficult.append(difficult.item)
            }
        }
        result.automatic = active.filter { hintPresentation(for: $0.id).automatic }.count
        let scope = playlistID.map { _ in Set(items.map(\.id)) }
        let offset = min(52, max(0, weeksAgo))
        let today = calendar.startOfDay(for: date)
        let startIndex = -6 - 7 * offset
        let start = calendar.date(byAdding: .day, value: startIndex, to: today)
            ?? today.addingTimeInterval(Double(startIndex) * 86_400)
        let end = calendar.date(byAdding: .day, value: startIndex + 7, to: today)
            ?? today.addingTimeInterval(Double(startIndex + 7) * 86_400)
        let hinted = Set(memoryCues?.hintedReviews ?? [])
        for event in insightData().events {
            guard event.date <= date, event.date >= start, event.date < end,
                  scope?.contains(event.key) ?? true else { continue }
            if hinted.contains(event.id) {
                result.hintedReviews += 1
                if event.rating != .again { result.hintedRemembered += 1 }
            } else {
                result.unhintedReviews += 1
                if event.rating != .again { result.unhintedRemembered += 1 }
            }
        }
        return result
    }
}
