import Foundation

public enum PodcastEpisodeInboxState: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case inbox
    case queued
    case archived

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inbox: return "Inbox"
        case .queued: return "Queued"
        case .archived: return "Archived"
        }
    }
}

public enum PodcastEpisodeFilter: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case inbox
    case queued
    case archived
    case all

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inbox: return "Inbox"
        case .queued: return "Queued"
        case .archived: return "Archived"
        case .all: return "All Episodes"
        }
    }

    public func includes(_ state: PodcastEpisodeInboxState) -> Bool {
        switch self {
        case .inbox: return state == .inbox
        case .queued: return state == .queued
        case .archived: return state == .archived
        case .all: return true
        }
    }
}

public enum PodcastFeedFormat: String, Codable, Equatable, Hashable, Sendable {
    case rss
    case atom

    public var title: String {
        switch self {
        case .rss: return "RSS"
        case .atom: return "Atom"
        }
    }
}

public enum PodcastFeedError: Error, LocalizedError, Equatable, Sendable {
    case emptyFile
    case unreadableFile(String)
    case fileTooLarge(String)
    case invalidXML(String)
    case unsupportedFormat(String)
    case noEpisodes(String)
    case duplicateSubscription(String)
    case subscriptionNotFound
    case episodeNotFound
    case episodeNotInLibrary(String)
    case emptyTitle

    public var errorDescription: String? {
        switch self {
        case .emptyFile:
            return "The feed file is empty"
        case .unreadableFile(let name):
            return "Could not read the feed file \(name)"
        case .fileTooLarge(let name):
            return "The feed file \(name) is too large to read"
        case .invalidXML(let name):
            return "\(name) is not valid XML"
        case .unsupportedFormat(let name):
            return "\(name) is not an RSS or Atom podcast feed"
        case .noEpisodes(let name):
            return "\(name) has no episodes with a title or audio file"
        case .duplicateSubscription(let title):
            return "You already subscribe to \(title)"
        case .subscriptionNotFound:
            return "That podcast subscription no longer exists"
        case .episodeNotFound:
            return "That episode is no longer in the feed"
        case .episodeNotInLibrary(let title):
            return "\(title) is not in your library yet. Import its audio file first"
        case .emptyTitle:
            return "Enter a show name"
        }
    }
}

public struct PodcastFeedEpisode: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var summary: String?
    public var publishedAt: Date?
    public var duration: TimeInterval?
    public var enclosureURL: URL?
    public var link: URL?
    public var inboxState: PodcastEpisodeInboxState

    public init(
        id: String,
        title: String,
        summary: String? = nil,
        publishedAt: Date? = nil,
        duration: TimeInterval? = nil,
        enclosureURL: URL? = nil,
        link: URL? = nil,
        inboxState: PodcastEpisodeInboxState = .inbox
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.publishedAt = publishedAt
        self.duration = duration
        self.enclosureURL = enclosureURL
        self.link = link
        self.inboxState = inboxState
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case summary
        case publishedAt
        case duration
        case enclosureURL
        case link
        case inboxState
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedTitle = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? nil
        let enclosure = PodcastFeedEpisode.decodeURL(container, forKey: .enclosureURL)
        let cleanedTitle = PodcastFeedText.collapsed(decodedTitle ?? "")
        let fallbackTitle = enclosure.map { $0.deletingPathExtension().lastPathComponent } ?? ""
        let title = cleanedTitle.isEmpty ? fallbackTitle : cleanedTitle
        let decodedID = ((try? container.decodeIfPresent(String.self, forKey: .id)) ?? nil) ?? ""
        guard !title.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .title, in: container, debugDescription: "Episode has no title")
        }
        self.id = decodedID.isEmpty ? PodcastFeedText.matchKey(title) : decodedID
        self.title = title
        let summary = ((try? container.decodeIfPresent(String.self, forKey: .summary)) ?? nil) ?? ""
        self.summary = summary.isEmpty ? nil : summary
        self.publishedAt = ((try? container.decodeIfPresent(Date.self, forKey: .publishedAt)) ?? nil)
        if let duration = ((try? container.decodeIfPresent(TimeInterval.self, forKey: .duration)) ?? nil), duration.isFinite, duration > 0 {
            self.duration = duration
        } else {
            self.duration = nil
        }
        self.enclosureURL = enclosure
        self.link = PodcastFeedEpisode.decodeURL(container, forKey: .link)
        let rawState = ((try? container.decodeIfPresent(String.self, forKey: .inboxState)) ?? nil) ?? ""
        self.inboxState = PodcastEpisodeInboxState(rawValue: rawState) ?? .inbox
    }

    private static func decodeURL(_ container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) -> URL? {
        guard let raw = ((try? container.decodeIfPresent(String.self, forKey: key)) ?? nil) else { return nil }
        return PodcastFeedText.url(from: raw)
    }

    public var enclosureFileName: String? {
        guard let enclosureURL else { return nil }
        let name = enclosureURL.lastPathComponent
        return name.isEmpty || name == "/" ? nil : name
    }
}

