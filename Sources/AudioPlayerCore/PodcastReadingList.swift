import Foundation

public enum ReadingListError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum ReadingKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case book = "Book"
    case paper = "Paper"
    case article = "Article"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .book: return "book.closed"
        case .paper: return "doc.text.magnifyingglass"
        case .article: return "newspaper"
        }
    }
}

public enum ReadingCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case science = "Science"
    case technology = "Technology"
    case history = "History"
    case business = "Business"
    case fiction = "Fiction"
    case personalGrowth = "Personal Growth"
    case society = "Society"
    case other = "Other"

    public var id: String { rawValue }
}

public enum ReadingStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case toRead = "To Read"
    case reading = "Reading"
    case finished = "Finished"
    case abandoned = "Abandoned"

    public var id: String { rawValue }
}

public enum ReadingRatingFilter: String, Codable, CaseIterable, Sendable, Identifiable {
    case any = "Any Rating"
    case unrated = "Unrated"
    case one = "1 Star or More"
    case two = "2 Stars or More"
    case three = "3 Stars or More"
    case four = "4 Stars or More"
    case five = "5 Stars"

    public var id: String { rawValue }

    public func matches(_ rating: Int) -> Bool {
        switch self {
        case .any: return true
        case .unrated: return rating == 0
        case .one: return rating >= 1
        case .two: return rating >= 2
        case .three: return rating >= 3
        case .four: return rating >= 4
        case .five: return rating == 5
        }
    }
}

public enum ReadingSort: String, CaseIterable, Sendable, Identifiable {
    case recent = "Recently Updated"
    case title = "Title"
    case rating = "Highest Rated"
    case mentions = "Most Recommended"

    public var id: String { rawValue }
}

