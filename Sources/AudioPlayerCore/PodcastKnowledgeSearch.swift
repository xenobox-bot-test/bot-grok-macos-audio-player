import Foundation

public enum KnowledgeKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case episode
    case chapter
    case note
    case highlight
    case question
    case loop
    case transcript
    case bookmark
    case clip
    case routine

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .episode: return "Episodes"
        case .chapter: return "Chapters"
        case .note: return "Notes"
        case .highlight: return "Highlights"
        case .question: return "Questions"
        case .loop: return "Loop Practice"
        case .transcript: return "Transcripts"
        case .bookmark: return "Bookmarks"
        case .clip: return "Audio Clips"
        case .routine: return "Listening Routines"
        }
    }

    public var systemImage: String {
        switch self {
        case .episode: return "mic"
        case .chapter: return "list.bullet"
        case .note: return "note.text"
        case .highlight: return "highlighter"
        case .question: return "questionmark.circle"
        case .loop: return "repeat"
        case .transcript: return "text.quote"
        case .bookmark: return "bookmark"
        case .clip: return "waveform"
        case .routine: return "clock"
        }
    }
}

public struct KnowledgeDocument: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: KnowledgeKind
    public var trackID: UUID?
    public var episodeTitle: String
    public var show: String
    public var title: String
    public var text: String
    public var position: TimeInterval?
    public var endPosition: TimeInterval?
    public var tags: [String]
    public var noteID: UUID?
    public var date: Date?
    public var archived: Bool
    public var resolved: Bool
    public var order: Int

    public init(
        id: String,
        kind: KnowledgeKind,
        trackID: UUID?,
        episodeTitle: String,
        show: String = "",
        title: String,
        text: String = "",
        position: TimeInterval? = nil,
        endPosition: TimeInterval? = nil,
        tags: [String] = [],
        noteID: UUID? = nil,
        date: Date? = nil,
        archived: Bool = false,
        resolved: Bool = false,
        order: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.show = show
        self.title = title
        self.text = text
        self.position = position
        self.endPosition = endPosition
        self.tags = tags
        self.noteID = noteID
        self.date = date
        self.archived = archived
        self.resolved = resolved
        self.order = order
    }
}

public enum KnowledgeSort: String, Codable, CaseIterable, Identifiable, Sendable {
    case relevance
    case library
    case newest

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .relevance: return "Relevance"
        case .library: return "Episode and Time"
        case .newest: return "Newest"
        }
    }
}

public struct KnowledgeQuery: Codable, Equatable, Sendable {
    public var text = ""
    public var kinds: [KnowledgeKind] = []
    public var trackID: UUID?
    public var show = ""
    public var tag = ""
    public var fuzzy = true
    public var matchAny = false
    public var includeArchived = false
    public var unresolvedOnly = false
    public var sort: KnowledgeSort = .relevance

    public init(text: String = "") {
        self.text = text
    }

    public var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        kinds.isEmpty && trackID == nil && show.isEmpty && tag.isEmpty && !unresolvedOnly
    }

    public func validate() throws {
        guard text.count <= 1_000, show.count <= 1_000, tag.count <= 200,
              Set(kinds).count == kinds.count else {
            throw ChapterPlaylistError.invalid("The search is too long or contains duplicate filters")
        }
    }
}

public struct KnowledgeResult: Codable, Equatable, Identifiable, Sendable {
    public var document: KnowledgeDocument
    public var score: Double
    public var excerpt: String
    public var matchedTerms: [String]
    public var id: String { document.id }

    public init(document: KnowledgeDocument, score: Double, excerpt: String, matchedTerms: [String]) {
        self.document = document
        self.score = score
        self.excerpt = excerpt
        self.matchedTerms = matchedTerms
    }
}

public struct KnowledgeIndexedDocument: Sendable {
    public let document: KnowledgeDocument
    let title: String
    let body: String
    let context: String
    let tags: [String]
    let words: [String]

    init(_ document: KnowledgeDocument) {
        self.document = document
        title = KnowledgeSearch.fold(document.title)
        body = KnowledgeSearch.fold(document.text)
        context = KnowledgeSearch.fold(document.episodeTitle + " " + document.show)
        tags = document.tags.map { KnowledgeSearch.fold($0) }
        var seen = Set<String>()
        let combined = title + " " + body + " " + context + " " + tags.joined(separator: " ")
        words = combined.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { seen.insert($0).inserted }
    }
}

public enum KnowledgeSearch {
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    struct Terms {
        var required: [String] = []
        var excluded: [String] = []
        var tags: [String] = []
    }