public struct PodcastSubscription: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var author: String?
    public var summary: String?
    public var websiteURL: URL?
    public var sourcePath: String?
    public var format: PodcastFeedFormat
    public var subscribedAt: Date
    public var lastRefreshedAt: Date?
    public var episodes: [PodcastFeedEpisode]

    public init(
        id: UUID = UUID(),
        title: String,
        author: String? = nil,
        summary: String? = nil,
        websiteURL: URL? = nil,
        sourcePath: String? = nil,
        format: PodcastFeedFormat = .rss,
        subscribedAt: Date = Date(),
        lastRefreshedAt: Date? = nil,
        episodes: [PodcastFeedEpisode] = []
    ) {
        self.id = id
        self.title = PodcastFeedText.collapsed(title)
        self.author = PodcastFeedText.optionalCollapsed(author)
        self.summary = PodcastFeedText.optionalCollapsed(summary)
        self.websiteURL = websiteURL
        self.sourcePath = sourcePath
        self.format = format
        self.subscribedAt = subscribedAt
        self.lastRefreshedAt = lastRefreshedAt
        self.episodes = PodcastSubscriptionCollection.deduplicatedEpisodes(episodes)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case author
        case summary
        case websiteURL
        case sourcePath
        case format
        case subscribedAt
        case lastRefreshedAt
        case episodes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let title = PodcastFeedText.collapsed(((try? container.decodeIfPresent(String.self, forKey: .title)) ?? nil) ?? "")
        guard !title.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .title, in: container, debugDescription: "Subscription has no title")
        }
        self.id = ((try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? nil) ?? UUID()
        self.title = title
        self.author = PodcastFeedText.optionalCollapsed(((try? container.decodeIfPresent(String.self, forKey: .author)) ?? nil))
        self.summary = PodcastFeedText.optionalCollapsed(((try? container.decodeIfPresent(String.self, forKey: .summary)) ?? nil))
        self.websiteURL = PodcastFeedText.url(from: ((try? container.decodeIfPresent(String.self, forKey: .websiteURL)) ?? nil) ?? "")
        self.sourcePath = PodcastFeedText.optionalCollapsed(((try? container.decodeIfPresent(String.self, forKey: .sourcePath)) ?? nil))
        let rawFormat = ((try? container.decodeIfPresent(String.self, forKey: .format)) ?? nil) ?? ""
        self.format = PodcastFeedFormat(rawValue: rawFormat) ?? .rss
        self.subscribedAt = ((try? container.decodeIfPresent(Date.self, forKey: .subscribedAt)) ?? nil) ?? Date(timeIntervalSince1970: 0)
        self.lastRefreshedAt = ((try? container.decodeIfPresent(Date.self, forKey: .lastRefreshedAt)) ?? nil)
        self.episodes = PodcastSubscriptionCollection.deduplicatedEpisodes(PodcastSubscription.decodeEpisodes(from: container))
    }

    private static func decodeEpisodes(from container: KeyedDecodingContainer<CodingKeys>) -> [PodcastFeedEpisode] {
        guard var array = try? container.nestedUnkeyedContainer(forKey: .episodes) else { return [] }
        var episodes: [PodcastFeedEpisode] = []
        while !array.isAtEnd {
            if let episode = try? array.decode(PodcastFeedEpisode.self) {
                episodes.append(episode)
            } else if (try? array.decode(SkippedPodcastFeedEntry.self)) == nil {
                break
            }
        }
        return episodes
    }

    public func count(in state: PodcastEpisodeInboxState) -> Int {
        episodes.filter { $0.inboxState == state }.count
    }

    public var inboxCount: Int {
        count(in: .inbox)
    }
}

