import Foundation

public enum PodcastGlossaryError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum PodcastGlossaryText {
    public static func clean(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func key(_ value: String) -> String {
        clean(value).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func tags(_ value: String) -> [String] {
        unique(value.components(separatedBy: ","))
    }

    public static func unique(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for value in values {
            let cleaned = clean(value)
            if !cleaned.isEmpty && seen.insert(key(cleaned)).inserted {
                result.append(cleaned)
            }
        }
        return result
    }

    public static func timestamp(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0, seconds <= 1_000_000 else { return "0:00" }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let remainder = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%d:%02d", minutes, remainder)
    }

    public static func parseTimestamp(_ value: String) throws -> TimeInterval {
        let parts = clean(value).split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard (1...3).contains(parts.count) else {
            throw PodcastGlossaryError.invalid("Enter a time such as 90, 1:30 or 1:02:03")
        }
        var total = 0.0
        for (index, part) in parts.enumerated() {
            let allowed = CharacterSet(charactersIn: "0123456789.")
            guard !part.isEmpty, part.unicodeScalars.allSatisfy({ allowed.contains($0) }),
                  let number = Double(part), number.isFinite, number >= 0 else {
                throw PodcastGlossaryError.invalid("Enter a valid timestamp")
            }
            if index < parts.count - 1 && part.contains(".") {
                throw PodcastGlossaryError.invalid("Only seconds can contain a decimal point")
            }
            if index > 0 && number >= 60 {
                throw PodcastGlossaryError.invalid("Minutes and seconds after a colon must be below 60")
            }
            total = total * 60 + number
        }
        guard total.isFinite, total <= 1_000_000 else {
            throw PodcastGlossaryError.invalid("The timestamp is too large")
        }
        return total
    }

    public static func show(for track: AudioTrack) -> String {
        clean(track.album ?? track.artist ?? "Unknown Show")
    }

    public static func markdown(_ value: String) -> String {
        var result = ""
        for character in value {
            if "\\`*_{}[]<>#|".contains(character) {
                result.append("\\")
            }
            result.append(character)
        }
        return result
    }

    public static func csv(_ value: String) -> String {
        var safe = value
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = trimmed.first, "=+-@".contains(first) {
            safe = "'" + value
        } else if value.hasPrefix("\t") || value.hasPrefix("\r") || value.hasPrefix("\n") {
            safe = "'" + value
        }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

public struct PodcastGlossarySource: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var trackID: UUID
    public var episodeTitle: String
    public var show: String
    public var timestamp: TimeInterval

    public init(id: UUID = UUID(), trackID: UUID, episodeTitle: String, show: String, timestamp: TimeInterval) {
        self.id = id
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.show = show
        self.timestamp = timestamp
    }

    public init(track: AudioTrack, timestamp: TimeInterval) throws {
        guard timestamp.isFinite, timestamp >= 0, timestamp <= 1_000_000 else {
            throw PodcastGlossaryError.invalid("Enter a valid timestamp")
        }
        guard track.duration == 0 || timestamp <= track.duration else {
            throw PodcastGlossaryError.invalid("The timestamp is beyond the end of this episode")
        }
        self.init(trackID: track.id, episodeTitle: track.title, show: PodcastGlossaryText.show(for: track), timestamp: timestamp)
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(episodeTitle).isEmpty, episodeTitle.count <= 1_000,
              show.count <= 1_000, timestamp.isFinite, timestamp >= 0, timestamp <= 1_000_000 else {
            throw PodcastGlossaryError.invalid("An episode reference is invalid")
        }
    }
}

public enum PodcastGlossaryCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case term
    case person
    case place
    case organization
    case acronym

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .term: return "Term"
        case .person: return "Person"
        case .place: return "Place"
        case .organization: return "Organization"
        case .acronym: return "Acronym"
        }
    }
}

