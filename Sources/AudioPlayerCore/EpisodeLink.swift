import Foundation

public enum EpisodeLinkCategory: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case resource
    case book
    case article
    case tool
    case sponsor
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .resource: return "Resource"
        case .book: return "Book"
        case .article: return "Article"
        case .tool: return "Tool"
        case .sponsor: return "Sponsor"
        case .other: return "Other"
        }
    }

    public var systemImage: String {
        switch self {
        case .resource: return "link"
        case .book: return "book.closed"
        case .article: return "doc.text"
        case .tool: return "wrench.and.screwdriver"
        case .sponsor: return "megaphone"
        case .other: return "bookmark"
        }
    }
}

public enum EpisodeLinkFilter: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case all
    case currentTrack
    case withTimestamp
    case resource
    case book
    case article
    case tool
    case sponsor
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All"
        case .currentTrack: return "Current Track"
        case .withTimestamp: return "Timestamped"
        case .resource: return "Resource"
        case .book: return "Book"
        case .article: return "Article"
        case .tool: return "Tool"
        case .sponsor: return "Sponsor"
        case .other: return "Other"
        }
    }
}

public enum EpisodeLinkSortOrder: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case newestFirst
    case timestampAscending
    case titleAscending

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .newestFirst: return "Newest First"
        case .timestampAscending: return "Timestamp"
        case .titleAscending: return "Title"
        }
    }
}

public enum EpisodeLinkError: Error, Equatable, Sendable {
    case trackMissing
    case emptyTitle
    case titleTooLong(maxLength: Int)
    case invalidURL
    case noteTooLong(maxLength: Int)
    case negativeTimestamp
    case duplicateURL
    case linkNotFound
    case limitReached(maxCount: Int)
    case noLinksExtracted

    public var message: String {
        switch self {
        case .trackMissing:
            return "That track is no longer in your library."
        case .emptyTitle:
            return "Enter a title for this link."
        case .titleTooLong(let maxLength):
            return "Link title must be \(maxLength) characters or fewer."
        case .invalidURL:
            return "Enter a valid http or https link URL."
        case .noteTooLong(let maxLength):
            return "Link note must be \(maxLength) characters or fewer."
        case .negativeTimestamp:
            return "Link timestamp cannot be negative."
        case .duplicateURL:
            return "This URL is already saved for that track."
        case .linkNotFound:
            return "That saved link could not be found."
        case .limitReached(let maxCount):
            return "You can save up to \(maxCount) episode links."
        case .noLinksExtracted:
            return "No valid http or https links were found in the pasted text."
        }
    }
}

public struct EpisodeLink: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var trackID: UUID
    public var title: String
    public var urlString: String
    public var timestamp: TimeInterval?
    public var category: EpisodeLinkCategory
    public var note: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        title: String,
        urlString: String,
        timestamp: TimeInterval? = nil,
        category: EpisodeLinkCategory = .resource,
        note: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.trackID = trackID
        self.title = title
        self.urlString = urlString
        self.timestamp = timestamp
        self.category = category
        self.note = note
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var url: URL? {
        URL(string: urlString)
    }

    public var hostLabel: String {
        guard let host = url?.host?.lowercased(), !host.isEmpty else {
            return urlString
        }
        if host.hasPrefix("www.") {
            return String(host.dropFirst(4))
        }
        return host
    }
}

public struct EpisodeLinkExtractedCandidate: Equatable, Hashable, Sendable {
    public var title: String
    public var urlString: String
    public var timestamp: TimeInterval?

    public init(title: String, urlString: String, timestamp: TimeInterval? = nil) {
        self.title = title
        self.urlString = urlString
        self.timestamp = timestamp
    }
}

public enum EpisodeLinkLog {
    public static let maxCount = 2_000
    public static let maxTitleLength = 160
    public static let maxNoteLength = 400
    public static let maxURLLength = 2_048

    public static func normalizeURLString(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxURLLength else { return nil }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty,
              let url = components.url else {
            return nil
        }
        return url.absoluteString
    }

    public static func canonicalURLKey(_ raw: String) -> String {
        guard let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased() else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        var path = components.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        let portPart = components.port.map { ":\($0)" } ?? ""
        let queryPart = components.percentEncodedQuery.map { "?\($0)" } ?? ""
        return "\(scheme):\(host)\(portPart)\(path)\(queryPart)"
    }