public struct ParsedPodcastFeed: Equatable, Sendable {
    public var title: String
    public var author: String?
    public var summary: String?
    public var websiteURL: URL?
    public var format: PodcastFeedFormat
    public var episodes: [PodcastFeedEpisode]

    public init(
        title: String,
        author: String? = nil,
        summary: String? = nil,
        websiteURL: URL? = nil,
        format: PodcastFeedFormat,
        episodes: [PodcastFeedEpisode]
    ) {
        self.title = title
        self.author = author
        self.summary = summary
        self.websiteURL = websiteURL
        self.format = format
        self.episodes = episodes
    }
}

public enum PodcastFeedText {
    public static func collapsed(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }

    public static func optionalCollapsed(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let value = collapsed(raw)
        return value.isEmpty ? nil : value
    }

    public static func matchKey(_ raw: String) -> String {
        collapsed(raw).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    public static func url(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed)
        }
        return URL(string: trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed)
    }

    public static func plainText(fromHTML raw: String) -> String {
        var text = ""
        var insideTag = false
        for character in raw {
            if character == "<" {
                insideTag = true
                text.append(" ")
            } else if character == ">" {
                insideTag = false
            } else if !insideTag {
                text.append(character)
            }
        }
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        return collapsed(text)
    }

    public static func duration(from raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 3 else { return nil }
        var total: Double = 0
        for (index, part) in parts.enumerated() {
            let piece = part.trimmingCharacters(in: .whitespaces)
            guard let value = Double(piece), value.isFinite, value >= 0 else { return nil }
            if index > 0, value >= 60 { return nil }
            total = total * 60 + value
        }
        return total > 0 ? total : nil
    }

    public static func date(from raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: trimmed) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: trimmed) { return date }
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, dd MMM yyyy HH:mm Z",
            "dd MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd"
        ]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }

    public static func durationText(_ duration: TimeInterval?) -> String? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        let seconds = Int(duration.rounded())
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let rest = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }
}

public enum PodcastFeedParser {
    public static let maximumFileSize = 20 * 1024 * 1024

    public static func parse(_ data: Data, sourceName: String) throws -> ParsedPodcastFeed {
        guard !data.isEmpty else { throw PodcastFeedError.emptyFile }
        guard data.count <= maximumFileSize else { throw PodcastFeedError.fileTooLarge(sourceName) }
        let builder = PodcastFeedXMLBuilder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        parser.shouldProcessNamespaces = false
        let parsed = parser.parse()
        if !parsed || builder.sawError {
            if let format = builder.detectedFormat, builder.hasFeedContent {
                return try builder.build(format: format, sourceName: sourceName)
            }
            throw PodcastFeedError.invalidXML(sourceName)
        }
        guard let format = builder.detectedFormat else {
            throw PodcastFeedError.unsupportedFormat(sourceName)
        }
        return try builder.build(format: format, sourceName: sourceName)
    }

    public static func parseFile(at url: URL) throws -> ParsedPodcastFeed {
        let name = url.lastPathComponent
        guard let data = try? Data(contentsOf: url) else {
            throw PodcastFeedError.unreadableFile(name)
        }
        return try parse(data, sourceName: name)
    }
}

