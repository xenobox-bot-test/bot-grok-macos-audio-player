import Foundation

public enum OPMLCatalogSortOrder: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case titleAscending
    case folderThenTitle
    case newestFirst

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .titleAscending: return "Title (A–Z)"
        case .folderThenTitle: return "Folder, then Title"
        case .newestFirst: return "Newest Added"
        }
    }
}

public enum OPMLAuditIssueKind: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case duplicateFeedURL
    case insecureHTTP
    case missingFolder
    case unlinkedShow

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .duplicateFeedURL: return "Duplicate Feed"
        case .insecureHTTP: return "Insecure HTTP"
        case .missingFolder: return "Uncategorized"
        case .unlinkedShow: return "Not Linked Locally"
        }
    }
}

public struct OPMLAuditIssue: Identifiable, Equatable, Sendable {
    public let id: String
    public let entryID: UUID
    public let entryTitle: String
    public let kind: OPMLAuditIssueKind
    public let detail: String

    public init(entryID: UUID, entryTitle: String, kind: OPMLAuditIssueKind, detail: String) {
        self.id = "\(entryID.uuidString)-\(kind.rawValue)"
        self.entryID = entryID
        self.entryTitle = entryTitle
        self.kind = kind
        self.detail = detail
    }
}

public struct OPMLSubscriptionEntry: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var feedURL: String
    public var siteURL: String
    public var folderName: String
    public var notes: String
    public var isMuted: Bool
    public var linkedShowKey: String?
    public var addedAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        feedURL: String,
        siteURL: String = "",
        folderName: String = "",
        notes: String = "",
        isMuted: Bool = false,
        linkedShowKey: String? = nil,
        addedAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.feedURL = feedURL
        self.siteURL = siteURL
        self.folderName = folderName
        self.notes = notes
        self.isMuted = isMuted
        self.linkedShowKey = linkedShowKey
        self.addedAt = addedAt
        self.updatedAt = updatedAt
    }

    public var normalizedFeedKey: String {
        OPMLCatalogEngine.normalizedFeedKey(feedURL)
    }
}

public struct OPMLImportPreview: Equatable, Sendable {
    public let totalParsed: Int
    public let newEntries: [OPMLSubscriptionEntry]
    public let duplicateFeedURLs: [String]
    public let invalidCount: Int

    public init(
        totalParsed: Int,
        newEntries: [OPMLSubscriptionEntry],
        duplicateFeedURLs: [String],
        invalidCount: Int
    ) {
        self.totalParsed = totalParsed
        self.newEntries = newEntries
        self.duplicateFeedURLs = duplicateFeedURLs
        self.invalidCount = invalidCount
    }
}

public struct OPMLCatalogPreferences: Codable, Equatable, Sendable {
    public var entries: [OPMLSubscriptionEntry]
    public var selectedFolder: String?
    public var sortOrder: OPMLCatalogSortOrder
    public var excludeMutedFromExport: Bool

    public init(
        entries: [OPMLSubscriptionEntry] = [],
        selectedFolder: String? = nil,
        sortOrder: OPMLCatalogSortOrder = .folderThenTitle,
        excludeMutedFromExport: Bool = false
    ) {
        self.entries = entries
        self.selectedFolder = selectedFolder
        self.sortOrder = sortOrder
        self.excludeMutedFromExport = excludeMutedFromExport
    }

    public static let standard = OPMLCatalogPreferences()
}

public enum OPMLCatalogError: Error, LocalizedError, Equatable, Sendable {
    case emptyTitle
    case invalidFeedURL
    case invalidSiteURL
    case duplicateFeedURL(String)
    case entryNotFound
    case emptyOPML
    case malformedOPML
    case noEntriesToExport

    public var errorDescription: String? {
        switch self {
        case .emptyTitle:
            return "Podcast title cannot be empty."
        case .invalidFeedURL:
            return "Feed URL must be a valid http or https URL."
        case .invalidSiteURL:
            return "Website URL must be empty or a valid http or https URL."
        case .duplicateFeedURL(let url):
            return "A subscription with feed URL \"\(url)\" already exists."
        case .entryNotFound:
            return "Subscription entry could not be found."
        case .emptyOPML:
            return "OPML text is empty."
        case .malformedOPML:
            return "Could not parse OPML XML document."
        case .noEntriesToExport:
            return "There are no subscriptions to export."
        }
    }
}

private final class OPMLXMLParserDelegate: NSObject, XMLParserDelegate {
    struct ParsedOutline {
        let title: String
        let feedURL: String
        let siteURL: String
        let folderName: String
        let notes: String
    }