public enum ReadingText {
    public static func clean(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func key(_ value: String) -> String {
        let folded = clean(value).folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let parts = folded.components(separatedBy: CharacterSet.alphanumerics.inverted)
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

public struct ReadingMention: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var source: PodcastGlossarySource
    public var recommender: String
    public var quote: String

    public init(id: UUID = UUID(), source: PodcastGlossarySource, recommender: String = "", quote: String = "") {
        self.id = id
        self.source = source
        self.recommender = recommender
        self.quote = quote
    }

    public func sameMoment(as other: ReadingMention) -> Bool {
        source.trackID == other.source.trackID && abs(source.timestamp - other.source.timestamp) < 0.5
    }
}

public struct ReadingTakeaway: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var text: String
    public let createdAt: Date

    public init(id: UUID = UUID(), text: String, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
}

public struct ReadingItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var author: String
    public var kind: ReadingKind
    public var category: ReadingCategory
    public var aliases: [String]
    public var status: ReadingStatus
    public var progress: Int
    public var rating: Int
    public var mentions: [ReadingMention]
    public var takeaways: [ReadingTakeaway]
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String = "",
        author: String = "",
        kind: ReadingKind = .book,
        category: ReadingCategory = .other,
        mentions: [ReadingMention] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.kind = kind
        self.category = category
        self.aliases = []
        self.status = .toRead
        self.progress = 0
        self.rating = 0
        self.mentions = mentions
        self.takeaways = []
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    public var names: [String] { [title] + aliases }

    public func cleaned() throws -> ReadingItem {
        var result = self
        result.title = ReadingText.clean(title)
        result.author = ReadingText.clean(author)
        var seen: Set<String> = [ReadingText.key(result.title)]
        result.aliases = aliases.map(ReadingText.clean).filter {
            let key = ReadingText.key($0)
            return !key.isEmpty && seen.insert(key).inserted
        }
        for index in result.mentions.indices {
            result.mentions[index].recommender = ReadingText.clean(result.mentions[index].recommender)
            result.mentions[index].quote = ReadingText.clean(result.mentions[index].quote)
        }
        for index in result.takeaways.indices {
            result.takeaways[index].text = ReadingText.clean(result.takeaways[index].text)
        }
        try result.validate()
        return result
    }

    public func validate() throws {
        guard !ReadingText.key(title).isEmpty, title.count <= 300 else {
            throw ReadingListError.invalid("Enter a title of up to 300 characters")
        }
        guard author.count <= 300 else {
            throw ReadingListError.invalid("The author must be 300 characters or fewer")
        }
        guard aliases.count <= 50, aliases.allSatisfy({ !ReadingText.key($0).isEmpty && $0.count <= 300 }) else {
            throw ReadingListError.invalid("Use up to 50 alternative titles of up to 300 characters each")
        }
        guard (0...100).contains(progress), (0...5).contains(rating) else {
            throw ReadingListError.invalid("Progress must be between 0 and 100 percent, and rating between 0 and 5 stars")
        }
        if status == .finished && progress != 100 {
            throw ReadingListError.invalid("Finished reading must have 100 percent progress")
        }
        if status == .toRead && progress != 0 {
            throw ReadingListError.invalid("Reading that has not started must have zero progress")
        }
        guard !mentions.isEmpty, mentions.count <= 500 else {
            throw ReadingListError.invalid("Keep between 1 and 500 episode mentions for each reading item")
        }
        guard Set(mentions.map(\.id)).count == mentions.count,
              Set(takeaways.map(\.id)).count == takeaways.count else {
            throw ReadingListError.invalid("A reading item contains repeated identifiers")
        }
        for mention in mentions {
            try mention.source.validate()
            guard mention.recommender.count <= 300, mention.quote.count <= 5_000 else {
                throw ReadingListError.invalid("The recommender or quote is too long")
            }
        }
        guard takeaways.count <= 500,
              takeaways.allSatisfy({ !ReadingText.clean($0.text).isEmpty && $0.text.count <= 5_000 }) else {
            throw ReadingListError.invalid("Enter a takeaway of up to 5,000 characters")
        }
    }

    public mutating func setStatus(_ value: ReadingStatus) {
        status = value
        switch value {
        case .toRead:
            progress = 0
        case .finished:
            progress = 100
        case .reading:
            if progress == 100 { progress = 0 }
        case .abandoned:
            break
        }
    }

    public mutating func setProgress(_ value: Int) throws {
        guard (0...100).contains(value) else {
            throw ReadingListError.invalid("Progress must be between 0 and 100 percent")
        }
        progress = value
        if value == 100 {
            status = .finished
        } else if status != .abandoned {
            if value > 0 {
                status = .reading
            } else if status == .finished {
                status = .toRead
            }
        }
    }

    public mutating func append(_ mention: ReadingMention) {
        if let index = mentions.firstIndex(where: { $0.sameMoment(as: mention) }) {
            if mentions[index].recommender.isEmpty {
                mentions[index].recommender = mention.recommender
            } else if !mention.recommender.isEmpty &&
                        ReadingText.key(mentions[index].recommender) != ReadingText.key(mention.recommender) {
                let combined = PodcastGlossaryText.unique(
                    mentions[index].recommender.components(separatedBy: "; ") +
                    mention.recommender.components(separatedBy: "; ")
                ).joined(separator: "; ")
                if combined.count <= 300 {
                    mentions[index].recommender = combined
                }
            }
            if mentions[index].quote.isEmpty {
                mentions[index].quote = mention.quote
            } else if !mention.quote.isEmpty && mentions[index].quote != mention.quote {
                let combined = mentions[index].quote + "\n" + mention.quote
                if combined.count <= 5_000 {
                    mentions[index].quote = combined
                } else {
                    var extra = mention
                    if mentions.contains(where: { $0.id == extra.id }) {
                        extra = ReadingMention(source: mention.source, recommender: mention.recommender, quote: mention.quote)
                    }
                    if !mentions.contains(where: { $0.sameMoment(as: extra) && $0.quote == extra.quote }) {
                        mentions.append(extra)
                    }
                }
            }
        } else {
            var added = mention
            if mentions.contains(where: { $0.id == added.id }) {
                added = ReadingMention(source: mention.source, recommender: mention.recommender, quote: mention.quote)
            }
            mentions.append(added)
        }
    }

    public func matches(_ other: ReadingItem) -> Bool {
        guard kind == other.kind else { return false }
        let left = Set(names.map(ReadingText.key).filter { !$0.isEmpty })
        let right = Set(other.names.map(ReadingText.key).filter { !$0.isEmpty })
        guard !left.isDisjoint(with: right) else { return false }
        let a = ReadingText.key(author)
        let b = ReadingText.key(other.author)
        return a.isEmpty || b.isEmpty || a == b
    }
}

public struct ReadingEpisode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
}