    public static func defaultTitle(for urlString: String) -> String {
        guard let components = URLComponents(string: urlString),
              let host = components.host, !host.isEmpty else {
            return String(urlString.prefix(maxTitleLength))
        }
        let cleanHost = host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let pathSegments = components.path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        if let last = pathSegments.last, !last.isEmpty {
            let readable = last
                .replacingOccurrences(of: "-", with: " ")
                .replacingOccurrences(of: "_", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !readable.isEmpty {
                return String("\(cleanHost) - \(readable)".prefix(maxTitleLength))
            }
        }
        return String(cleanHost.prefix(maxTitleLength))
    }

    public static func normalized(_ links: [EpisodeLink]) -> [EpisodeLink] {
        var result: [EpisodeLink] = []
        var seenIDs = Set<UUID>()
        var seenTrackURLs = Set<String>()
        for item in links {
            guard !seenIDs.contains(item.id) else { continue }
            guard let cleanURL = normalizeURLString(item.urlString) else { continue }
            let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalTitle = trimmedTitle.isEmpty
                ? defaultTitle(for: cleanURL)
                : String(trimmedTitle.prefix(maxTitleLength))
            let finalNote = String(item.note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNoteLength))
            let finalTimestamp: TimeInterval?
            if let ts = item.timestamp, ts.isFinite, ts >= 0 {
                finalTimestamp = ts
            } else {
                finalTimestamp = nil
            }
            let dedupKey = "\(item.trackID.uuidString)|\(canonicalURLKey(cleanURL))"
            guard !seenTrackURLs.contains(dedupKey) else { continue }
            seenIDs.insert(item.id)
            seenTrackURLs.insert(dedupKey)
            result.append(
                EpisodeLink(
                    id: item.id,
                    trackID: item.trackID,
                    title: finalTitle,
                    urlString: cleanURL,
                    timestamp: finalTimestamp,
                    category: item.category,
                    note: finalNote,
                    createdAt: item.createdAt,
                    updatedAt: item.updatedAt
                )
            )
            if result.count >= maxCount {
                break
            }
        }
        return result
    }

