import Foundation

public enum ResearchItemKind: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case claim
    case book
    case paper
    case tool
    case quote
    case actionItem

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .claim: return "Claim"
        case .book: return "Book"
        case .paper: return "Paper"
        case .tool: return "Tool / App"
        case .quote: return "Quote"
        case .actionItem: return "Action Item"
        }
    }

    public var symbolName: String {
        switch self {
        case .claim: return "checkmark.shield"
        case .book: return "book.closed"
        case .paper: return "doc.text.magnifyingglass"
        case .tool: return "hammer"
        case .quote: return "text.quote"
        case .actionItem: return "checklist"
        }
    }
}

public enum ResearchVerificationStatus: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case unverified
    case verified
    case disputed
    case completed

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .unverified: return "Unverified"
        case .verified: return "Verified"
        case .disputed: return "Disputed"
        case .completed: return "Completed"
        }
    }

    public var nextStatus: ResearchVerificationStatus {
        switch self {
        case .unverified: return .verified
        case .verified: return .completed
        case .disputed: return .verified
        case .completed: return .unverified
        }
    }
}

public enum ResearchPriority: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case low
    case medium
    case high

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    public var sortRank: Int {
        switch self {
        case .high: return 0
        case .medium: return 1
        case .low: return 2
        }
    }
}

public enum ResearchSortOrder: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case newestFirst
    case priorityHighFirst
    case byTrackTimestamp

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .newestFirst: return "Newest First"
        case .priorityHighFirst: return "Highest Priority"
        case .byTrackTimestamp: return "Episode & Timestamp"
        }
    }
}

public struct ResearchNoteItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var trackID: UUID
    public var trackTitle: String
    public var showName: String
    public var timestampSeconds: TimeInterval
    public var kind: ResearchItemKind
    public var status: ResearchVerificationStatus
    public var priority: ResearchPriority
    public var headline: String
    public var detail: String
    public var sourceURLString: String
    public var tags: [String]
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        trackTitle: String,
        showName: String = "",
        timestampSeconds: TimeInterval = 0,
        kind: ResearchItemKind = .claim,
        status: ResearchVerificationStatus = .unverified,
        priority: ResearchPriority = .medium,
        headline: String,
        detail: String = "",
        sourceURLString: String = "",
        tags: [String] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.showName = showName
        self.timestampSeconds = max(0, timestampSeconds.isFinite ? timestampSeconds : 0)
        self.kind = kind
        self.status = status
        self.priority = priority
        self.headline = headline
        self.detail = detail
        self.sourceURLString = sourceURLString
        self.tags = tags
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var formattedTimestamp: String {
        EpisodeResearchEngine.formatTimestamp(timestampSeconds)
    }
}

public struct ResearchWorkspaceStats: Equatable, Sendable {
    public let totalCount: Int
    public let unverifiedCount: Int
    public let verifiedCount: Int
    public let disputedCount: Int
    public let completedCount: Int
    public let highPriorityOpenCount: Int

    public init(
        totalCount: Int,
        unverifiedCount: Int,
        verifiedCount: Int,
        disputedCount: Int,
        completedCount: Int,
        highPriorityOpenCount: Int
    ) {
        self.totalCount = totalCount
        self.unverifiedCount = unverifiedCount
        self.verifiedCount = verifiedCount
        self.disputedCount = disputedCount
        self.completedCount = completedCount
        self.highPriorityOpenCount = highPriorityOpenCount
    }
}

public struct EpisodeResearchPreferences: Codable, Equatable, Sendable {
    public var items: [ResearchNoteItem]
    public var statusFilter: ResearchVerificationStatus?
    public var kindFilter: ResearchItemKind?
    public var sortOrder: ResearchSortOrder

    public init(
        items: [ResearchNoteItem] = [],
        statusFilter: ResearchVerificationStatus? = nil,
        kindFilter: ResearchItemKind? = nil,
        sortOrder: ResearchSortOrder = .newestFirst
    ) {
        self.items = items
        self.statusFilter = statusFilter
        self.kindFilter = kindFilter
        self.sortOrder = sortOrder
    }

    public static let standard = EpisodeResearchPreferences()
}

public enum EpisodeResearchError: Error, LocalizedError, Equatable, Sendable {
    case emptyHeadline
    case invalidTimestamp
    case invalidSourceURL
    case duplicateItem
    case itemNotFound
    case emptyExport
    case invalidJSON

    public var errorDescription: String? {
        switch self {
        case .emptyHeadline:
            return "Research item headline cannot be empty."
        case .invalidTimestamp:
            return "Timestamp must be zero or greater."
        case .invalidSourceURL:
            return "Source URL must be empty or a valid http or https URL."
        case .duplicateItem:
            return "A matching research item already exists at this episode timestamp."
        case .itemNotFound:
            return "Research item could not be found."
        case .emptyExport:
            return "There are no research items to export."
        case .invalidJSON:
            return "Could not decode research workspace JSON."
        }
    }
}

