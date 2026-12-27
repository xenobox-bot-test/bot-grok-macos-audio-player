import Foundation

public enum PodcastTimelineError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

enum PodcastTimelineRegex {
    static func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text))
    }

    static func value(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        guard index < match.numberOfRanges else { return nil }
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange])
    }

    static func first(_ pattern: String, in text: String) -> [String?]? {
        guard let match = matches(pattern, in: text).first else { return nil }
        return (0..<match.numberOfRanges).map { value(match, $0, in: text) }
    }
}

public struct PodcastHistoricalDate: Codable, Equatable, Hashable, Sendable {
    public var year: Int
    public var month: Int?
    public var day: Int?
    public var isDecade: Bool

    public init(year: Int, month: Int? = nil, day: Int? = nil, isDecade: Bool = false) {
        self.year = year
        self.month = month
        self.day = day
        self.isDecade = isDecade
    }

    static let months = [
        "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december"
    ]

    static let monthPattern = "(?:january|february|march|april|may|june|july|august|september|october|november|december)"

    public static func parse(_ input: String) throws -> PodcastHistoricalDate {
        let text = PodcastGlossaryText.clean(input)
        let result = try decoded(text)
        try result.validate()
        return result
    }

    private static func decoded(_ text: String) throws -> PodcastHistoricalDate {
        func number(_ values: [String?], _ index: Int) -> Int? {
            guard index < values.count, let value = values[index] else { return nil }
            return Int(value)
        }
        func monthNumber(_ value: String?) -> Int? {
            guard let value, let index = months.firstIndex(of: value.lowercased()) else { return nil }
            return index + 1
        }
        let invalid = PodcastTimelineError.invalid("Enter a date such as 1969, 1969-07, 1969-07-20, 1960s or 44 BCE")

        if let m = PodcastTimelineRegex.first("^([0-9]{1,4})s$", in: text), let year = number(m, 1) {
            return PodcastHistoricalDate(year: year, isDecade: true)
        }
        if let m = PodcastTimelineRegex.first("^(?:기원전\\s*)?([0-9]{1,4})(?:년(?:\\s*([0-9]{1,2})월(?:\\s*([0-9]{1,2})일)?)?|\\s*년)?$", in: text),
           let year = number(m, 1), year > 0 {
            return PodcastHistoricalDate(year: text.hasPrefix("기원전") ? -year : year, month: number(m, 2), day: number(m, 3))
        }
        if let m = PodcastTimelineRegex.first("^([0-9]{1,4})-([0-9]{1,2})(?:-([0-9]{1,2}))?$", in: text),
           let year = number(m, 1) {
            return PodcastHistoricalDate(year: year, month: number(m, 2), day: number(m, 3))
        }
        if let m = PodcastTimelineRegex.first("^([0-9]{1,4})\\s*(BCE|BC|CE|AD)$", in: text),
           let year = number(m, 1), year > 0 {
            let suffix = (m[2] ?? "").uppercased()
            return PodcastHistoricalDate(year: suffix == "BC" || suffix == "BCE" ? -year : year)
        }
        if let m = PodcastTimelineRegex.first("^(" + monthPattern + ")\\s+(?:([0-9]{1,2})(?:st|nd|rd|th)?,?\\s+)?([0-9]{1,4})$", in: text),
           let year = number(m, 3) {
            return PodcastHistoricalDate(year: year, month: monthNumber(m[1]), day: number(m, 2))
        }
        if let m = PodcastTimelineRegex.first("^([0-9]{1,2})(?:st|nd|rd|th)?\\s+(" + monthPattern + "),?\\s+([0-9]{1,4})$", in: text),
           let year = number(m, 3) {
            return PodcastHistoricalDate(year: year, month: monthNumber(m[2]), day: number(m, 1))
        }
        throw invalid
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 4, 6, 9, 11:
            return 30
        case 2:
            let astronomical = year < 0 ? year + 1 : year
            let leap = astronomical % 4 == 0 && (astronomical % 100 != 0 || astronomical % 400 == 0)
            return leap ? 29 : 28
        default:
            return 31
        }
    }

    public func validate() throws {
        guard year != 0, (-9_999...9_999).contains(year) else {
            throw PodcastTimelineError.invalid("Enter a year from 1 to 9999, optionally followed by BCE")
        }
        if year < 0 && (month != nil || day != nil) {
            throw PodcastTimelineError.invalid("Enter a BCE date as a year, such as 44 BCE")
        }
        if isDecade {
            guard year > 0, year % 10 == 0, month == nil, day == nil else {
                throw PodcastTimelineError.invalid("Enter a decade such as 1960s")
            }
        }
        if let month {
            guard (1...12).contains(month) else {
                throw PodcastTimelineError.invalid("The month must be from 1 to 12")
            }
            if let day {
                guard day >= 1, day <= Self.daysInMonth(year: year, month: month) else {
                    throw PodcastTimelineError.invalid("This day does not exist in the selected month")
                }
            }
        } else if day != nil {
            throw PodcastTimelineError.invalid("A day requires a month")
        }
    }

    public var text: String {
        if year < 0 { return "\(-year) BCE" }
        if isDecade { return "\(year)s" }
        var result = String(format: "%04d", year)
        if let month {
            result += String(format: "-%02d", month)
            if let day { result += String(format: "-%02d", day) }
        }
        return result
    }

    static func point(_ year: Int, _ month: Int, _ day: Int) -> Int {
        year * 10_000 + month * 100 + day
    }

    public var lower: Int {
        Self.point(year, month ?? 1, day ?? 1)
    }

    public var upper: Int {
        let lastYear = isDecade ? year + 9 : year
        let lastMonth = month ?? 12
        return Self.point(lastYear, lastMonth, day ?? Self.daysInMonth(year: lastYear, month: lastMonth))
    }

    public func isCompatible(with other: PodcastHistoricalDate) -> Bool {
        lower <= other.upper && other.lower <= upper
    }

    public var century: Int {
        let absolute = abs(year)
        let value = (absolute - 1) / 100 + 1
        return year < 0 ? -value : value
    }

    public static func centuryTitle(_ century: Int) -> String {
        let value = abs(century)
        let suffix: String
        if (11...13).contains(value % 100) {
            suffix = "th"
        } else {
            switch value % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(value)\(suffix) century" + (century < 0 ? " BCE" : "")
    }
}