    static func parse(_ text: String) -> Terms {
        var terms = Terms()
        var current = ""
        var quoted = false
        var tokens: [(String, Bool)] = []
        var tokenQuoted = false
        for character in text {
            if character == "\"" {
                quoted.toggle()
                tokenQuoted = true
            } else if character.isWhitespace && !quoted {
                if !current.isEmpty { tokens.append((current, tokenQuoted)) }
                current = ""
                tokenQuoted = false
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { tokens.append((current, tokenQuoted)) }
        for (raw, wasQuoted) in tokens {
            let token = fold(raw)
            if !wasQuoted, token.hasPrefix("-"), token.count > 1 {
                terms.excluded.append(String(token.dropFirst()))
            } else if !wasQuoted, token.hasPrefix("#"), token.count > 1 {
                terms.tags.append(String(token.dropFirst()))
            } else {
                terms.required.append(token)
            }
        }
        return terms
    }

    public static func index(_ documents: [KnowledgeDocument]) -> [KnowledgeIndexedDocument] {
        var seen = Set<String>()
        return documents.filter { seen.insert($0.id).inserted }.map { KnowledgeIndexedDocument($0) }
    }

    static func distance(_ a: [Character], _ b: [Character], limit: Int) -> Int {
        if abs(a.count - b.count) > limit { return limit + 1 }
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [Int](repeating: 0, count: b.count + 1)
            current[0] = i
            var minimum = current[0]
            for j in 1...b.count {
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)
                )
                minimum = min(minimum, current[j])
            }
            if minimum > limit { return limit + 1 }
            previous = current
        }
        return previous[b.count]
    }

    private static func score(_ term: String, in item: KnowledgeIndexedDocument, fuzzy: Bool) -> Double? {
        if item.title == term { return 120 }
        if item.title.contains(term) { return item.title.hasPrefix(term) ? 100 : 85 }
        if item.tags.contains(term) { return 80 }
        if item.body.contains(term) { return 60 }
        if item.tags.contains(where: { $0.contains(term) }) { return 50 }
        if item.context.contains(term) { return 35 }
        guard fuzzy, term.count >= 4, term.count <= 40, !term.contains(" ") else { return nil }
        let characters = Array(term)
        let limit = term.count >= 8 ? 2 : 1
        var best = limit + 1
        for word in item.words where abs(word.count - characters.count) <= limit {
            let value = distance(characters, Array(word), limit: limit)
            if value < best { best = value }
            if best == 1 { break }
        }
        return best <= limit ? 25 - Double(best * 5) : nil
    }

    public static func search(
        _ index: [KnowledgeIndexedDocument],
        query: KnowledgeQuery,
        limit: Int = 500
    ) throws -> [KnowledgeResult] {
        try query.validate()
        let terms = parse(query.text)
        var results: [KnowledgeResult] = []
        for item in index {
            try Task.checkCancellation()
            let document = item.document
            if document.archived && !query.includeArchived { continue }
            if !query.kinds.isEmpty && !query.kinds.contains(document.kind) { continue }
            if let trackID = query.trackID, document.trackID != trackID { continue }
            if !query.show.isEmpty && fold(document.show) != fold(query.show) { continue }
            if !query.tag.isEmpty && !item.tags.contains(fold(query.tag)) { continue }
            if query.unresolvedOnly && (document.kind != .question || document.resolved) { continue }
            if !terms.tags.allSatisfy({ item.tags.contains($0) }) { continue }
            let combined = item.title + " " + item.body + " " + item.context + " " + item.tags.joined(separator: " ")
            if terms.excluded.contains(where: { combined.contains($0) }) { continue }
            var total = 0.0
            var matched: [String] = []
            for term in terms.required {
                if let value = score(term, in: item, fuzzy: query.fuzzy) {
                    total += value
                    matched.append(term)
                } else if !query.matchAny {
                    total = -1
                    break
                }
            }
            if total < 0 { continue }
            if !terms.required.isEmpty && matched.isEmpty { continue }
            let phrase = fold(query.text.trimmingCharacters(in: .whitespacesAndNewlines))
            if terms.required.count > 1, !phrase.isEmpty,
               item.title.contains(phrase) || item.body.contains(phrase) {
                total += 30
            }
            results.append(KnowledgeResult(
                document: document,
                score: total,
                excerpt: excerpt(document.text.isEmpty ? document.title : document.text, terms: matched),
                matchedTerms: matched
            ))
        }
        results.sort { a, b in
            switch query.sort {
            case .relevance:
                if a.score != b.score { return a.score > b.score }
            case .newest:
                let x = a.document.date ?? .distantPast
                let y = b.document.date ?? .distantPast
                if x != y { return x > y }
            case .library:
                break
            }
            if a.document.order != b.document.order { return a.document.order < b.document.order }
            let x = a.document.position ?? -1
            let y = b.document.position ?? -1
            if x != y { return x < y }
            return a.id < b.id
        }
        return Array(results.prefix(max(1, limit)))
    }

    public static func excerpt(_ text: String, terms: [String], length: Int = 240) -> String {
        let clean = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        guard clean.count > length else { return clean }
        var found: Range<String.Index>?
        for term in terms {
            if let range = clean.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) {
                if found == nil || range.lowerBound < found!.lowerBound {
                    found = range
                }
            }
        }
        let offset = found.map { clean.distance(from: clean.startIndex, to: $0.lowerBound) } ?? 0
        let start = max(0, min(offset - length / 3, clean.count - length))
        let begin = clean.index(clean.startIndex, offsetBy: start)
        let end = clean.index(begin, offsetBy: min(length, clean.count - start))
        return (start > 0 ? "…" : "") + String(clean[begin..<end]) + (end < clean.endIndex ? "…" : "")
    }

    public static func citation(_ document: KnowledgeDocument) -> String {
        var source = document.episodeTitle
        if let position = document.position {
            source += (source.isEmpty ? "" : ", ") + PracticeTime.format(position)
        }
        let text = document.text.isEmpty ? document.title : document.text
        return "\"" + text + "\"" + (source.isEmpty ? "" : " — " + source)
    }
}