    var parsedOutlines: [ParsedOutline] = []
    var invalidCount = 0
    var didSeeOPML = false
    private var folderStack: [String] = []
    private var pushedFolderFlags: [Bool] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lower = elementName.lowercased()
        if lower == "opml" {
            didSeeOPML = true
            return
        }
        guard lower == "outline" else { return }
        var normalizedAttrs: [String: String] = [:]
        for (key, value) in attributeDict {
            normalizedAttrs[key.lowercased()] = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let xmlUrl = normalizedAttrs["xmlurl"] ?? ""
        let title = normalizedAttrs["title"] ?? normalizedAttrs["text"] ?? ""
        if !xmlUrl.isEmpty {
            if OPMLCatalogEngine.isValidWebURL(xmlUrl) {
                let effectiveTitle = title.isEmpty ? xmlUrl : title
                let htmlUrl = normalizedAttrs["htmlurl"] ?? ""
                let safeSite = OPMLCatalogEngine.isValidWebURL(htmlUrl) ? htmlUrl : ""
                let notes = normalizedAttrs["description"] ?? ""
                let folder = folderStack.last ?? ""
                parsedOutlines.append(
                    ParsedOutline(
                        title: effectiveTitle,
                        feedURL: xmlUrl,
                        siteURL: safeSite,
                        folderName: folder,
                        notes: notes
                    )
                )
            } else {
                invalidCount += 1
            }
            pushedFolderFlags.append(false)
        } else if !title.isEmpty {
            folderStack.append(title)
            pushedFolderFlags.append(true)
        } else {
            pushedFolderFlags.append(false)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard elementName.lowercased() == "outline" else { return }
        if let wasFolder = pushedFolderFlags.popLast(), wasFolder {
            _ = folderStack.popLast()
        }
    }
}

public enum OPMLCatalogEngine {
    public static func isValidWebURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    public static func normalizedFeedKey(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    public static func addEntry(
        title: String,
        feedURL: String,
        siteURL: String = "",
        folderName: String = "",
        notes: String = "",
        linkedShowKey: String? = nil,
        in preferences: OPMLCatalogPreferences,
        now: Date = Date()
    ) -> Result<(preferences: OPMLCatalogPreferences, entry: OPMLSubscriptionEntry), OPMLCatalogError> {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return .failure(.emptyTitle) }
        let cleanFeed = feedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidWebURL(cleanFeed) else { return .failure(.invalidFeedURL) }
        let cleanSite = siteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanSite.isEmpty && !isValidWebURL(cleanSite) {
            return .failure(.invalidSiteURL)
        }
        let feedKey = normalizedFeedKey(cleanFeed)
        if preferences.entries.contains(where: { $0.normalizedFeedKey == feedKey }) {
            return .failure(.duplicateFeedURL(cleanFeed))
        }
        let entry = OPMLSubscriptionEntry(
            title: cleanTitle,
            feedURL: cleanFeed,
            siteURL: cleanSite,
            folderName: folderName.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            isMuted: false,
            linkedShowKey: linkedShowKey,
            addedAt: now,
            updatedAt: now
        )
        var updated = preferences
        updated.entries.insert(entry, at: 0)
        return .success((updated, entry))
    }

    public static func updateEntry(
        id: UUID,
        title: String,
        feedURL: String,
        siteURL: String,
        folderName: String,
        notes: String,
        in preferences: OPMLCatalogPreferences,
        now: Date = Date()
    ) -> Result<OPMLCatalogPreferences, OPMLCatalogError> {
        guard let index = preferences.entries.firstIndex(where: { $0.id == id }) else {
            return .failure(.entryNotFound)
        }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return .failure(.emptyTitle) }
        let cleanFeed = feedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidWebURL(cleanFeed) else { return .failure(.invalidFeedURL) }
        let cleanSite = siteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanSite.isEmpty && !isValidWebURL(cleanSite) {
            return .failure(.invalidSiteURL)
        }
        let feedKey = normalizedFeedKey(cleanFeed)
        if preferences.entries.contains(where: { $0.id != id && $0.normalizedFeedKey == feedKey }) {
            return .failure(.duplicateFeedURL(cleanFeed))
        }
        var updated = preferences
        updated.entries[index].title = cleanTitle
        updated.entries[index].feedURL = cleanFeed
        updated.entries[index].siteURL = cleanSite
        updated.entries[index].folderName = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.entries[index].notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.entries[index].updatedAt = now
        return .success(updated)
    }