public enum PodcastTimelineKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case event
    case person
    case period

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .event: return "Event"
        case .person: return "Person"
        case .period: return "Period"
        }
    }

    public var systemImage: String {
        switch self {
        case .event: return "circle.fill"
        case .person: return "person.fill"
        case .period: return "arrow.left.and.right"
        }
    }
}

public struct PodcastTimelineEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var kind: PodcastTimelineKind
    public var title: String
    public var start: PodcastHistoricalDate?
    public var end: PodcastHistoricalDate?
    public var people: [String]
    public var place: String
    public var notes: String
    public var source: PodcastGlossarySource

    public init(id: UUID = UUID(), kind: PodcastTimelineKind = .event, title: String = "", start: PodcastHistoricalDate? = nil, end: PodcastHistoricalDate? = nil, people: [String] = [], place: String = "", notes: String = "", source: PodcastGlossarySource) {
        self.id = id
        self.kind = kind
        self.title = title
        self.start = start
        self.end = end
        self.people = people
        self.place = place
        self.notes = notes
        self.source = source
    }

    public var eventKey: String {
        PodcastTimelineText.key(title)
    }

    public var dateText: String {
        guard let start else { return "Undated" }
        if let end { return "\(start.text) to \(end.text)" }
        return start.text
    }

    public var allPeople: [String] {
        PodcastGlossaryText.unique(kind == .person ? [title] + people : people)
    }

    public func cleaned() throws -> PodcastTimelineEntry {
        var result = self
        result.title = PodcastGlossaryText.clean(title)
        result.people = PodcastGlossaryText.unique(people)
        result.place = PodcastGlossaryText.clean(place)
        result.notes = PodcastGlossaryText.clean(notes)
        try result.validate()
        return result
    }

    public func validate() throws {
        try source.validate()
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 300 else {
            throw PodcastTimelineError.invalid("Enter an event or person name of up to 300 characters")
        }
        guard people.count <= 30, people.allSatisfy({ !PodcastGlossaryText.clean($0).isEmpty && $0.count <= 120 }),
              Set(people.map(PodcastTimelineText.key)).count == people.count else {
            throw PodcastTimelineError.invalid("Enter up to 30 different people, each with a name of up to 120 characters")
        }
        guard place.count <= 200, notes.count <= 3_000 else {
            throw PodcastTimelineError.invalid("The place or notes are too long")
        }
        try start?.validate()
        try end?.validate()
        if let end {
            guard let start else {
                throw PodcastTimelineError.invalid("Enter a start date before adding an end date")
            }
            guard end.upper >= start.lower, end.lower >= start.lower || start.isCompatible(with: end) else {
                throw PodcastTimelineError.invalid("The end date cannot be before the start date")
            }
        }
        if kind == .period && end == nil {
            throw PodcastTimelineError.invalid("Enter an end date for this period")
        }
    }

    public func conflicts(with other: PodcastTimelineEntry) -> Bool {
        guard id != other.id, eventKey == other.eventKey, let start, let otherStart = other.start else { return false }
        if !start.isCompatible(with: otherStart) { return true }
        if let end, let otherEnd = other.end, !end.isCompatible(with: otherEnd) { return true }
        return false
    }
}