public struct PodcastGlossaryEntry: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var term: String
    public var phonetic: String
    public var definition: String
    public var context: String
    public var language: String
    public var category: PodcastGlossaryCategory
    public var shows: [String]
    public var sources: [PodcastGlossarySource]
    public var favorite: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        term: String = "",
        phonetic: String = "",
        definition: String = "",
        context: String = "",
        language: String = "en-US",
        category: PodcastGlossaryCategory = .term,
        shows: [String] = [],
        sources: [PodcastGlossarySource] = [],
        favorite: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.term = term
        self.phonetic = phonetic
        self.definition = definition
        self.context = context
        self.language = language
        self.category = category
        self.shows = shows
        self.sources = sources
        self.favorite = favorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    public var allShows: [String] {
        PodcastGlossaryText.unique(shows + sources.map(\.show).filter { !PodcastGlossaryText.clean($0).isEmpty })
    }

    public func normalized() -> PodcastGlossaryEntry {
        var result = self
        result.term = PodcastGlossaryText.clean(term)
        result.phonetic = PodcastGlossaryText.clean(phonetic)
        result.definition = PodcastGlossaryText.clean(definition)
        result.context = PodcastGlossaryText.clean(context)
        result.language = PodcastGlossaryText.clean(language)
        result.shows = PodcastGlossaryText.unique(shows)
        return result
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(term).isEmpty, term.count <= 200 else {
            throw PodcastGlossaryError.invalid("Enter a term of up to 200 characters")
        }
        guard !PodcastGlossaryText.clean(definition).isEmpty, definition.count <= 5_000 else {
            throw PodcastGlossaryError.invalid("Enter a definition of up to 5,000 characters")
        }
        guard phonetic.count <= 300, context.count <= 5_000 else {
            throw PodcastGlossaryError.invalid("The pronunciation or context is too long")
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        guard !language.isEmpty, language.count <= 20,
              language.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw PodcastGlossaryError.invalid("Enter a language code such as en-US or ja-JP")
        }
        guard shows.count <= 100, shows.allSatisfy({ !PodcastGlossaryText.clean($0).isEmpty && $0.count <= 1_000 }),
              Set(shows.map(PodcastGlossaryText.key)).count == shows.count else {
            throw PodcastGlossaryError.invalid("Show tags must be unique and cannot be empty")
        }
        guard sources.count <= 200, Set(sources.map(\.id)).count == sources.count else {
            throw PodcastGlossaryError.invalid("Episode references are duplicated or exceed 200")
        }
        for source in sources { try source.validate() }
        guard createdAt.timeIntervalSinceReferenceDate.isFinite,
              updatedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw PodcastGlossaryError.invalid("The glossary entry has an invalid date")
        }
    }
}

public enum PodcastGlossarySort: String, CaseIterable, Sendable, Identifiable {
    case alphabetical
    case recent
    case references

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .alphabetical: return "Alphabetical"
        case .recent: return "Recently Updated"
        case .references: return "Most References"
        }
    }
}

public struct PodcastGlossaryFilter: Equatable, Sendable {
    public var query: String
    public var show: String?
    public var category: PodcastGlossaryCategory?
    public var favoritesOnly: Bool
    public var missingPronunciation: Bool
    public var trackID: UUID?
    public var sort: PodcastGlossarySort

    public init(query: String = "", show: String? = nil, category: PodcastGlossaryCategory? = nil, favoritesOnly: Bool = false, missingPronunciation: Bool = false, trackID: UUID? = nil, sort: PodcastGlossarySort = .alphabetical) {
        self.query = query
        self.show = show
        self.category = category
        self.favoritesOnly = favoritesOnly
        self.missingPronunciation = missingPronunciation
        self.trackID = trackID
        self.sort = sort
    }
}

public struct PodcastGlossaryImportResult: Equatable, Sendable {
    public let added: Int
    public let skipped: Int

    public init(added: Int, skipped: Int) {
        self.added = added
        self.skipped = skipped
    }
}

public struct PodcastGlossaryState: StudyPersistedState {
    public var version: Int
    public var entries: [PodcastGlossaryEntry]

    public init() {
        version = 1
        entries = []
    }