public enum EpisodeResearchEngine {
    public static func isValidOptionalURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    public static func normalizedTags(_ rawTags: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in rawTags {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    public static func parseTagString(_ text: String) -> [String] {
        normalizedTags(text.split(separator: ",").map(String.init))
    }

    public static func addItem(
        trackID: UUID,
        trackTitle: String,
        showName: String = "",
        timestampSeconds: TimeInterval,
        kind: ResearchItemKind = .claim,
        status: ResearchVerificationStatus = .unverified,
        priority: ResearchPriority = .medium,
        headline: String,
        detail: String = "",
        sourceURLString: String = "",
        tags: [String] = [],
        in preferences: EpisodeResearchPreferences,
        now: Date = Date()
    ) -> Result<(preferences: EpisodeResearchPreferences, item: ResearchNoteItem), EpisodeResearchError> {
        let cleanHeadline = headline.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHeadline.isEmpty else { return .failure(.emptyHeadline) }
        guard timestampSeconds.isFinite, timestampSeconds >= 0 else { return .failure(.invalidTimestamp) }
        let cleanURL = sourceURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidOptionalURL(cleanURL) else { return .failure(.invalidSourceURL) }

        let isDuplicate = preferences.items.contains { existing in
            existing.trackID == trackID &&
            existing.headline.caseInsensitiveCompare(cleanHeadline) == .orderedSame &&
            abs(existing.timestampSeconds - timestampSeconds) < 1.0
        }
        if isDuplicate {
            return .failure(.duplicateItem)
        }

        let item = ResearchNoteItem(
            trackID: trackID,
            trackTitle: trackTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            showName: showName.trimmingCharacters(in: .whitespacesAndNewlines),
            timestampSeconds: timestampSeconds,
            kind: kind,
            status: status,
            priority: priority,
            headline: cleanHeadline,
            detail: detail.trimmingCharacters(in: .whitespacesAndNewlines),
            sourceURLString: cleanURL,
            tags: normalizedTags(tags),
            createdAt: now,
            updatedAt: now
        )
        var updated = preferences
        updated.items.insert(item, at: 0)
        return .success((updated, item))
    }

    public static func updateItem(
        id: UUID,
        kind: ResearchItemKind,
        status: ResearchVerificationStatus,
        priority: ResearchPriority,
        headline: String,
        detail: String,
        sourceURLString: String,
        tags: [String],
        in preferences: EpisodeResearchPreferences,
        now: Date = Date()
    ) -> Result<EpisodeResearchPreferences, EpisodeResearchError> {
        guard let index = preferences.items.firstIndex(where: { $0.id == id }) else {
            return .failure(.itemNotFound)
        }
        let cleanHeadline = headline.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHeadline.isEmpty else { return .failure(.emptyHeadline) }
        let cleanURL = sourceURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidOptionalURL(cleanURL) else { return .failure(.invalidSourceURL) }

        var updated = preferences
        updated.items[index].kind = kind
        updated.items[index].status = status
        updated.items[index].priority = priority
        updated.items[index].headline = cleanHeadline
        updated.items[index].detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.items[index].sourceURLString = cleanURL
        updated.items[index].tags = normalizedTags(tags)
        updated.items[index].updatedAt = now
        return .success(updated)
    }

    public static func setStatus(
        id: UUID,
        status: ResearchVerificationStatus,
        in preferences: EpisodeResearchPreferences,
        now: Date = Date()
    ) -> Result<EpisodeResearchPreferences, EpisodeResearchError> {
        guard let index = preferences.items.firstIndex(where: { $0.id == id }) else {
            return .failure(.itemNotFound)
        }
        var updated = preferences
        updated.items[index].status = status
        updated.items[index].updatedAt = now
        return .success(updated)
    }

    public static func cycleStatus(
        id: UUID,
        in preferences: EpisodeResearchPreferences,
        now: Date = Date()
    ) -> Result<EpisodeResearchPreferences, EpisodeResearchError> {
        guard let index = preferences.items.firstIndex(where: { $0.id == id }) else {
            return .failure(.itemNotFound)
        }
        var updated = preferences
        updated.items[index].status = updated.items[index].status.nextStatus
        updated.items[index].updatedAt = now
        return .success(updated)
    }

    public static func deleteItem(
        id: UUID,
        in preferences: EpisodeResearchPreferences
    ) -> Result<EpisodeResearchPreferences, EpisodeResearchError> {
        guard let index = preferences.items.firstIndex(where: { $0.id == id }) else {
            return .failure(.itemNotFound)
        }
        var updated = preferences
        updated.items.remove(at: index)
        return .success(updated)
    }

    public static func filteredItems(
        preferences: EpisodeResearchPreferences,
        searchText: String = "",
        trackID: UUID? = nil
    ) -> [ResearchNoteItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = preferences.items.filter { item in
            if let trackID, item.trackID != trackID { return false }
            if let statusFilter = preferences.statusFilter, item.status != statusFilter { return false }
            if let kindFilter = preferences.kindFilter, item.kind != kindFilter { return false }
            if !query.isEmpty {
                let matches = item.headline.lowercased().contains(query) ||
                    item.detail.lowercased().contains(query) ||
                    item.trackTitle.lowercased().contains(query) ||
                    item.showName.lowercased().contains(query) ||
                    item.tags.contains(where: { $0.lowercased().contains(query) })
                if !matches { return false }
            }
            return true
        }
        switch preferences.sortOrder {
        case .newestFirst:
            return filtered.sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
                return lhs.headline.localizedCaseInsensitiveCompare(rhs.headline) == .orderedAscending
            }
        case .priorityHighFirst:
            return filtered.sorted { lhs, rhs in
                if lhs.priority.sortRank != rhs.priority.sortRank {
                    return lhs.priority.sortRank < rhs.priority.sortRank
                }
                return lhs.createdAt > rhs.createdAt
            }
        case .byTrackTimestamp:
            return filtered.sorted { lhs, rhs in
                let titleCmp = lhs.trackTitle.localizedCaseInsensitiveCompare(rhs.trackTitle)
                if titleCmp != .orderedSame { return titleCmp == .orderedAscending }
                return lhs.timestampSeconds < rhs.timestampSeconds
            }
        }
    }

    public static func stats(for items: [ResearchNoteItem]) -> ResearchWorkspaceStats {
        var unverified = 0
        var verified = 0
        var disputed = 0
        var completed = 0
        var highOpen = 0
        for item in items {
            switch item.status {
            case .unverified: unverified += 1
            case .verified: verified += 1
            case .disputed: disputed += 1
            case .completed: completed += 1
            }
            if item.priority == .high && item.status != .completed {
                highOpen += 1
            }
        }
        return ResearchWorkspaceStats(
            totalCount: items.count,
            unverifiedCount: unverified,
            verifiedCount: verified,
            disputedCount: disputed,
            completedCount: completed,
            highPriorityOpenCount: highOpen
        )
    }

    public static func exportMarkdown(items: [ResearchNoteItem]) -> Result<String, EpisodeResearchError> {
        guard !items.isEmpty else { return .failure(.emptyExport) }
        var lines: [String] = ["# Episode Research & Fact-Check Log", ""]
        for item in items {
            let mark = item.status == .completed || item.status == .verified ? "x" : " "
            var line = "- [\(mark)] **[\(item.kind.displayName)] \(item.headline)** (\(item.status.displayName), \(item.priority.displayName)) — \(item.trackTitle) [\(item.formattedTimestamp)]"
            if !item.sourceURLString.isEmpty {
                line += " — \(item.sourceURLString)"
            }
            lines.append(line)
            if !item.detail.isEmpty {
                lines.append("  - \(item.detail)")
            }
            if !item.tags.isEmpty {
                lines.append("  - Tags: \(item.tags.joined(separator: ", "))")
            }
        }
        return .success(lines.joined(separator: "\n"))
    }

    public static func exportCSV(items: [ResearchNoteItem]) -> Result<String, EpisodeResearchError> {
        guard !items.isEmpty else { return .failure(.emptyExport) }
        var lines = ["Track,Show,Timestamp,Kind,Status,Priority,Headline,Detail,SourceURL,Tags"]
        for item in items {
            let fields = [
                item.trackTitle,
                item.showName,
                item.formattedTimestamp,
                item.kind.displayName,
                item.status.displayName,
                item.priority.displayName,
                item.headline,
                item.detail,
                item.sourceURLString,
                item.tags.joined(separator: "; ")
            ]
            lines.append(fields.map(escapeCSV).joined(separator: ","))
        }
        return .success(lines.joined(separator: "\n"))
    }

    public static func exportJSON(from preferences: EpisodeResearchPreferences) -> Result<String, EpisodeResearchError> {
        guard !preferences.items.isEmpty else { return .failure(.emptyExport) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(preferences.items), let text = String(data: data, encoding: .utf8) else {
            return .failure(.invalidJSON)
        }
        return .success(text)
    }

    public static func importJSON(
        _ jsonText: String,
        into preferences: EpisodeResearchPreferences,
        now: Date = Date()
    ) -> Result<(preferences: EpisodeResearchPreferences, importedCount: Int), EpisodeResearchError> {
        guard let data = jsonText.data(using: .utf8) else {
            return .failure(.invalidJSON)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([ResearchNoteItem].self, from: data) else {
            return .failure(.invalidJSON)
        }
        var current = preferences
        var imported = 0
        for item in decoded {
            let result = addItem(
                trackID: item.trackID,
                trackTitle: item.trackTitle,
                showName: item.showName,
                timestampSeconds: item.timestampSeconds,
                kind: item.kind,
                status: item.status,
                priority: item.priority,
                headline: item.headline,
                detail: item.detail,
                sourceURLString: item.sourceURLString,
                tags: item.tags,
                in: current,
                now: now
            )
            if case .success(let step) = result {
                current = step.preferences
                imported += 1
            }
        }
        return .success((current, imported))
    }

    public static func formatTimestamp(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    private static func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}