final class PodcastFeedXMLBuilder: NSObject, XMLParserDelegate {
    struct DraftEpisode {
        var guid: String?
        var title = ""
        var summary = ""
        var content = ""
        var published = ""
        var duration = ""
        var enclosure = ""
        var link = ""
    }

    private(set) var detectedFormat: PodcastFeedFormat?
    private(set) var sawError = false
    private var depth = 0
    private var channelDepth: Int?
    private var feedTitle = ""
    private var feedAuthor = ""
    private var feedItunesAuthor = ""
    private var feedSummary = ""
    private var feedLink = ""
    private var episodes: [DraftEpisode] = []
    private var current: DraftEpisode?
    private var elementStack: [String] = []
    private var textStack: [String] = []
    private var insideAuthor = false

    var hasFeedContent: Bool {
        !feedTitle.isEmpty || !episodes.isEmpty
    }

    private static func localName(_ name: String) -> String {
        let lowered = name.lowercased()
        if let colon = lowered.lastIndex(of: ":") {
            return String(lowered[lowered.index(after: colon)...])
        }
        return lowered
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        depth += 1
        let name = PodcastFeedXMLBuilder.localName(elementName)
        elementStack.append(name)
        textStack.append("")
        if detectedFormat == nil, depth == 1 {
            if name == "rss" || name == "rdf" {
                detectedFormat = .rss
            } else if name == "feed" {
                detectedFormat = .atom
            }
            return
        }
        guard let format = detectedFormat else { return }
        switch format {
        case .rss:
            if name == "channel", channelDepth == nil {
                channelDepth = depth
            } else if name == "item" || name == "entry", current == nil {
                current = DraftEpisode()
            } else if current != nil, name == "enclosure", current?.enclosure.isEmpty ?? false {
                current?.enclosure = attributeDict["url"] ?? ""
            }
        case .atom:
            if name == "entry", current == nil {
                current = DraftEpisode()
            } else if name == "author", current == nil {
                insideAuthor = true
            } else if name == "link" {
                let href = attributeDict["href"] ?? ""
                let rel = (attributeDict["rel"] ?? "alternate").lowercased()
                let type = (attributeDict["type"] ?? "").lowercased()
                if var episode = current {
                    if rel == "enclosure" || type.hasPrefix("audio/") {
                        if episode.enclosure.isEmpty { episode.enclosure = href }
                    } else if rel == "alternate", episode.link.isEmpty {
                        episode.link = href
                    }
                    current = episode
                } else if rel == "alternate", feedLink.isEmpty {
                    feedLink = href
                }
            }
        }
    }