    public var shows: [String] {
        PodcastGlossaryText.unique(entries.flatMap(\.allShows)).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    public func validate() throws {
        guard version == 1 else {
            throw PodcastGlossaryError.invalid("This glossary version is not supported")
        }
        guard entries.count <= 10_000, Set(entries.map(\.id)).count == entries.count else {
            throw PodcastGlossaryError.invalid("The glossary contains duplicate entries or too many entries")
        }
        for entry in entries { try entry.validate() }
    }

    public func duplicate(of entry: PodcastGlossaryEntry) -> PodcastGlossaryEntry? {
        let term = PodcastGlossaryText.key(entry.term)
        let language = PodcastGlossaryText.key(entry.language)
        return entries.first {
            $0.id != entry.id &&
            PodcastGlossaryText.key($0.term) == term &&
            PodcastGlossaryText.key($0.language) == language
        }
    }

    public mutating func upsert(_ entry: PodcastGlossaryEntry, now: Date) throws {
        var value = entry.normalized()
        value.updatedAt = now
        try value.validate()
        if let existing = duplicate(of: value) {
            throw PodcastGlossaryError.invalid("\(existing.term) is already in the glossary. Edit that entry or add this moment to it")
        }
        var next = self
        if let index = next.entries.firstIndex(where: { $0.id == value.id }) {
            next.entries[index] = value
        } else {
            next.entries.append(value)
        }
        try next.validate()
        self = next
    }

    public mutating func remove(_ id: UUID) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw PodcastGlossaryError.invalid("The glossary entry no longer exists")
        }
        entries.remove(at: index)
    }

    public mutating func addSource(_ source: PodcastGlossarySource, to id: UUID, now: Date) throws {
        try source.validate()
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw PodcastGlossaryError.invalid("The glossary entry no longer exists")
        }
        if entries[index].sources.contains(where: { $0.trackID == source.trackID && abs($0.timestamp - source.timestamp) < 1 }) {
            throw PodcastGlossaryError.invalid("This moment is already linked to the glossary entry")
        }
        var value = entries[index]
        value.sources.append(source)
        value.sources.sort {
            if $0.episodeTitle == $1.episodeTitle { return $0.timestamp < $1.timestamp }
            return $0.episodeTitle.localizedCaseInsensitiveCompare($1.episodeTitle) == .orderedAscending
        }
        value.updatedAt = now
        try value.validate()
        entries[index] = value
    }

    public mutating func removeSource(_ sourceID: UUID, from id: UUID, now: Date) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }),
              let sourceIndex = entries[index].sources.firstIndex(where: { $0.id == sourceID }) else {
            throw PodcastGlossaryError.invalid("The episode reference no longer exists")
        }
        entries[index].sources.remove(at: sourceIndex)
        entries[index].updatedAt = now
    }

    public mutating func merge(_ sourceID: UUID, into targetID: UUID, now: Date) throws {
        guard sourceID != targetID else {
            throw PodcastGlossaryError.invalid("Choose two different glossary entries")
        }
        guard let targetIndex = entries.firstIndex(where: { $0.id == targetID }),
              let source = entries.first(where: { $0.id == sourceID }) else {
            throw PodcastGlossaryError.invalid("One of the glossary entries no longer exists")
        }
        var target = entries[targetIndex]
        if target.phonetic.isEmpty { target.phonetic = source.phonetic }
        if PodcastGlossaryText.key(target.definition) != PodcastGlossaryText.key(source.definition) {
            target.definition += "\n\n" + source.term + ": " + source.definition
        }
        if !source.context.isEmpty && PodcastGlossaryText.key(target.context) != PodcastGlossaryText.key(source.context) {
            target.context = target.context.isEmpty ? source.context : target.context + "\n\n" + source.context
        }
        target.shows = PodcastGlossaryText.unique(target.shows + source.shows)
        for reference in source.sources {
            if !target.sources.contains(where: { $0.trackID == reference.trackID && abs($0.timestamp - reference.timestamp) < 1 }) {
                var copy = reference
                if target.sources.contains(where: { $0.id == reference.id }) {
                    copy = PodcastGlossarySource(trackID: reference.trackID, episodeTitle: reference.episodeTitle, show: reference.show, timestamp: reference.timestamp)
                }
                target.sources.append(copy)
            }
        }
        target.favorite = target.favorite || source.favorite
        target.updatedAt = now
        try target.validate()
        entries[targetIndex] = target
        entries.removeAll { $0.id == sourceID }
    }

    public func filtered(_ filter: PodcastGlossaryFilter) -> [PodcastGlossaryEntry] {
        let words = PodcastGlossaryText.key(filter.query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let result = entries.filter { entry in
            if let show = filter.show, !entry.allShows.contains(where: { PodcastGlossaryText.key($0) == PodcastGlossaryText.key(show) }) {
                return false
            }
            if let category = filter.category, entry.category != category { return false }
            if filter.favoritesOnly && !entry.favorite { return false }
            if filter.missingPronunciation && !entry.phonetic.isEmpty { return false }
            if let trackID = filter.trackID, !entry.sources.contains(where: { $0.trackID == trackID }) { return false }
            let haystack = PodcastGlossaryText.key(
                ([entry.term, entry.phonetic, entry.definition, entry.context, entry.language, entry.category.title] +
                 entry.allShows + entry.sources.map(\.episodeTitle)).joined(separator: "\n")
            )
            return words.allSatisfy { haystack.contains($0) }
        }
        return result.sorted { left, right in
            if left.favorite != right.favorite { return left.favorite }
            switch filter.sort {
            case .recent:
                if left.updatedAt != right.updatedAt { return left.updatedAt > right.updatedAt }
            case .references:
                if left.sources.count != right.sources.count { return left.sources.count > right.sources.count }
            case .alphabetical:
                break
            }
            let order = left.term.localizedCaseInsensitiveCompare(right.term)
            if order != .orderedSame { return order == .orderedAscending }
            return left.id.uuidString < right.id.uuidString
        }
    }

    public mutating func importBackup(_ data: Data) throws -> PodcastGlossaryImportResult {
        guard data.count <= 20_000_000 else {
            throw PodcastGlossaryError.invalid("The glossary backup is larger than 20 MB")
        }
        let incoming: PodcastGlossaryState
        do {
            incoming = try JSONDecoder().decode(PodcastGlossaryState.self, from: data)
        } catch {
            throw PodcastGlossaryError.invalid("This file is not a valid glossary backup")
        }
        try incoming.validate()
        var next = self
        var added = 0
        var skipped = 0
        for entry in incoming.entries {
            if next.entries.contains(where: { $0.id == entry.id }) || next.duplicate(of: entry) != nil {
                skipped += 1
            } else {
                next.entries.append(entry.normalized())
                added += 1
            }
        }
        try next.validate()
        self = next
        return PodcastGlossaryImportResult(added: added, skipped: skipped)
    }

    public func backup() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func markdown(_ entries: [PodcastGlossaryEntry]) -> String {
        var lines = ["# Podcast Glossary", ""]
        for entry in entries {
            let term = PodcastGlossaryText.markdown(entry.term.components(separatedBy: .newlines).joined(separator: " "))
            lines.append("## " + term)
            lines.append("")
            if !entry.phonetic.isEmpty {
                lines.append("Pronunciation: " + PodcastGlossaryText.markdown(entry.phonetic))
                lines.append("")
            }
            lines.append("Category: " + entry.category.title + " | Language: " + entry.language)
            lines.append("")
            lines.append(PodcastGlossaryText.markdown(entry.definition))
            lines.append("")
            if !entry.context.isEmpty {
                lines.append("Context: " + PodcastGlossaryText.markdown(entry.context))
                lines.append("")
            }
            if !entry.allShows.isEmpty {
                lines.append("Shows: " + entry.allShows.map(PodcastGlossaryText.markdown).joined(separator: ", "))
                lines.append("")
            }
            for source in entry.sources {
                lines.append("- " + PodcastGlossaryText.markdown(source.episodeTitle) + " at " + PodcastGlossaryText.timestamp(source.timestamp))
            }
            if !entry.sources.isEmpty { lines.append("") }
        }
        return lines.joined(separator: "\n")
    }

    public static func csv(_ entries: [PodcastGlossaryEntry]) -> String {
        var rows = [["Term", "Pronunciation", "Definition", "Context", "Category", "Language", "Shows", "Episodes", "Favorite"]]
        for entry in entries {
            let references = entry.sources.map {
                $0.episodeTitle + " @ " + PodcastGlossaryText.timestamp($0.timestamp)
            }.joined(separator: "; ")
            rows.append([
                entry.term, entry.phonetic, entry.definition, entry.context,
                entry.category.title, entry.language, entry.allShows.joined(separator: "; "),
                references, entry.favorite ? "Yes" : "No"
            ])
        }
        return rows.map { $0.map(PodcastGlossaryText.csv).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
}
