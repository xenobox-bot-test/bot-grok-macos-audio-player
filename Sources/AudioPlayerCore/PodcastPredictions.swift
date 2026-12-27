import Foundation

public enum PodcastPredictionError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum PodcastPredictionOutcome: String, Codable, CaseIterable, Sendable, Identifiable {
    case pending
    case correct
    case incorrect
    case inconclusive

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .pending: return "Pending"
        case .correct: return "Correct"
        case .incorrect: return "Incorrect"
        case .inconclusive: return "Inconclusive"
        }
    }
}

public struct PodcastPredictionUpdate: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var date: Date
    public var text: String

    public init(id: UUID = UUID(), date: Date, text: String) {
        self.id = id
        self.date = date
        self.text = text
    }
}

public struct PodcastPrediction: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var speaker: String
    public var topic: String
    public var confidence: Int
    public var listenerConfidence: Int?
    public var deadline: Date
    public var snoozedUntil: Date?
    public var outcome: PodcastPredictionOutcome
    public var resolution: String
    public var resolvedAt: Date?
    public var notes: String
    public var archived: Bool
    public var sources: [PodcastGlossarySource]
    public var updates: [PodcastPredictionUpdate]
    public let createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), title: String = "", speaker: String = "", topic: String = "",
                confidence: Int = 70, listenerConfidence: Int? = nil, deadline: Date,
                notes: String = "", sources: [PodcastGlossarySource] = [], createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.speaker = speaker
        self.topic = topic
        self.confidence = confidence
        self.listenerConfidence = listenerConfidence
        self.deadline = deadline
        self.snoozedUntil = nil
        self.outcome = .pending
        self.resolution = ""
        self.resolvedAt = nil
        self.notes = notes
        self.archived = false
        self.sources = sources
        self.updates = []
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    public func isDue(at now: Date) -> Bool {
        guard !archived, outcome == .pending, deadline <= now else { return false }
        if let snoozedUntil, snoozedUntil > now { return false }
        return true
    }

    public var speakerBrierScore: Double? {
        brier(confidence)
    }

    public var listenerBrierScore: Double? {
        guard let listenerConfidence else { return nil }
        return brier(listenerConfidence)
    }

    private func brier(_ value: Int) -> Double? {
        let actual: Double
        switch outcome {
        case .correct: actual = 1
        case .incorrect: actual = 0
        case .pending, .inconclusive: return nil
        }
        let difference = Double(value) / 100 - actual
        return difference * difference
    }

    public func normalized() -> PodcastPrediction {
        var value = self
        value.title = PodcastGlossaryText.clean(title)
        value.speaker = PodcastGlossaryText.clean(speaker)
        value.topic = PodcastGlossaryText.clean(topic)
        value.notes = PodcastGlossaryText.clean(notes)
        value.resolution = PodcastGlossaryText.clean(resolution)
        return value
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 1_000,
              !PodcastGlossaryText.clean(speaker).isEmpty, speaker.count <= 200,
              topic.count <= 100, notes.count <= 5_000, resolution.count <= 5_000 else {
            throw PodcastPredictionError.invalid("Enter a prediction and speaker and keep all fields within their limits")
        }
        guard (0...100).contains(confidence),
              listenerConfidence.map({ (0...100).contains($0) }) ?? true else {
            throw PodcastPredictionError.invalid("Confidence must be between 0 and 100 percent")
        }
        let dates = [deadline, createdAt, updatedAt] + [snoozedUntil, resolvedAt].compactMap { $0 }
        guard dates.allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite }) else {
            throw PodcastPredictionError.invalid("The prediction has an invalid date")
        }
        if outcome == .pending {
            guard resolvedAt == nil, resolution.isEmpty else {
                throw PodcastPredictionError.invalid("A pending prediction cannot have a resolution")
            }
        } else {
            guard resolvedAt != nil, !PodcastGlossaryText.clean(resolution).isEmpty, snoozedUntil == nil else {
                throw PodcastPredictionError.invalid("Record what happened before resolving this prediction")
            }
        }
        guard !sources.isEmpty, sources.count <= 100, Set(sources.map(\.id)).count == sources.count else {
            throw PodcastPredictionError.invalid("Keep between 1 and 100 unique episode references")
        }
        for source in sources { try source.validate() }
        guard updates.count <= 500, Set(updates.map(\.id)).count == updates.count,
              updates.allSatisfy({
                  !PodcastGlossaryText.clean($0.text).isEmpty && $0.text.count <= 5_200 &&
                  $0.date.timeIntervalSinceReferenceDate.isFinite
              }) else {
            throw PodcastPredictionError.invalid("The prediction history is invalid or too long")
        }
    }
}