public enum PodcastTimelineText {
    public static func key(_ value: String) -> String {
        PodcastGlossaryText.key(value).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

public struct PodcastTimelineEra: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var startYear: Int
    public var endYear: Int

    public init(id: UUID = UUID(), name: String, startYear: Int, endYear: Int) {
        self.id = id
        self.name = name
        self.startYear = startYear
        self.endYear = endYear
    }

    public var rangeText: String {
        "\(PodcastHistoricalDate(year: startYear).text) to \(PodcastHistoricalDate(year: endYear).text)"
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(name).isEmpty, name.count <= 120 else {
            throw PodcastTimelineError.invalid("Enter an era name of up to 120 characters")
        }
        try PodcastHistoricalDate(year: startYear).validate()
        try PodcastHistoricalDate(year: endYear).validate()
        guard startYear <= endYear else {
            throw PodcastTimelineError.invalid("The era must end in or after the year it starts")
        }
    }

    public func contains(_ entry: PodcastTimelineEntry) -> Bool {
        guard let start = entry.start else { return false }
        let lower = PodcastHistoricalDate.point(startYear, 1, 1)
        let upper = PodcastHistoricalDate.point(endYear, 12, 31)
        let entryUpper = (entry.end ?? start).upper
        return start.lower <= upper && lower <= entryUpper
    }

    public static let standard: [PodcastTimelineEra] = [
        PodcastTimelineEra(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Ancient history", startYear: -9_999, endYear: 499),
        PodcastTimelineEra(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Middle Ages", startYear: 500, endYear: 1_499),
        PodcastTimelineEra(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Early modern period", startYear: 1_500, endYear: 1_799),
        PodcastTimelineEra(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, name: "19th century", startYear: 1_800, endYear: 1_899),
        PodcastTimelineEra(id: UUID(uuidString: "00000000-0000-0000-0000-000000000005")!, name: "20th century", startYear: 1_900, endYear: 1_999),
        PodcastTimelineEra(id: UUID(uuidString: "00000000-0000-0000-0000-000000000006")!, name: "21st century", startYear: 2_000, endYear: 2_099)
    ]
}

public struct PodcastTimelineConflict: Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let title: String
    public let entries: [PodcastTimelineEntry]
}

public struct PodcastTimelineDismissal: Codable, Equatable, Sendable {
    public var key: String
    public var entries: [PodcastTimelineEntry]

    public init(key: String, entries: [PodcastTimelineEntry]) {
        self.key = key
        self.entries = entries
    }
}

public struct PodcastTimelineEpisode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
}

public struct PodcastTimelineFilter: Equatable, Sendable {
    public var search = ""
    public var person: String?
    public var eraID: UUID?
    public var episodeID: UUID?
    public var kind: PodcastTimelineKind?
    public var conflictsOnly = false
    public var newestFirst = false

    public init() {}

    public var isActive: Bool {
        !PodcastGlossaryText.clean(search).isEmpty || person != nil || eraID != nil ||
            episodeID != nil || kind != nil || conflictsOnly
    }
}

public struct PodcastTimelineGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let entries: [PodcastTimelineEntry]
}

public struct PodcastTimelineSuggestion: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var entry: PodcastTimelineEntry
    public let detectedText: String