    public static func toggleMuted(
        id: UUID,
        in preferences: OPMLCatalogPreferences,
        now: Date = Date()
    ) -> Result<OPMLCatalogPreferences, OPMLCatalogError> {
        guard let index = preferences.entries.firstIndex(where: { $0.id == id }) else {
            return .failure(.entryNotFound)
        }
        var updated = preferences
        updated.entries[index].isMuted.toggle()
        updated.entries[index].updatedAt = now
        return .success(updated)
    }

    public static func deleteEntry(
        id: UUID,
        in preferences: OPMLCatalogPreferences
    ) -> Result<OPMLCatalogPreferences, OPMLCatalogError> {
        guard let index = preferences.entries.firstIndex(where: { $0.id == id }) else {
            return .failure(.entryNotFound)
        }
        var updated = preferences
        updated.entries.remove(at: index)
        return .success(updated)
    }

    public static func previewImport(
        opmlXML: String,
        existing preferences: OPMLCatalogPreferences,
        now: Date = Date()
    ) -> Result<OPMLImportPreview, OPMLCatalogError> {
        let trimmed = opmlXML.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.emptyOPML) }
        guard let data = trimmed.data(using: .utf8) else { return .failure(.malformedOPML) }
        let parser = XMLParser(data: data)
        let delegate = OPMLXMLParserDelegate()
        parser.delegate = delegate
        guard parser.parse(), delegate.didSeeOPML else {
            return .failure(.malformedOPML)
        }
        var seenKeys = Set(preferences.entries.map(\.normalizedFeedKey))
        var newEntries: [OPMLSubscriptionEntry] = []
        var duplicates: [String] = []
        for parsed in delegate.parsedOutlines {
            let key = normalizedFeedKey(parsed.feedURL)
            if seenKeys.contains(key) {
                duplicates.append(parsed.feedURL)
            } else {
                seenKeys.insert(key)
                newEntries.append(
                    OPMLSubscriptionEntry(
                        title: parsed.title,
                        feedURL: parsed.feedURL,
                        siteURL: parsed.siteURL,
                        folderName: parsed.folderName,
                        notes: parsed.notes,
                        addedAt: now,
                        updatedAt: now
                    )
                )
            }
        }
        return .success(
            OPMLImportPreview(
                totalParsed: delegate.parsedOutlines.count,
                newEntries: newEntries,
                duplicateFeedURLs: duplicates,
                invalidCount: delegate.invalidCount
            )
        )
    }

    public static func applyImport(
        opmlXML: String,
        into preferences: OPMLCatalogPreferences,
        now: Date = Date()
    ) -> Result<(preferences: OPMLCatalogPreferences, preview: OPMLImportPreview), OPMLCatalogError> {
        switch previewImport(opmlXML: opmlXML, existing: preferences, now: now) {
        case .failure(let error):
            return .failure(error)
        case .success(let preview):
            var updated = preferences
            updated.entries.insert(contentsOf: preview.newEntries, at: 0)
            return .success((updated, preview))
        }
    }

    public static func autoLinkLocalShows(
        knownShows: [(key: String, name: String)],
        in preferences: OPMLCatalogPreferences,
        now: Date = Date()
    ) -> (preferences: OPMLCatalogPreferences, linkedCount: Int) {
        var lookup: [String: String] = [:]
        for show in knownShows {
            let normalizedName = show.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !normalizedName.isEmpty && lookup[normalizedName] == nil {
                lookup[normalizedName] = show.key
            }
        }
        var updated = preferences
        var linked = 0
        for index in updated.entries.indices {
            if updated.entries[index].linkedShowKey == nil {
                let titleKey = updated.entries[index].title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if let matchedKey = lookup[titleKey] {
                    updated.entries[index].linkedShowKey = matchedKey
                    updated.entries[index].updatedAt = now
                    linked += 1
                }
            }
        }
        return (updated, linked)
    }

    public static func auditCatalog(
        entries: [OPMLSubscriptionEntry],
        knownShowKeys: Set<String>
    ) -> [OPMLAuditIssue] {
        var issues: [OPMLAuditIssue] = []
        var feedCounts: [String: Int] = [:]
        for entry in entries {
            feedCounts[entry.normalizedFeedKey, default: 0] += 1
        }
        for entry in entries {
            if (feedCounts[entry.normalizedFeedKey] ?? 0) > 1 {
                issues.append(
                    OPMLAuditIssue(
                        entryID: entry.id,
                        entryTitle: entry.title,
                        kind: .duplicateFeedURL,
                        detail: "Duplicate feed URL: \(entry.feedURL)"
                    )
                )
            }
            if entry.feedURL.lowercased().hasPrefix("http://") {
                issues.append(
                    OPMLAuditIssue(
                        entryID: entry.id,
                        entryTitle: entry.title,
                        kind: .insecureHTTP,
                        detail: "Feed uses plain HTTP instead of HTTPS."
                    )
                )
            }
            if entry.folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(
                    OPMLAuditIssue(
                        entryID: entry.id,
                        entryTitle: entry.title,
                        kind: .missingFolder,
                        detail: "No folder or category assigned."
                    )
                )
            }
            if let key = entry.linkedShowKey {
                if !knownShowKeys.contains(key) {
                    issues.append(
                        OPMLAuditIssue(
                            entryID: entry.id,
                            entryTitle: entry.title,
                            kind: .unlinkedShow,
                            detail: "Linked local show is no longer in library."
                        )
                    )
                }
            } else {
                issues.append(
                    OPMLAuditIssue(
                        entryID: entry.id,
                        entryTitle: entry.title,
                        kind: .unlinkedShow,
                        detail: "Not linked to a local library show."
                    )
                )
            }
        }
        return issues
    }

    public static func folderNames(from entries: [OPMLSubscriptionEntry]) -> [String] {
        let names = Set(entries.map { $0.folderName.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public static func filteredEntries(
        preferences: OPMLCatalogPreferences,
        searchText: String = ""
    ) -> [OPMLSubscriptionEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = preferences.entries.filter { entry in
            if let folder = preferences.selectedFolder, !folder.isEmpty {
                if entry.folderName.caseInsensitiveCompare(folder) != .orderedSame {
                    return false
                }
            }
            if !query.isEmpty {
                let matches = entry.title.lowercased().contains(query) ||
                    entry.feedURL.lowercased().contains(query) ||
                    entry.folderName.lowercased().contains(query) ||
                    entry.notes.lowercased().contains(query)
                if !matches { return false }
            }
            return true
        }
        switch preferences.sortOrder {
        case .titleAscending:
            return filtered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .folderThenTitle:
            return filtered.sorted { lhs, rhs in
                let folderCmp = lhs.folderName.localizedCaseInsensitiveCompare(rhs.folderName)
                if folderCmp != .orderedSame { return folderCmp == .orderedAscending }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        case .newestFirst:
            return filtered.sorted { lhs, rhs in
                if lhs.addedAt != rhs.addedAt { return lhs.addedAt > rhs.addedAt }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    public static func exportOPML(
        from preferences: OPMLCatalogPreferences,
        title: String = "Podcast Subscriptions"
    ) -> Result<String, OPMLCatalogError> {
        let activeEntries = preferences.excludeMutedFromExport
            ? preferences.entries.filter { !$0.isMuted }
            : preferences.entries
        guard !activeEntries.isEmpty else { return .failure(.noEntriesToExport) }

        var lines: [String] = []
        lines.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        lines.append("<opml version=\"2.0\">")
        lines.append("  <head>")
        lines.append("    <title>\(escapeXML(title))</title>")
        lines.append("  </head>")
        lines.append("  <body>")

        let ungrouped = activeEntries
            .filter { $0.folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        for entry in ungrouped {
            lines.append("    \(outlineElement(for: entry))")
        }

        let folders = folderNames(from: activeEntries)
        for folder in folders {
            let groupEntries = activeEntries
                .filter { $0.folderName.caseInsensitiveCompare(folder) == .orderedSame }
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            lines.append("    <outline text=\"\(escapeXML(folder))\" title=\"\(escapeXML(folder))\">")
            for entry in groupEntries {
                lines.append("      \(outlineElement(for: entry))")
            }
            lines.append("    </outline>")
        }

        lines.append("  </body>")
        lines.append("</opml>")
        return .success(lines.joined(separator: "\n"))
    }

    private static func outlineElement(for entry: OPMLSubscriptionEntry) -> String {
        var attrs = [
            "type=\"rss\"",
            "text=\"\(escapeXML(entry.title))\"",
            "title=\"\(escapeXML(entry.title))\"",
            "xmlUrl=\"\(escapeXML(entry.feedURL))\""
        ]
        if !entry.siteURL.isEmpty {
            attrs.append("htmlUrl=\"\(escapeXML(entry.siteURL))\"")
        }
        if !entry.notes.isEmpty {
            attrs.append("description=\"\(escapeXML(entry.notes))\"")
        }
        return "<outline \(attrs.joined(separator: " ")) />"
    }

    public static func escapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