    public static func add(
        to links: [EpisodeLink],
        trackID: UUID,
        title: String,
        urlString: String,
        timestamp: TimeInterval?,
        category: EpisodeLinkCategory,
        note: String,
        now: Date = Date(),
        id: UUID = UUID()
    ) -> Result<(links: [EpisodeLink], link: EpisodeLink), EpisodeLinkError> {
        let current = normalized(links)
        if current.count >= maxCount {
            return .failure(.limitReached(maxCount: maxCount))
        }
        guard let cleanURL = normalizeURLString(urlString) else {
            return .failure(.invalidURL)
        }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty {
            return .failure(.emptyTitle)
        }
        if trimmedTitle.count > maxTitleLength {
            return .failure(.titleTooLong(maxLength: maxTitleLength))
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedNote.count > maxNoteLength {
            return .failure(.noteTooLong(maxLength: maxNoteLength))
        }
        if let ts = timestamp, (!ts.isFinite || ts < 0) {
            return .failure(.negativeTimestamp)
        }
        let key = canonicalURLKey(cleanURL)
        if current.contains(where: { $0.trackID == trackID && canonicalURLKey($0.urlString) == key }) {
            return .failure(.duplicateURL)
        }
        let link = EpisodeLink(
            id: id,
            trackID: trackID,
            title: trimmedTitle,
            urlString: cleanURL,
            timestamp: timestamp,
            category: category,
            note: trimmedNote,
            createdAt: now,
            updatedAt: now
        )
        var updated = current
        updated.insert(link, at: 0)
        return .success((updated, link))
    }

    public static func update(
        in links: [EpisodeLink],
        id: UUID,
        title: String,
        urlString: String,
        timestamp: TimeInterval?,
        category: EpisodeLinkCategory,
        note: String,
        now: Date = Date()
    ) -> Result<(links: [EpisodeLink], link: EpisodeLink), EpisodeLinkError> {
        var current = normalized(links)
        guard let index = current.firstIndex(where: { $0.id == id }) else {
            return .failure(.linkNotFound)
        }
        guard let cleanURL = normalizeURLString(urlString) else {
            return .failure(.invalidURL)
        }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty {
            return .failure(.emptyTitle)
        }
        if trimmedTitle.count > maxTitleLength {
            return .failure(.titleTooLong(maxLength: maxTitleLength))
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedNote.count > maxNoteLength {
            return .failure(.noteTooLong(maxLength: maxNoteLength))
        }
        if let ts = timestamp, (!ts.isFinite || ts < 0) {
            return .failure(.negativeTimestamp)
        }
        let trackID = current[index].trackID
        let key = canonicalURLKey(cleanURL)
        if current.contains(where: { $0.id != id && $0.trackID == trackID && canonicalURLKey($0.urlString) == key }) {
            return .failure(.duplicateURL)
        }
        var updatedLink = current[index]
        updatedLink.title = trimmedTitle
        updatedLink.urlString = cleanURL
        updatedLink.timestamp = timestamp
        updatedLink.category = category
        updatedLink.note = trimmedNote
        updatedLink.updatedAt = now
        current[index] = updatedLink
        return .success((current, updatedLink))
    }

    public static func remove(from links: [EpisodeLink], id: UUID) -> Result<[EpisodeLink], EpisodeLinkError> {
        var current = normalized(links)
        guard let index = current.firstIndex(where: { $0.id == id }) else {
            return .failure(.linkNotFound)
        }
        current.remove(at: index)
        return .success(current)
    }

    public static func removeAll(forTrackID trackID: UUID, from links: [EpisodeLink]) -> [EpisodeLink] {
        normalized(links).filter { $0.trackID != trackID }
    }

    public static func prune(_ links: [EpisodeLink], keeping presentTrackIDs: Set<UUID>) -> [EpisodeLink] {
        normalized(links).filter { presentTrackIDs.contains($0.trackID) }
    }

    public static func parseLeadingTimestamp(in line: String) -> TimeInterval? {
        let pattern = #"(?:^|[\s\[(])(\d{1,2}):(\d{2})(?::(\d{2}))?(?:$|[\s\]),:-])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsLine = line as NSString
        let range = NSRange(location: 0, length: nsLine.length)
        guard let match = regex.firstMatch(in: line, range: range) else { return nil }
        let first = Int(nsLine.substring(with: match.range(at: 1))) ?? 0
        let second = Int(nsLine.substring(with: match.range(at: 2))) ?? 0
        if match.range(at: 3).location != NSNotFound {
            let third = Int(nsLine.substring(with: match.range(at: 3))) ?? 0
            guard second < 60, third < 60 else { return nil }
            return TimeInterval(first * 3600 + second * 60 + third)
        }
        guard second < 60 else { return nil }
        return TimeInterval(first * 60 + second)
    }

    public static func extractFromShowNotes(_ text: String) -> [EpisodeLinkExtractedCandidate] {
        var candidates: [EpisodeLinkExtractedCandidate] = []
        var seenKeys = Set<String>()
        let markdownPattern = #"\[([^\[\]]{1,160})\]\((https?://[^\s\)]+)\)"#
        let bareURLPattern = #"https?://[^\s<>\"'\)\]]+"#
        let markdownRegex = try? NSRegularExpression(pattern: markdownPattern)
        let bareRegex = try? NSRegularExpression(pattern: bareURLPattern)

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let timestamp = parseLeadingTimestamp(in: line)
            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            var matchedRanges: [NSRange] = []

            if let markdownRegex {
                for match in markdownRegex.matches(in: line, range: fullRange) {
                    matchedRanges.append(match.range)
                    let rawTitle = nsLine.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    let rawURL = trimTrailingPunctuation(nsLine.substring(with: match.range(at: 2)))
                    guard let cleanURL = normalizeURLString(rawURL) else { continue }
                    let key = canonicalURLKey(cleanURL)
                    guard !seenKeys.contains(key) else { continue }
                    seenKeys.insert(key)
                    let title = rawTitle.isEmpty ? defaultTitle(for: cleanURL) : String(rawTitle.prefix(maxTitleLength))
                    candidates.append(EpisodeLinkExtractedCandidate(title: title, urlString: cleanURL, timestamp: timestamp))
                }
            }

            if let bareRegex {
                for match in bareRegex.matches(in: line, range: fullRange) {
                    let overlapsMarkdown = matchedRanges.contains { NSIntersectionRange($0, match.range).length > 0 }
                    if overlapsMarkdown { continue }
                    let rawURL = trimTrailingPunctuation(nsLine.substring(with: match.range))
                    guard let cleanURL = normalizeURLString(rawURL) else { continue }
                    let key = canonicalURLKey(cleanURL)
                    guard !seenKeys.contains(key) else { continue }
                    seenKeys.insert(key)
                    let prefixText = nsLine.substring(to: match.range.location)
                    let title = cleanPrefixTitle(prefixText) ?? defaultTitle(for: cleanURL)
                    candidates.append(EpisodeLinkExtractedCandidate(title: title, urlString: cleanURL, timestamp: timestamp))
                }
            }
        }
        return candidates
    }

    public static func importFromShowNotes(
        into links: [EpisodeLink],
        trackID: UUID,
        text: String,
        defaultCategory: EpisodeLinkCategory = .resource,
        now: Date = Date()
    ) -> Result<(links: [EpisodeLink], addedCount: Int, skippedCount: Int), EpisodeLinkError> {
        let extracted = extractFromShowNotes(text)
        guard !extracted.isEmpty else {
            return .failure(.noLinksExtracted)
        }
        var current = normalized(links)
        var addedCount = 0
        var skippedCount = 0
        for candidate in extracted {
            if current.count >= maxCount {
                skippedCount += 1
                continue
            }
            let key = canonicalURLKey(candidate.urlString)
            if current.contains(where: { $0.trackID == trackID && canonicalURLKey($0.urlString) == key }) {
                skippedCount += 1
                continue
            }
            let link = EpisodeLink(
                trackID: trackID,
                title: String(candidate.title.prefix(maxTitleLength)),
                urlString: candidate.urlString,
                timestamp: candidate.timestamp,
                category: defaultCategory,
                note: "",
                createdAt: now,
                updatedAt: now
            )
            current.insert(link, at: 0)
            addedCount += 1
        }
        return .success((current, addedCount, skippedCount))
    }

    public static func filtered(
        _ links: [EpisodeLink],
        filter: EpisodeLinkFilter,
        currentTrackID: UUID?,
        search: String,
        sort: EpisodeLinkSortOrder,
        trackTitle: (UUID) -> String?
    ) -> [EpisodeLink] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredItems = links.filter { link in
            switch filter {
            case .all:
                break
            case .currentTrack:
                guard let currentTrackID, link.trackID == currentTrackID else { return false }
            case .withTimestamp:
                guard link.timestamp != nil else { return false }
            case .resource:
                guard link.category == .resource else { return false }
            case .book:
                guard link.category == .book else { return false }
            case .article:
                guard link.category == .article else { return false }
            case .tool:
                guard link.category == .tool else { return false }
            case .sponsor:
                guard link.category == .sponsor else { return false }
            case .other:
                guard link.category == .other else { return false }
            }
            if query.isEmpty {
                return true
            }
            let trackName = trackTitle(link.trackID)?.lowercased() ?? ""
            return link.title.lowercased().contains(query)
                || link.urlString.lowercased().contains(query)
                || link.note.lowercased().contains(query)
                || link.category.title.lowercased().contains(query)
                || trackName.contains(query)
        }
        switch sort {
        case .newestFirst:
            return filteredItems.sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .timestampAscending:
            return filteredItems.sorted { lhs, rhs in
                switch (lhs.timestamp, rhs.timestamp) {
                case (let l?, let r?):
                    if l != r { return l < r }
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    break
                }
                return lhs.updatedAt > rhs.updatedAt
            }
        case .titleAscending:
            return filteredItems.sorted { lhs, rhs in
                let cmp = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return lhs.updatedAt > rhs.updatedAt
            }
        }
    }