    public init(id: UUID = UUID(), entry: PodcastTimelineEntry, detectedText: String) {
        self.id = id
        self.entry = entry
        self.detectedText = detectedText
    }
}

public struct PodcastTimeline: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var summary: String
    public let createdAt: Date
    public var entries: [PodcastTimelineEntry]
    public var eras: [PodcastTimelineEra]
    public var dismissals: [PodcastTimelineDismissal]

    public init(id: UUID = UUID(), title: String, summary: String = "", createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.summary = summary
        self.createdAt = createdAt
        self.entries = []
        self.eras = []
        self.dismissals = []
    }

    public var allEras: [PodcastTimelineEra] {
        eras + PodcastTimelineEra.standard
    }

    public var people: [String] {
        PodcastGlossaryText.unique(entries.flatMap { $0.allPeople }).sorted {
            PodcastTimelineText.key($0) < PodcastTimelineText.key($1)
        }
    }

    public var episodes: [PodcastTimelineEpisode] {
        var seen: Set<UUID> = []
        var result: [PodcastTimelineEpisode] = []
        for entry in entries where seen.insert(entry.source.trackID).inserted {
            result.append(PodcastTimelineEpisode(id: entry.source.trackID, title: entry.source.episodeTitle))
        }
        return result.sorted {
            let a = PodcastTimelineText.key($0.title)
            let b = PodcastTimelineText.key($1.title)
            if a != b { return a < b }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    public var detectedConflicts: [PodcastTimelineConflict] {
        var order: [String] = []
        var grouped: [String: [PodcastTimelineEntry]] = [:]
        for entry in entries where entry.start != nil {
            let key = entry.eventKey
            if grouped[key] == nil { order.append(key) }
            grouped[key, default: []].append(entry)
        }
        var result: [PodcastTimelineConflict] = []
        for key in order {
            guard let group = grouped[key], group.count > 1 else { continue }
            var conflicting: Set<UUID> = []
            for i in group.indices {
                for j in group.indices where j > i {
                    if group[i].conflicts(with: group[j]) {
                        conflicting.insert(group[i].id)
                        conflicting.insert(group[j].id)
                    }
                }
            }
            if !conflicting.isEmpty, let first = group.first {
                result.append(PodcastTimelineConflict(key: key, title: first.title, entries: group.filter { conflicting.contains($0.id) }))
            }
        }
        return result
    }

    public var conflicts: [PodcastTimelineConflict] {
        detectedConflicts.filter { conflict in
            !dismissals.contains { $0.key == conflict.key && $0.entries == conflict.entries }
        }
    }

    public func filtered(_ filter: PodcastTimelineFilter) -> [PodcastTimelineEntry] {
        let query = PodcastTimelineText.key(filter.search)
        let era = filter.eraID.flatMap { id in allEras.first { $0.id == id } }
        let conflicting = Set(conflicts.flatMap { $0.entries.map { $0.id } })
        let matches = entries.enumerated().filter { _, entry in
            if let person = filter.person,
               !entry.allPeople.contains(where: { PodcastTimelineText.key($0) == PodcastTimelineText.key(person) }) {
                return false
            }
            if filter.eraID != nil {
                guard let era, era.contains(entry) else { return false }
            }
            if let episode = filter.episodeID, entry.source.trackID != episode { return false }
            if let kind = filter.kind, entry.kind != kind { return false }
            if filter.conflictsOnly && !conflicting.contains(entry.id) { return false }
            guard !query.isEmpty else { return true }
            let fields = [entry.title, entry.place, entry.notes, entry.dateText, entry.source.episodeTitle, entry.source.show] + entry.people
            return fields.contains { PodcastTimelineText.key($0).contains(query) }
        }
        return matches.sorted { left, right in
            switch (left.element.start, right.element.start) {
            case let (a?, b?):
                if a.lower != b.lower {
                    return filter.newestFirst ? a.lower > b.lower : a.lower < b.lower
                }
                if a.upper != b.upper {
                    return filter.newestFirst ? a.upper < b.upper : a.upper > b.upper
                }
            case (nil, _?):
                return false
            case (_?, nil):
                return true
            case (nil, nil):
                break
            }
            return left.offset < right.offset
        }.map { $0.element }
    }

    public func groups(_ filter: PodcastTimelineFilter) -> [PodcastTimelineGroup] {
        var result: [PodcastTimelineGroup] = []
        var currentID: String?
        var currentTitle = ""
        var current: [PodcastTimelineEntry] = []
        for entry in filtered(filter) {
            let id = entry.start.map { String($0.century) } ?? "undated"
            let title = entry.start.map { PodcastHistoricalDate.centuryTitle($0.century) } ?? "Undated"
            if let currentID, currentID != id {
                result.append(PodcastTimelineGroup(id: currentID, title: currentTitle, entries: current))
                current = []
            }
            currentID = id
            currentTitle = title
            current.append(entry)
        }
        if let currentID {
            result.append(PodcastTimelineGroup(id: currentID, title: currentTitle, entries: current))
        }
        return result
    }

    public mutating func put(_ entry: PodcastTimelineEntry) throws {
        let value = try entry.cleaned()
        let duplicate = entries.contains { existing in
            existing.id != value.id &&
                existing.eventKey == value.eventKey &&
                existing.start == value.start &&
                existing.end == value.end &&
                existing.source.trackID == value.source.trackID &&
                existing.source.timestamp == value.source.timestamp
        }
        guard !duplicate else {
            throw PodcastTimelineError.invalid("This entry is already saved from the same episode moment")
        }
        if let index = entries.firstIndex(where: { $0.id == value.id }) {
            entries[index] = value
        } else {
            entries.append(value)
        }
        pruneDismissals()
    }

    public mutating func remove(_ id: UUID) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw PodcastTimelineError.invalid("This timeline entry no longer exists")
        }
        entries.remove(at: index)
        pruneDismissals()
    }

    public mutating func resolveConflict(key: String, using entryID: UUID) throws {
        guard let conflict = conflicts.first(where: { $0.key == key }),
              let chosen = conflict.entries.first(where: { $0.id == entryID }) else {
            throw PodcastTimelineError.invalid("This date conflict no longer exists")
        }
        for index in entries.indices where entries[index].eventKey == key && entries[index].start != nil {
            entries[index].start = chosen.start
            entries[index].end = chosen.end
        }
        pruneDismissals()
    }

    public mutating func keepSeparate(key: String) throws {
        guard let conflict = conflicts.first(where: { $0.key == key }) else {
            throw PodcastTimelineError.invalid("This date conflict no longer exists")
        }
        dismissals.removeAll { $0.key == key }
        dismissals.append(PodcastTimelineDismissal(key: key, entries: conflict.entries))
    }

    private mutating func pruneDismissals() {
        let detected = detectedConflicts
        dismissals.removeAll { dismissal in
            !detected.contains { $0.key == dismissal.key && $0.entries == dismissal.entries }
        }
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 160 else {
            throw PodcastTimelineError.invalid("Enter a timeline name of up to 160 characters")
        }
        guard summary.count <= 2_000 else {
            throw PodcastTimelineError.invalid("The timeline description must be up to 2,000 characters")
        }
        guard entries.count <= 500 else {
            throw PodcastTimelineError.invalid("A timeline can contain up to 500 entries")
        }
        guard eras.count <= 50 else {
            throw PodcastTimelineError.invalid("A timeline can contain up to 50 custom eras")
        }
        guard Set(entries.map { $0.id }).count == entries.count else {
            throw PodcastTimelineError.invalid("The timeline contains duplicate entries")
        }
        guard Set(allEras.map { $0.id }).count == allEras.count,
              Set(allEras.map { PodcastTimelineText.key($0.name) }).count == allEras.count else {
            throw PodcastTimelineError.invalid("An era with this name already exists")
        }
        for entry in entries { try entry.validate() }
        for era in eras { try era.validate() }
    }

    public func markdown(filter: PodcastTimelineFilter = PodcastTimelineFilter()) -> String {
        let escape: (String) -> String = { value in
            PodcastGlossaryText.markdown(value).replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
        }
        var lines = ["# \(escape(title))", ""]
        if !summary.isEmpty { lines += [escape(summary), ""] }
        let groups = self.groups(filter)
        if groups.isEmpty { lines += ["No timeline entries.", ""] }
        let conflicting = Set(conflicts.flatMap { $0.entries.map { $0.id } })
        for group in groups {
            lines += ["## \(group.title)", ""]
            for entry in group.entries {
                let warning = conflicting.contains(entry.id) ? " (conflicting dates)" : ""
                lines.append("- **\(entry.dateText)** — \(escape(entry.title)) [\(entry.kind.title)]\(warning)")
                if !entry.people.isEmpty { lines.append("  - People: \(entry.people.map(escape).joined(separator: ", "))") }
                if !entry.place.isEmpty { lines.append("  - Place: \(escape(entry.place))") }
                if !entry.notes.isEmpty { lines.append("  - Notes: \(escape(entry.notes))") }
                lines.append("  - Source: \(escape(entry.source.episodeTitle)) at \(PodcastGlossaryText.timestamp(entry.source.timestamp))")
            }
            lines.append("")
        }
        let visible = Set(groups.flatMap { $0.entries.map { $0.id } })
        let shownConflicts = conflicts.filter { conflict in conflict.entries.contains { visible.contains($0.id) } }
        if !shownConflicts.isEmpty {
            lines += ["## Conflicting dates", ""]
            for conflict in shownConflicts {
                lines.append("- **\(escape(conflict.title))**")
                for entry in conflict.entries {
                    lines.append("  - \(entry.dateText): \(escape(entry.source.episodeTitle)) at \(PodcastGlossaryText.timestamp(entry.source.timestamp))")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public func csv(filter: PodcastTimelineFilter = PodcastTimelineFilter()) -> String {
        var rows = [["Timeline", "Type", "Title", "Start", "End", "People", "Place", "Notes", "Episode", "Show", "Timestamp", "Conflicting dates"]]
        let conflicting = Set(conflicts.flatMap { $0.entries.map { $0.id } })
        for entry in filtered(filter) {
            rows.append([
                title,
                entry.kind.title,
                entry.title,
                entry.start?.text ?? "",
                entry.end?.text ?? "",
                entry.people.joined(separator: ", "),
                entry.place,
                entry.notes,
                entry.source.episodeTitle,
                entry.source.show,
                PodcastGlossaryText.timestamp(entry.source.timestamp),
                conflicting.contains(entry.id) ? "Yes" : "No"
            ])
        }
        return rows.map { row in row.map { PodcastGlossaryText.csv($0) }.joined(separator: ",") }.joined(separator: "\n") + "\n"
    }
}

public enum PodcastTimelineExtractor {
    public static func detectedDates(in text: String) -> [(text: String, date: PodcastHistoricalDate)] {
        let month = PodcastHistoricalDate.monthPattern
        let patterns = [
            "\\b[0-9]{4}-[0-9]{2}-[0-9]{2}\\b",
            "\\b[0-9]{4}-[0-9]{2}\\b",
            "\\b" + month + "\\s+[0-9]{1,2}(?:st|nd|rd|th)?,?\\s+[0-9]{4}\\b",
            "\\b[0-9]{1,2}(?:st|nd|rd|th)?\\s+" + month + ",?\\s+[0-9]{4}\\b",
            "\\b" + month + "\\s+[0-9]{4}\\b",
            "기원전\\s*[0-9]{1,4}년(?:\\s*[0-9]{1,2}월(?:\\s*[0-9]{1,2}일)?)?",
            "(?<![0-9])[0-9]{1,4}년(?:\\s*[0-9]{1,2}월(?:\\s*[0-9]{1,2}일)?)?",
            "\\b[0-9]{1,4}\\s*(?:BCE|BC|CE|AD)\\b",
            "\\b[0-9]{3}0s\\b",
            "\\b(?:1[0-9]{3}|20[0-9]{2})\\b"
        ]
        var occupied: [NSRange] = []
        var found: [(location: Int, text: String, date: PodcastHistoricalDate)] = []
        for pattern in patterns {
            for match in PodcastTimelineRegex.matches(pattern, in: text) {
                let range = match.range
                if occupied.contains(where: { NSIntersectionRange($0, range).length > 0 }) { continue }
                guard let value = PodcastTimelineRegex.value(match, 0, in: text) else { continue }
                occupied.append(range)
                if let date = try? PodcastHistoricalDate.parse(value) {
                    found.append((range.location, value, date))
                }
            }
        }
        found.sort { $0.location < $1.location }
        var seen: Set<PodcastHistoricalDate> = []
        return found.compactMap { item in
            guard seen.insert(item.date).inserted else { return nil }
            return (item.text, item.date)
        }
    }

    public static func suggestions(cues: [TranscriptCue], track: AudioTrack, timeline: PodcastTimeline) -> [PodcastTimelineSuggestion] {
        var result: [PodcastTimelineSuggestion] = []
        let knownPeople = timeline.people
        for cue in cues {
            let text = PodcastGlossaryText.clean(cue.text)
            guard !text.isEmpty, let source = try? PodcastGlossarySource(track: track, timestamp: cue.startTime) else { continue }
            let dates = detectedDates(in: text)
            for detected in dates {
                let saved = timeline.entries.contains {
                    $0.source.trackID == track.id && $0.source.timestamp == cue.startTime &&
                        $0.start == detected.date
                }
                if saved { continue }
                let normalized = PodcastTimelineText.key(text)
                let people = Array(knownPeople.filter { normalized.contains(PodcastTimelineText.key($0)) }.prefix(30))
                let entry = PodcastTimelineEntry(
                    title: String(text.prefix(300)),
                    start: detected.date,
                    people: people,
                    notes: String(text.prefix(3_000)),
                    source: source
                )
                result.append(PodcastTimelineSuggestion(entry: entry, detectedText: detected.text))
            }
        }
        return result
    }
}

public struct PodcastTimelineState: StudyPersistedState {
    public var timelines: [PodcastTimeline] = []

    public init() {}

    public func validate() throws {
        guard timelines.count <= 100 else {
            throw PodcastTimelineError.invalid("You can save up to 100 timelines")
        }
        guard Set(timelines.map { $0.id }).count == timelines.count else {
            throw PodcastTimelineError.invalid("The saved timelines contain duplicate entries")
        }
        guard Set(timelines.map { PodcastTimelineText.key($0.title) }).count == timelines.count else {
            throw PodcastTimelineError.invalid("A timeline with this name already exists")
        }
        for timeline in timelines { try timeline.validate() }
    }

    public func index(of id: UUID) throws -> Int {
        guard let index = timelines.firstIndex(where: { $0.id == id }) else {
            throw PodcastTimelineError.invalid("This timeline no longer exists")
        }
        return index
    }
}