public enum KnowledgeExportFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case markdown
    case csv
    case json

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .markdown: return "Markdown"
        case .csv: return "CSV"
        case .json: return "JSON"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .csv: return "csv"
        case .json: return "json"
        }
    }

    public func encode(_ results: [KnowledgeResult], query: KnowledgeQuery) throws -> Data {
        switch self {
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(results)
        case .markdown:
            var lines = ["# Podcast Search Results", ""]
            let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                lines.append("Search: " + text)
                lines.append("")
            }
            lines.append("\(results.count) results")
            lines.append("")
            for result in results {
                let d = result.document
                lines.append("## " + d.title)
                var details = [d.kind.title]
                if !d.episodeTitle.isEmpty { details.append(d.episodeTitle) }
                if !d.show.isEmpty { details.append(d.show) }
                if let position = d.position { details.append(PracticeTime.format(position)) }
                if d.archived { details.append("Archived") }
                lines.append(details.joined(separator: " · "))
                lines.append("")
                if !d.text.isEmpty {
                    lines.append(d.text.components(separatedBy: .newlines).map { "> " + $0 }.joined(separator: "\n"))
                    lines.append("")
                }
                if !d.tags.isEmpty {
                    lines.append(d.tags.map { "#" + $0 }.joined(separator: " "))
                    lines.append("")
                }
            }
            return Data(lines.joined(separator: "\n").utf8)
        case .csv:
            func cell(_ value: String) -> String {
                var safe = value
                if let first = safe.first, ["=", "+", "-", "@", "\t", "\r"].contains(String(first)) {
                    safe = "'" + safe
                }
                return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            var rows = [["Type", "Title", "Episode", "Show", "Time", "Text", "Tags"].map(cell).joined(separator: ",")]
            for result in results {
                let d = result.document
                rows.append([
                    d.kind.title,
                    d.title,
                    d.episodeTitle,
                    d.show,
                    d.position.map { PracticeTime.format($0) } ?? "",
                    d.text,
                    d.tags.joined(separator: ", ")
                ].map(cell).joined(separator: ","))
            }
            return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
        }
    }
}

public struct KnowledgeSavedSearch: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    public var query: KnowledgeQuery
    public var pinned: Bool = true
    public var createdAt: Date = Date()
    public var lastUsedAt: Date?

    public init(name: String, query: KnowledgeQuery, date: Date = Date()) {
        self.name = name
        self.query = query
        createdAt = date
    }
}

public struct KnowledgeRecentSearch: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var query: KnowledgeQuery
    public var date: Date

    public init(query: KnowledgeQuery, date: Date) {
        self.query = query
        self.date = date
    }
}

public struct KnowledgeSavedQuote: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var document: KnowledgeDocument
    public var comment: String = ""
    public var savedAt: Date

    public init(document: KnowledgeDocument, savedAt: Date) {
        self.document = document
        self.savedAt = savedAt
    }
}

public struct KnowledgeSearchState: StudyPersistedState {
    public var savedSearches: [KnowledgeSavedSearch] = []
    public var recent: [KnowledgeRecentSearch] = []
    public var quotes: [KnowledgeSavedQuote] = []
    public var lastQuery = KnowledgeQuery()
    public var rememberHistory = true
    public var exportFormat: KnowledgeExportFormat = .markdown

    public init() {}

    public func validate() throws {
        guard savedSearches.count <= 100, recent.count <= 30, quotes.count <= 1_000,
              Set(savedSearches.map { $0.id }).count == savedSearches.count,
              Set(savedSearches.map { KnowledgeSearch.fold($0.name) }).count == savedSearches.count,
              Set(recent.map { $0.id }).count == recent.count,
              Set(quotes.map { $0.id }).count == quotes.count,
              Set(quotes.map { $0.document.id }).count == quotes.count else {
            throw ChapterPlaylistError.invalid("The saved searches contain duplicates or exceed the storage limit")
        }
        for search in savedSearches {
            let name = search.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 120 else {
                throw ChapterPlaylistError.invalid("Enter a saved search name of 1 to 120 characters")
            }
            try search.query.validate()
        }
        for item in recent { try item.query.validate() }
        for quote in quotes where quote.comment.count > 2_000 {
            throw ChapterPlaylistError.invalid("Use 2,000 characters or fewer for a quote comment")
        }
        try lastQuery.validate()
    }
}