public struct ReadingFilter: Equatable, Sendable {
    public var search = ""
    public var status: ReadingStatus?
    public var category: ReadingCategory?
    public var kind: ReadingKind?
    public var rating: ReadingRatingFilter = .any
    public var episodeID: UUID?
    public var sort: ReadingSort = .recent

    public init() {}
}

public struct ReadingDuplicatePair: Identifiable, Equatable, Sendable {
    public let first: UUID
    public let second: UUID
    public var id: String { first.uuidString + second.uuidString }
}

public struct ReadingListState: StudyPersistedState {
    public var items: [ReadingItem] = []

    public init() {}

    public func validate() throws {
        guard Set(items.map(\.id)).count == items.count else {
            throw ReadingListError.invalid("The reading list contains repeated items")
        }
        for item in items {
            try item.validate()
        }
    }

    public func index(of id: UUID) throws -> Int {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            throw ReadingListError.invalid("This reading item no longer exists")
        }
        return index
    }

    public func matchingIndex(for item: ReadingItem, excluding: UUID? = nil) -> Int? {
        let candidates = items.indices.filter { items[$0].id != excluding && items[$0].matches(item) }
        if !ReadingText.key(item.author).isEmpty {
            if let exact = candidates.first(where: { ReadingText.key(items[$0].author) == ReadingText.key(item.author) }) {
                return exact
            }
        }
        return candidates.first
    }

    public var duplicates: [ReadingDuplicatePair] {
        var result: [ReadingDuplicatePair] = []
        for i in items.indices {
            for j in items.indices where j > i {
                if items[i].matches(items[j]) {
                    result.append(ReadingDuplicatePair(first: items[i].id, second: items[j].id))
                }
            }
        }
        return result
    }

    public var episodes: [ReadingEpisode] {
        var seen: Set<UUID> = []
        var result: [ReadingEpisode] = []
        for item in items {
            for mention in item.mentions where seen.insert(mention.source.trackID).inserted {
                result.append(ReadingEpisode(id: mention.source.trackID, title: mention.source.episodeTitle))
            }
        }
        return result.sorted {
            let order = $0.title.localizedCaseInsensitiveCompare($1.title)
            if order == .orderedSame { return $0.id.uuidString < $1.id.uuidString }
            return order == .orderedAscending
        }
    }

    public mutating func put(_ item: ReadingItem, now: Date) throws {
        var value = try item.cleaned()
        value.updatedAt = now
        if let index = items.firstIndex(where: { $0.id == value.id }) {
            items[index] = value
        } else {
            items.append(value)
        }
    }

    public mutating func merge(_ sourceID: UUID, into targetID: UUID, now: Date) throws {
        guard sourceID != targetID else {
            throw ReadingListError.invalid("Choose two different reading items to merge")
        }
        let sourceIndex = try index(of: sourceID)
        let targetIndex = try index(of: targetID)
        let source = items[sourceIndex]
        var target = items[targetIndex]
        guard source.kind == target.kind else {
            throw ReadingListError.invalid("Only reading items of the same type can be merged")
        }
        if target.author.isEmpty {
            target.author = source.author
        }
        if target.category == .other {
            target.category = source.category
        }
        target.aliases += source.names
        for mention in source.mentions {
            target.append(mention)
        }
        for takeaway in source.takeaways {
            if !target.takeaways.contains(where: { $0.text == takeaway.text }) {
                if target.takeaways.contains(where: { $0.id == takeaway.id }) {
                    target.takeaways.append(ReadingTakeaway(text: takeaway.text, createdAt: takeaway.createdAt))
                } else {
                    target.takeaways.append(takeaway)
                }
            }
        }
        if target.status == .finished || source.status == .finished {
            target.setStatus(.finished)
        } else if target.status == .toRead {
            target.status = source.status
            target.progress = source.progress
        } else if source.status == .reading && target.status == .abandoned {
            target.status = .reading
            target.progress = max(target.progress, source.progress)
        } else {
            target.progress = max(target.progress, source.progress)
        }
        if target.rating == 0 {
            target.rating = source.rating
        }
        target.updatedAt = now
        items[targetIndex] = try target.cleaned()
        items.remove(at: sourceIndex)
    }

    public mutating func collect(_ item: ReadingItem, now: Date) throws {
        let value = try item.cleaned()
        if let index = matchingIndex(for: value) {
            var target = items[index]
            if target.author.isEmpty { target.author = value.author }
            if target.category == .other { target.category = value.category }
            for mention in value.mentions {
                target.append(mention)
            }
            if target != items[index] {
                target.updatedAt = now
                items[index] = try target.cleaned()
            }
        } else {
            try put(value, now: now)
        }
    }

    public func filtered(_ filter: ReadingFilter) -> [ReadingItem] {
        let query = ReadingText.clean(filter.search)
        let result = items.filter { item in
            if let status = filter.status, item.status != status { return false }
            if let category = filter.category, item.category != category { return false }
            if let kind = filter.kind, item.kind != kind { return false }
            if !filter.rating.matches(item.rating) { return false }
            if let episode = filter.episodeID, !item.mentions.contains(where: { $0.source.trackID == episode }) {
                return false
            }
            guard !query.isEmpty else { return true }
            var fields = item.names + [item.author]
            for mention in item.mentions {
                fields += [mention.recommender, mention.quote, mention.source.episodeTitle, mention.source.show]
            }
            fields += item.takeaways.map(\.text)
            return fields.contains { $0.localizedStandardContains(query) }
        }
        return result.sorted { a, b in
            switch filter.sort {
            case .recent:
                if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            case .title:
                break
            case .rating:
                if a.rating != b.rating { return a.rating > b.rating }
            case .mentions:
                if a.mentions.count != b.mentions.count { return a.mentions.count > b.mentions.count }
            }
            let order = a.title.localizedCaseInsensitiveCompare(b.title)
            if order == .orderedSame { return a.id.uuidString < b.id.uuidString }
            return order == .orderedAscending
        }
    }

    public func markdown(filter: ReadingFilter = ReadingFilter()) -> String {
        var lines = ["# Podcast Reading List", ""]
        let md = PodcastGlossaryText.markdown
        for item in filtered(filter) {
            lines.append("## " + md(item.title).replacingOccurrences(of: "\n", with: " "))
            lines.append("")
            if !item.author.isEmpty {
                lines.append("Author: " + md(item.author))
                lines.append("")
            }
            let rating = item.rating == 0 ? "Unrated" : "\(item.rating)/5"
            lines.append("\(item.kind.rawValue) | \(item.category.rawValue) | \(item.status.rawValue) | \(item.progress)% | \(rating)")
            lines.append("")
            if !item.aliases.isEmpty {
                lines.append("Also known as: " + item.aliases.map(md).joined(separator: ", "))
                lines.append("")
            }
            for mention in item.mentions {
                var line = "- " + md(mention.source.episodeTitle) + " at " + PodcastGlossaryText.timestamp(mention.source.timestamp)
                if !mention.recommender.isEmpty {
                    line += ", recommended by " + md(mention.recommender)
                }
                lines.append(line.replacingOccurrences(of: "\n", with: " "))
                if !mention.quote.isEmpty {
                    lines.append("")
                    for quoteLine in mention.quote.components(separatedBy: .newlines) {
                        lines.append("  > " + md(quoteLine))
                    }
                    lines.append("")
                }
            }
            lines.append("")
            if !item.takeaways.isEmpty {
                lines.append("### Takeaways")
                lines.append("")
                for takeaway in item.takeaways {
                    lines.append("- " + md(takeaway.text).replacingOccurrences(of: "\n", with: "\n  "))
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public func csv(filter: ReadingFilter = ReadingFilter()) -> String {
        var rows: [[String]] = [[
            "Title", "Author", "Type", "Category", "Status", "Progress", "Rating",
            "Episode", "Show", "Timestamp", "Recommender", "Quote", "Takeaways"
        ]]
        for item in filtered(filter) {
            for mention in item.mentions {
                if let episode = filter.episodeID, mention.source.trackID != episode { continue }
                rows.append([
                    item.title, item.author, item.kind.rawValue, item.category.rawValue,
                    item.status.rawValue, String(item.progress), item.rating == 0 ? "" : String(item.rating),
                    mention.source.episodeTitle, mention.source.show,
                    PodcastGlossaryText.timestamp(mention.source.timestamp),
                    mention.recommender, mention.quote,
                    item.takeaways.map(\.text).joined(separator: "\n")
                ])
            }
        }
        return rows.map { row in row.map(PodcastGlossaryText.csv).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
}