    private static func trimTrailingPunctuation(_ raw: String) -> String {
        var s = raw
        let trailing: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]"]
        while let last = s.last, trailing.contains(last) {
            s.removeLast()
        }
        return s
    }

    private static func cleanPrefixTitle(_ prefix: String) -> String? {
        var cleaned = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let timestampPrefixPattern = #"^[\s\-\*•\[\(]*\d{1,2}:\d{2}(?::\d{2})?[\]\)\s\-:]*"#
        if let regex = try? NSRegularExpression(pattern: timestampPrefixPattern) {
            let range = NSRange(location: 0, length: (cleaned as NSString).length)
            cleaned = regex.stringByReplacingMatches(in: cleaned, range: range, withTemplate: "")
        }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " \t-:*•–—"))
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(maxTitleLength))
    }
}

struct SkippedEpisodeLinkEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedEpisodeLinkEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedEpisodeLinkEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotEpisodeLinkKeys: String, CodingKey {
    case episodeLinks
}

extension LibrarySnapshot {
    static func decodeEpisodeLinks(from decoder: Decoder) -> [EpisodeLink] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotEpisodeLinkKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .episodeLinks) else { return [] }
        var links: [EpisodeLink] = []
        while !array.isAtEnd {
            if let item = try? array.decode(EpisodeLink.self) {
                links.append(item)
            } else if (try? array.decode(SkippedEpisodeLinkEntry.self)) == nil {
                break
            }
        }
        return EpisodeLinkLog.normalized(links)
    }
}