public enum PodcastPredictionScope: String, CaseIterable, Sendable, Identifiable {
    case all
    case due
    case pending
    case resolved
    case archived

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .all: return "All Active"
        case .due: return "Due for Review"
        case .pending: return "Pending"
        case .resolved: return "Resolved"
        case .archived: return "Archived"
        }
    }
}

public enum PodcastPredictionSort: String, CaseIterable, Sendable, Identifiable {
    case deadline
    case recent
    case confidence

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .deadline: return "Deadline"
        case .recent: return "Recently Updated"
        case .confidence: return "Highest Confidence"
        }
    }
}

public struct PodcastPredictionFilter: Equatable, Sendable {
    public var query = ""
    public var scope: PodcastPredictionScope = .all
    public var speaker: String?
    public var topic: String?
    public var currentEpisode: UUID?
    public var sort: PodcastPredictionSort = .deadline

    public init() {}
}

public struct PodcastPredictionScore: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var total: Int
    public var correct: Int
    public var incorrect: Int
    public var pending: Int
    public var inconclusive: Int
    public var brierScore: Double?
    public var pairedSpeakerBrierScore: Double?
    public var listenerBrierScore: Double?

    public var accuracy: Double? {
        let count = correct + incorrect
        guard count > 0 else { return nil }
        return Double(correct) / Double(count)
    }

    public init(id: String, name: String, predictions: [PodcastPrediction]) {
        self.id = id
        self.name = name
        total = predictions.count
        correct = predictions.filter { $0.outcome == .correct }.count
        incorrect = predictions.filter { $0.outcome == .incorrect }.count
        pending = predictions.filter { $0.outcome == .pending }.count
        inconclusive = predictions.filter { $0.outcome == .inconclusive }.count
        brierScore = Self.average(predictions.compactMap(\.speakerBrierScore))
        let paired = predictions.filter { $0.listenerBrierScore != nil && $0.speakerBrierScore != nil }
        pairedSpeakerBrierScore = Self.average(paired.compactMap(\.speakerBrierScore))
        listenerBrierScore = Self.average(paired.compactMap(\.listenerBrierScore))
    }

    private static func average(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}

public struct PodcastPredictionState: StudyPersistedState {
    public var version: Int
    public var items: [PodcastPrediction]

    public init() {
        version = 1
        items = []
    }