    private func appendText(_ string: String) {
        if textStack.isEmpty {
            textStack.append("")
        }
        textStack[textStack.count - 1] += string
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        appendText(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let string = String(data: CDATABlock, encoding: .utf8) {
            appendText(string)
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = textStack.popLast() ?? ""
        if !textStack.isEmpty {
            textStack[textStack.count - 1] += value
        }
        defer {
            depth -= 1
            if !elementStack.isEmpty { elementStack.removeLast() }
        }
        let name = PodcastFeedXMLBuilder.localName(elementName)
        guard let format = detectedFormat else { return }
        if var episode = current {
            let isEpisodeElement = (format == .rss && (name == "item" || name == "entry")) || (format == .atom && name == "entry")
            if isEpisodeElement {
                episodes.append(episode)
                current = nil
                return
            }
            switch name {
            case "title":
                if episode.title.isEmpty { episode.title = value }
            case "guid", "id":
                if episode.guid == nil {
                    let guid = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !guid.isEmpty { episode.guid = guid }
                }
            case "description", "summary", "subtitle":
                if episode.summary.isEmpty { episode.summary = value }
            case "content", "encoded":
                if episode.content.isEmpty { episode.content = value }
            case "pubdate", "published", "updated", "date":
                if episode.published.isEmpty || name == "published" { episode.published = value }
            case "duration":
                if episode.duration.isEmpty { episode.duration = value }
            case "link":
                if format == .rss, episode.link.isEmpty { episode.link = value }
            case "enclosure":
                if episode.enclosure.isEmpty, let resource = attributeResource(value) { episode.enclosure = resource }
            default:
                break
            }
            current = episode
            return
        }
        if format == .rss, let channelDepth, depth != channelDepth + 1 { return }
        if format == .atom, depth != 2, !(insideAuthor && name == "name") { return }
        switch name {
        case "title":
            if feedTitle.isEmpty { feedTitle = value }
        case "author":
            if format == .atom {
                insideAuthor = false
            } else if feedAuthor.isEmpty {
                feedAuthor = value
            }
        case "name":
            if insideAuthor, feedAuthor.isEmpty { feedAuthor = value }
        case "managingeditor", "creator":
            if feedAuthor.isEmpty { feedAuthor = value }
        case "description", "subtitle":
            if feedSummary.isEmpty { feedSummary = value }
        case "link":
            if format == .rss, feedLink.isEmpty { feedLink = value }
        default:
            break
        }
        if elementName.lowercased() == "itunes:author", feedItunesAuthor.isEmpty {
            feedItunesAuthor = value
        }
    }

    private func attributeResource(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        sawError = true
    }

    func build(format: PodcastFeedFormat, sourceName: String) throws -> ParsedPodcastFeed {
        var built: [PodcastFeedEpisode] = []
        var seen = Set<String>()
        for draft in episodes {
            let enclosure = PodcastFeedText.url(from: draft.enclosure)
            var title = PodcastFeedText.collapsed(draft.title)
            if title.isEmpty, let enclosure {
                title = enclosure.deletingPathExtension().lastPathComponent
            }
            guard !title.isEmpty else { continue }
            let id: String
            if let guid = draft.guid, !guid.isEmpty {
                id = guid
            } else if let enclosure {
                id = enclosure.absoluteString
            } else {
                id = PodcastFeedText.matchKey(title) + "|" + draft.published.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard seen.insert(id).inserted else { continue }
            let rawSummary = draft.summary.isEmpty ? draft.content : draft.summary
            let summary = PodcastFeedText.plainText(fromHTML: rawSummary)
            built.append(PodcastFeedEpisode(
                id: id,
                title: title,
                summary: summary.isEmpty ? nil : summary,
                publishedAt: PodcastFeedText.date(from: draft.published),
                duration: PodcastFeedText.duration(from: draft.duration),
                enclosureURL: enclosure,
                link: PodcastFeedText.url(from: draft.link)
            ))
        }
        guard !built.isEmpty else { throw PodcastFeedError.noEpisodes(sourceName) }
        var title = PodcastFeedText.collapsed(feedTitle)
        if title.isEmpty {
            title = URL(fileURLWithPath: sourceName).deletingPathExtension().lastPathComponent
        }
        if title.isEmpty { title = "Untitled Feed" }
        let author = PodcastFeedText.optionalCollapsed(feedItunesAuthor.isEmpty ? feedAuthor : feedItunesAuthor)
        let summary = PodcastFeedText.plainText(fromHTML: feedSummary)
        return ParsedPodcastFeed(
            title: title,
            author: author,
            summary: summary.isEmpty ? nil : summary,
            websiteURL: PodcastFeedText.url(from: feedLink),
            format: format,
            episodes: built
        )
    }
}

public enum PodcastSubscriptionCollection {
    public static func normalized(_ subscriptions: [PodcastSubscription]) -> [PodcastSubscription] {
        var seenIDs = Set<UUID>()
        var seenTitles = Set<String>()
        var result: [PodcastSubscription] = []
        for subscription in subscriptions {
            guard !subscription.title.isEmpty else { continue }
            guard seenIDs.insert(subscription.id).inserted else { continue }
            guard seenTitles.insert(PodcastFeedText.matchKey(subscription.title)).inserted else { continue }
            result.append(subscription)
        }
        return result
    }

    public static func deduplicatedEpisodes(_ episodes: [PodcastFeedEpisode]) -> [PodcastFeedEpisode] {
        var seen = Set<String>()
        return episodes.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
    }

    public static func subscription(matchingTitle title: String, in subscriptions: [PodcastSubscription]) -> PodcastSubscription? {
        let key = PodcastFeedText.matchKey(title)
        return subscriptions.first { PodcastFeedText.matchKey($0.title) == key }
    }

    public static func subscription(from feed: ParsedPodcastFeed, sourcePath: String?, now: Date) -> PodcastSubscription {
        PodcastSubscription(
            title: feed.title,
            author: feed.author,
            summary: feed.summary,
            websiteURL: feed.websiteURL,
            sourcePath: sourcePath,
            format: feed.format,
            subscribedAt: now,
            lastRefreshedAt: now,
            episodes: feed.episodes
        )
    }

    public static func refreshed(_ subscription: PodcastSubscription, with feed: ParsedPodcastFeed, sourcePath: String?, now: Date) -> (subscription: PodcastSubscription, newEpisodeCount: Int) {
        var previousByID: [String: PodcastFeedEpisode] = [:]
        var previousByTitle: [String: PodcastFeedEpisode] = [:]
        for episode in subscription.episodes {
            previousByID[episode.id] = episode
            let key = PodcastFeedText.matchKey(episode.title)
            if previousByTitle[key] == nil { previousByTitle[key] = episode }
        }
        var merged: [PodcastFeedEpisode] = []
        var usedPrevious = Set<String>()
        var newCount = 0
        for var episode in feed.episodes {
            if let previous = previousByID[episode.id] ?? previousByTitle[PodcastFeedText.matchKey(episode.title)] {
                episode.inboxState = previous.inboxState
                usedPrevious.insert(previous.id)
            } else {
                newCount += 1
            }
            merged.append(episode)
        }
        let feedIDs = Set(merged.map(\.id))
        for episode in subscription.episodes where !usedPrevious.contains(episode.id) && !feedIDs.contains(episode.id) {
            merged.append(episode)
        }
        var updated = subscription
        updated.author = feed.author ?? subscription.author
        updated.summary = feed.summary ?? subscription.summary
        updated.websiteURL = feed.websiteURL ?? subscription.websiteURL
        updated.format = feed.format
        if let sourcePath { updated.sourcePath = sourcePath }
        updated.lastRefreshedAt = now
        updated.episodes = deduplicatedEpisodes(merged)
        return (updated, newCount)
    }

    public static func localTrack(for episode: PodcastFeedEpisode, showTitle: String, in library: [AudioTrack]) -> AudioTrack? {
        if let fileName = episode.enclosureFileName?.lowercased(),
           let match = library.first(where: { $0.url.lastPathComponent.lowercased() == fileName }) {
            return match
        }
        let titleKey = PodcastFeedText.matchKey(episode.title)
        guard !titleKey.isEmpty else { return nil }
        let showKey = PodcastFeedText.matchKey(showTitle)
        let titleMatches = library.filter { PodcastFeedText.matchKey($0.title) == titleKey }
        if let sameShow = titleMatches.first(where: { track in
            [track.album, track.artist].compactMap { $0 }.contains { PodcastFeedText.matchKey($0) == showKey }
        }) {
            return sameShow
        }
        return titleMatches.count == 1 ? titleMatches[0] : nil
    }
}

struct SkippedPodcastFeedEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedPodcastFeedEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedPodcastFeedEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

extension LibrarySnapshot {
    static func decodePodcastSubscriptions(from decoder: Decoder) -> [PodcastSubscription] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotPodcastKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .podcastSubscriptions) else { return [] }
        var subscriptions: [PodcastSubscription] = []
        while !array.isAtEnd {
            if let subscription = try? array.decode(PodcastSubscription.self) {
                subscriptions.append(subscription)
            } else if (try? array.decode(SkippedPodcastFeedEntry.self)) == nil {
                break
            }
        }
        return PodcastSubscriptionCollection.normalized(subscriptions)
    }
}

enum LibrarySnapshotPodcastKeys: String, CodingKey {
    case podcastSubscriptions
}