    public var speakers: [String] {
        PodcastGlossaryText.unique(items.map(\.speaker)).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public var topics: [String] {
        PodcastGlossaryText.unique(items.map(\.topic)).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public func validate() throws {
        guard version == 1 else {
            throw PodcastPredictionError.invalid("This predictions file version is not supported")
        }
        guard items.count <= 10_000, Set(items.map(\.id)).count == items.count else {
            throw PodcastPredictionError.invalid("Predictions contain duplicates or too many entries")
        }
        for item in items { try item.validate() }
    }

    private func index(_ id: UUID) throws -> Int {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            throw PodcastPredictionError.invalid("This prediction no longer exists")
        }
        return index
    }

    private mutating func commit(_ next: PodcastPredictionState) throws {
        try next.validate()
        self = next
    }

    public mutating func save(_ prediction: PodcastPrediction, now: Date) throws {
        var value = prediction.normalized()
        value.updatedAt = now
        try value.validate()
        if items.contains(where: {
            $0.id != value.id &&
            PodcastGlossaryText.key($0.title) == PodcastGlossaryText.key(value.title) &&
            PodcastGlossaryText.key($0.speaker) == PodcastGlossaryText.key(value.speaker) &&
            abs($0.deadline.timeIntervalSince(value.deadline)) < 1
        }) {
            throw PodcastPredictionError.invalid("This prediction by the same speaker and deadline is already saved")
        }
        var next = self
        if let index = next.items.firstIndex(where: { $0.id == value.id }) {
            let existing = next.items[index]
            value.updates = existing.updates
            value.outcome = existing.outcome
            value.resolution = existing.resolution
            value.resolvedAt = existing.resolvedAt
            value.archived = existing.archived
            value.snoozedUntil = existing.deadline == value.deadline ? existing.snoozedUntil : nil
            if existing.confidence != value.confidence {
                value.updates.append(PodcastPredictionUpdate(
                    date: now, text: "Speaker confidence changed from \(existing.confidence)% to \(value.confidence)%"
                ))
            }
            if existing.deadline != value.deadline {
                value.updates.append(PodcastPredictionUpdate(
                    date: now, text: "Deadline changed from " + Self.dateText(existing.deadline) + " to " + Self.dateText(value.deadline)
                ))
            }
            next.items[index] = value
        } else {
            next.items.append(value)
        }
        try commit(next)
    }

    public mutating func remove(_ id: UUID) throws {
        let position = try index(id)
        var next = self
        next.items.remove(at: position)
        try commit(next)
    }

    public mutating func resolve(_ id: UUID, outcome: PodcastPredictionOutcome, resolution: String, now: Date) throws {
        let position = try index(id)
        guard outcome != .pending else {
            throw PodcastPredictionError.invalid("Choose an outcome for this prediction")
        }
        guard items[position].outcome == .pending else {
            throw PodcastPredictionError.invalid("Reopen this prediction before changing its outcome")
        }
        let text = PodcastGlossaryText.clean(resolution)
        guard !text.isEmpty else {
            throw PodcastPredictionError.invalid("Record what happened before resolving this prediction")
        }
        var next = self
        next.items[position].outcome = outcome
        next.items[position].resolution = text
        next.items[position].resolvedAt = now
        next.items[position].snoozedUntil = nil
        next.items[position].updatedAt = now
        next.items[position].updates.append(PodcastPredictionUpdate(date: now, text: "Resolved as " + outcome.title + ": " + text))
        try commit(next)
    }

    public mutating func reopen(_ id: UUID, now: Date) throws {
        let position = try index(id)
        guard items[position].outcome != .pending else {
            throw PodcastPredictionError.invalid("This prediction is already pending")
        }
        var next = self
        next.items[position].outcome = .pending
        next.items[position].resolution = ""
        next.items[position].resolvedAt = nil
        next.items[position].archived = false
        next.items[position].updatedAt = now
        next.items[position].updates.append(PodcastPredictionUpdate(date: now, text: "Reopened prediction"))
        try commit(next)
    }

    public mutating func snooze(_ id: UUID, days: Int, now: Date) throws {
        let position = try index(id)
        guard (1...365).contains(days) else {
            throw PodcastPredictionError.invalid("Snooze a review for 1 to 365 days")
        }
        guard items[position].outcome == .pending, !items[position].archived else {
            throw PodcastPredictionError.invalid("Only active pending predictions can be snoozed")
        }
        var next = self
        next.items[position].snoozedUntil = now.addingTimeInterval(Double(days) * 86_400)
        next.items[position].updatedAt = now
        next.items[position].updates.append(PodcastPredictionUpdate(date: now, text: "Snoozed review for \(days) days"))
        try commit(next)
    }

    public mutating func clearSnooze(_ id: UUID, now: Date) throws {
        let position = try index(id)
        var next = self
        next.items[position].snoozedUntil = nil
        next.items[position].updatedAt = now
        try commit(next)
    }

    public mutating func addUpdate(_ text: String, to id: UUID, now: Date) throws {
        let position = try index(id)
        let cleaned = PodcastGlossaryText.clean(text)
        guard !cleaned.isEmpty else {
            throw PodcastPredictionError.invalid("Enter an update")
        }
        var next = self
        next.items[position].updates.append(PodcastPredictionUpdate(date: now, text: cleaned))
        next.items[position].updatedAt = now
        try commit(next)
    }

    public mutating func removeUpdate(_ updateID: UUID, from id: UUID) throws {
        let position = try index(id)
        guard items[position].updates.contains(where: { $0.id == updateID }) else {
            throw PodcastPredictionError.invalid("This update no longer exists")
        }
        var next = self
        next.items[position].updates.removeAll { $0.id == updateID }
        try commit(next)
    }

    public mutating func setArchived(_ archived: Bool, for id: UUID, now: Date) throws {
        let position = try index(id)
        if archived && items[position].outcome == .pending {
            throw PodcastPredictionError.invalid("Resolve this prediction before archiving it")
        }
        var next = self
        next.items[position].archived = archived
        next.items[position].updatedAt = now
        try commit(next)
    }

    @discardableResult
    public mutating func archiveResolved(now: Date) throws -> Int {
        var next = self
        var count = 0
        for index in next.items.indices where !next.items[index].archived && next.items[index].outcome != .pending {
            next.items[index].archived = true
            next.items[index].updatedAt = now
            count += 1
        }
        try commit(next)
        return count
    }

    @discardableResult
    public mutating func renameSpeaker(_ speaker: String, to replacement: String, now: Date) throws -> Int {
        let name = PodcastGlossaryText.clean(replacement)
        guard !name.isEmpty, name.count <= 200 else {
            throw PodcastPredictionError.invalid("Enter a speaker name of up to 200 characters")
        }
        var next = self
        var count = 0
        for index in next.items.indices where PodcastGlossaryText.key(next.items[index].speaker) == PodcastGlossaryText.key(speaker) {
            next.items[index].speaker = name
            next.items[index].updatedAt = now
            count += 1
        }
        guard count > 0 else {
            throw PodcastPredictionError.invalid("No predictions match this speaker")
        }
        try commit(next)
        return count
    }

    public func due(at now: Date) -> [PodcastPrediction] {
        items.filter { $0.isDue(at: now) }.sorted { $0.deadline < $1.deadline }
    }

    public func filtered(_ filter: PodcastPredictionFilter, now: Date) -> [PodcastPrediction] {
        let terms = PodcastGlossaryText.key(filter.query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return items.filter { item in
            switch filter.scope {
            case .all:
                if item.archived { return false }
            case .due:
                if !item.isDue(at: now) { return false }
            case .pending:
                if item.archived || item.outcome != .pending { return false }
            case .resolved:
                if item.archived || item.outcome == .pending { return false }
            case .archived:
                if !item.archived { return false }
            }
            if let speaker = filter.speaker, PodcastGlossaryText.key(speaker) != PodcastGlossaryText.key(item.speaker) { return false }
            if let topic = filter.topic, PodcastGlossaryText.key(topic) != PodcastGlossaryText.key(item.topic) { return false }
            if let episode = filter.currentEpisode, !item.sources.contains(where: { $0.trackID == episode }) { return false }
            let text = PodcastGlossaryText.key(
                ([item.title, item.speaker, item.topic, item.notes, item.resolution] +
                 item.sources.flatMap { [$0.episodeTitle, $0.show] } + item.updates.map(\.text)).joined(separator: " ")
            )
            return terms.allSatisfy { text.contains($0) }
        }.sorted { a, b in
            switch filter.sort {
            case .deadline:
                if a.deadline != b.deadline { return a.deadline < b.deadline }
            case .recent:
                if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            case .confidence:
                if a.confidence != b.confidence { return a.confidence > b.confidence }
            }
            return a.id.uuidString < b.id.uuidString
        }
    }

    public var speakerScores: [PodcastPredictionScore] {
        let groups = Dictionary(grouping: items, by: { PodcastGlossaryText.key($0.speaker) })
        return groups.map { key, values in
            PodcastPredictionScore(id: key, name: values[0].speaker, predictions: values)
        }.sorted {
            let a = $0.correct + $0.incorrect
            let b = $1.correct + $1.incorrect
            if a != b { return a > b }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    public var topicScores: [PodcastPredictionScore] {
        let groups = Dictionary(grouping: items, by: {
            let key = PodcastGlossaryText.key($0.topic)
            return key.isEmpty ? "" : key
        })
        return groups.map { key, values in
            PodcastPredictionScore(id: key, name: key.isEmpty ? "No Topic" : values[0].topic, predictions: values)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    public static func markdown(_ predictions: [PodcastPrediction]) -> String {
        var lines = ["# Podcast Predictions", ""]
        for item in predictions {
            lines.append("## " + PodcastGlossaryText.markdown(item.title.components(separatedBy: .newlines).joined(separator: " ")))
            lines.append("")
            lines.append("- Speaker: " + PodcastGlossaryText.markdown(item.speaker))
            if !item.topic.isEmpty { lines.append("- Topic: " + PodcastGlossaryText.markdown(item.topic)) }
            lines.append("- Speaker confidence: \(item.confidence)%")
            if let listener = item.listenerConfidence { lines.append("- My confidence: \(listener)%") }
            lines.append("- Deadline: " + dateText(item.deadline))
            lines.append("- Outcome: " + item.outcome.title)
            if !item.resolution.isEmpty { lines.append("- Result: " + PodcastGlossaryText.markdown(item.resolution)) }
            if !item.notes.isEmpty { lines.append("- Notes: " + PodcastGlossaryText.markdown(item.notes)) }
            for source in item.sources {
                lines.append("- Heard in " + PodcastGlossaryText.markdown(source.episodeTitle) + " at " + PodcastGlossaryText.timestamp(source.timestamp))
            }
            for update in item.updates {
                lines.append("- " + dateText(update.date) + ": " + PodcastGlossaryText.markdown(update.text))
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public static func csv(_ predictions: [PodcastPrediction]) -> String {
        var rows = [["Prediction", "Speaker", "Topic", "Speaker Confidence", "My Confidence", "Deadline", "Outcome", "Result", "Archived"]]
        for item in predictions {
            rows.append([
                item.title, item.speaker, item.topic, String(item.confidence),
                item.listenerConfidence.map { String($0) } ?? "",
                dateText(item.deadline), item.outcome.title, item.resolution,
                item.archived ? "Yes" : "No"
            ])
        }
        return rows.map { $0.map(PodcastGlossaryText.csv).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
}
