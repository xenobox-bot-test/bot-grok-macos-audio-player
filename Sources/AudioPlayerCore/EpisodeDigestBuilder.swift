import Foundation

public enum EpisodeDigestFormat: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case markdown
    case plainText
    case json

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .markdown: return "Markdown"
        case .plainText: return "Plain Text"
        case .json: return "JSON"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .plainText: return "txt"
        case .json: return "json"
        }
    }
}

public enum EpisodeDigestScope: String, Codable, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case currentTrack
    case allWithNotesOrBookmarks
    case selectedShow
    case starredEpisodes
    case customSelection

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .currentTrack: return "Current Episode"
        case .allWithNotesOrBookmarks: return "Notes & Bookmarks"
        case .selectedShow: return "Selected Show"
        case .starredEpisodes: return "Rated 4+ Stars"
        case .customSelection: return "Custom Selection"
        }
    }
}

public struct EpisodeDigestSectionOptions: Codable, Equatable, Hashable, Sendable {
    public var includeMetadata: Bool
    public var includeChapters: Bool
    public var includeBookmarks: Bool
    public var includeNotes: Bool
    public var includeLinks: Bool
    public var includeTags: Bool
    public var includeTimestamps: Bool

    public static let all = EpisodeDigestSectionOptions(
        includeMetadata: true,
        includeChapters: true,
        includeBookmarks: true,
        includeNotes: true,
        includeLinks: true,
        includeTags: true,
        includeTimestamps: true
    )

    public init(
        includeMetadata: Bool = true,
        includeChapters: Bool = true,
        includeBookmarks: Bool = true,
        includeNotes: Bool = true,
        includeLinks: Bool = true,
        includeTags: Bool = true,
        includeTimestamps: Bool = true
    ) {
        self.includeMetadata = includeMetadata
        self.includeChapters = includeChapters
        self.includeBookmarks = includeBookmarks
        self.includeNotes = includeNotes
        self.includeLinks = includeLinks
        self.includeTags = includeTags
        self.includeTimestamps = includeTimestamps
    }

    private enum CodingKeys: String, CodingKey {
        case includeMetadata
        case includeChapters
        case includeBookmarks
        case includeNotes
        case includeLinks
        case includeTags
        case includeTimestamps
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            includeMetadata: ((try? container.decodeIfPresent(Bool.self, forKey: .includeMetadata)) ?? nil) ?? true,
            includeChapters: ((try? container.decodeIfPresent(Bool.self, forKey: .includeChapters)) ?? nil) ?? true,
            includeBookmarks: ((try? container.decodeIfPresent(Bool.self, forKey: .includeBookmarks)) ?? nil) ?? true,
            includeNotes: ((try? container.decodeIfPresent(Bool.self, forKey: .includeNotes)) ?? nil) ?? true,
            includeLinks: ((try? container.decodeIfPresent(Bool.self, forKey: .includeLinks)) ?? nil) ?? true,
            includeTags: ((try? container.decodeIfPresent(Bool.self, forKey: .includeTags)) ?? nil) ?? true,
            includeTimestamps: ((try? container.decodeIfPresent(Bool.self, forKey: .includeTimestamps)) ?? nil) ?? true
        )
    }
}

public struct EpisodeDigestPreset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var format: EpisodeDigestFormat
    public var scope: EpisodeDigestScope
    public var sections: EpisodeDigestSectionOptions
    public var sortNewestFirst: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        format: EpisodeDigestFormat,
        scope: EpisodeDigestScope,
        sections: EpisodeDigestSectionOptions,
        sortNewestFirst: Bool = true
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.format = format
        self.scope = scope
        self.sections = sections
        self.sortNewestFirst = sortNewestFirst
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case format
        case scope
        case sections
        case sortNewestFirst
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: ((try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? nil) ?? UUID(),
            name: ((try? container.decodeIfPresent(String.self, forKey: .name)) ?? nil) ?? "Digest Preset",
            format: ((try? container.decodeIfPresent(EpisodeDigestFormat.self, forKey: .format)) ?? nil) ?? .markdown,
            scope: ((try? container.decodeIfPresent(EpisodeDigestScope.self, forKey: .scope)) ?? nil) ?? .allWithNotesOrBookmarks,
            sections: ((try? container.decodeIfPresent(EpisodeDigestSectionOptions.self, forKey: .sections)) ?? nil) ?? .all,
            sortNewestFirst: ((try? container.decodeIfPresent(Bool.self, forKey: .sortNewestFirst)) ?? nil) ?? true
        )
    }
}

public struct EpisodeDigestPreferences: Codable, Equatable, Sendable {
    public var selectedFormat: EpisodeDigestFormat
    public var selectedScope: EpisodeDigestScope
    public var selectedShowKey: String?
    public var sections: EpisodeDigestSectionOptions
    public var sortNewestFirst: Bool
    public var presets: [EpisodeDigestPreset]

    public static let standard = EpisodeDigestPreferences(
        selectedFormat: .markdown,
        selectedScope: .allWithNotesOrBookmarks,
        selectedShowKey: nil,
        sections: .all,
        sortNewestFirst: true,
        presets: []
    )

    public init(
        selectedFormat: EpisodeDigestFormat = .markdown,
        selectedScope: EpisodeDigestScope = .allWithNotesOrBookmarks,
        selectedShowKey: String? = nil,
        sections: EpisodeDigestSectionOptions = .all,
        sortNewestFirst: Bool = true,
        presets: [EpisodeDigestPreset] = []
    ) {
        self.selectedFormat = selectedFormat
        self.selectedScope = selectedScope
        self.selectedShowKey = selectedShowKey
        self.sections = sections
        self.sortNewestFirst = sortNewestFirst
        self.presets = presets
    }

    private enum CodingKeys: String, CodingKey {
        case selectedFormat
        case selectedScope
        case selectedShowKey
        case sections
        case sortNewestFirst
        case presets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            selectedFormat: ((try? container.decodeIfPresent(EpisodeDigestFormat.self, forKey: .selectedFormat)) ?? nil) ?? .markdown,
            selectedScope: ((try? container.decodeIfPresent(EpisodeDigestScope.self, forKey: .selectedScope)) ?? nil) ?? .allWithNotesOrBookmarks,
            selectedShowKey: (try? container.decodeIfPresent(String.self, forKey: .selectedShowKey)) ?? nil,
            sections: ((try? container.decodeIfPresent(EpisodeDigestSectionOptions.self, forKey: .sections)) ?? nil) ?? .all,
            sortNewestFirst: ((try? container.decodeIfPresent(Bool.self, forKey: .sortNewestFirst)) ?? nil) ?? true,
            presets: ((try? container.decodeIfPresent([EpisodeDigestPreset].self, forKey: .presets)) ?? nil) ?? []
        )
    }
}

public struct EpisodeDigestItemInput: Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let duration: TimeInterval
    public let rating: Int?
    public let listeningStatus: ListeningStatus
    public let lastPlayedAt: Date?
    public let chapters: [Chapter]
    public let bookmarks: [Bookmark]
    public let noteText: String?
    public let links: [EpisodeLink]
    public let tags: [String]
    public let isHidden: Bool

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        duration: TimeInterval,
        rating: Int? = nil,
        listeningStatus: ListeningStatus = .unplayed,
        lastPlayedAt: Date? = nil,
        chapters: [Chapter] = [],
        bookmarks: [Bookmark] = [],
        noteText: String? = nil,
        links: [EpisodeLink] = [],
        tags: [String] = [],
        isHidden: Bool = false
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.rating = rating
        self.listeningStatus = listeningStatus
        self.lastPlayedAt = lastPlayedAt
        self.chapters = chapters
        self.bookmarks = bookmarks
        let trimmedNote = noteText?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.noteText = (trimmedNote?.isEmpty == false) ? trimmedNote : nil
        self.links = links
        self.tags = tags
        self.isHidden = isHidden
    }

    public var hasAnnotations: Bool {
        noteText != nil || !bookmarks.isEmpty || !links.isEmpty
    }
}

public struct EpisodeDigestOutput: Equatable, Sendable {
    public let renderedText: String
    public let includedEpisodeCount: Int
    public let totalBookmarkCount: Int
    public let totalChapterCount: Int
    public let totalNoteCount: Int
    public let totalLinkCount: Int
    public let characterCount: Int
    public let format: EpisodeDigestFormat

    public static let empty = EpisodeDigestOutput(
        renderedText: "",
        includedEpisodeCount: 0,
        totalBookmarkCount: 0,
        totalChapterCount: 0,
        totalNoteCount: 0,
        totalLinkCount: 0,
        characterCount: 0,
        format: .markdown
    )
}

public enum EpisodeDigestError: Error, LocalizedError, Equatable, Sendable {
    case emptyPresetName
    case duplicatePresetName
    case maxPresetsReached(limit: Int)
    case noMatchingEpisodes
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPresetName:
            return "Enter a name for this digest preset."
        case .duplicatePresetName:
            return "A digest preset with that name already exists."
        case .maxPresetsReached(let limit):
            return "You can save up to \(limit) digest presets."
        case .noMatchingEpisodes:
            return "No episodes match the current digest scope."
        case .writeFailed(let detail):
            return "Could not export digest file: \(detail)"
        }
    }
}

private struct EpisodeDigestJSONDocument: Codable {
    struct EpisodeEntry: Codable {
        let title: String
        let showName: String
        let durationSeconds: Int?
        let listeningStatus: String?
        let rating: Int?
        let tags: [String]?
        let note: String?
        let chapters: [ChapterEntry]?
        let bookmarks: [BookmarkEntry]?
        let links: [LinkEntry]?
    }

    struct ChapterEntry: Codable {
        let title: String
        let timestamp: String?
    }

    struct BookmarkEntry: Codable {
        let title: String
        let timestamp: String?
        let note: String?
    }

    struct LinkEntry: Codable {
        let title: String
        let url: String
        let category: String
        let timestamp: String?
        let note: String?
    }

    let generatedAtISO8601: String
    let episodeCount: Int
    let episodes: [EpisodeEntry]
}

public enum EpisodeDigestBuilder {
    public static let maxPresetCount = 20

    public static func savePreset(
        name: String,
        format: EpisodeDigestFormat,
        scope: EpisodeDigestScope,
        sections: EpisodeDigestSectionOptions,
        sortNewestFirst: Bool,
        existing: [EpisodeDigestPreset]
    ) -> Result<EpisodeDigestPreset, EpisodeDigestError> {
        guard existing.count < maxPresetCount else {
            return .failure(.maxPresetsReached(limit: maxPresetCount))
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.emptyPresetName)
        }
        if existing.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return .failure(.duplicatePresetName)
        }
        return .success(
            EpisodeDigestPreset(
                name: trimmed,
                format: format,
                scope: scope,
                sections: sections,
                sortNewestFirst: sortNewestFirst
            )
        )
    }

    public static func filterItems(
        _ items: [EpisodeDigestItemInput],
        scope: EpisodeDigestScope,
        currentTrackID: UUID?,
        selectedShowKey: String?,
        customTrackIDs: Set<UUID>,
        sortNewestFirst: Bool
    ) -> [EpisodeDigestItemInput] {
        let visible = items.filter { !$0.isHidden }
        let filtered: [EpisodeDigestItemInput]
        switch scope {
        case .currentTrack:
            if let currentTrackID {
                filtered = visible.filter { $0.trackID == currentTrackID }
            } else {
                filtered = []
            }
        case .allWithNotesOrBookmarks:
            filtered = visible.filter { $0.hasAnnotations }
        case .selectedShow:
            if let selectedShowKey, !selectedShowKey.isEmpty {
                filtered = visible.filter { $0.showKey == selectedShowKey }
            } else {
                filtered = []
            }
        case .starredEpisodes:
            filtered = visible.filter { ($0.rating ?? 0) >= 4 }
        case .customSelection:
            filtered = visible.filter { customTrackIDs.contains($0.trackID) }
        }

        return filtered.sorted { lhs, rhs in
            let lDate = lhs.lastPlayedAt ?? Date.distantPast
            let rDate = rhs.lastPlayedAt ?? Date.distantPast
            if lDate != rDate {
                return sortNewestFirst ? lDate > rDate : lDate < rDate
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    public static func build(
        items: [EpisodeDigestItemInput],
        format: EpisodeDigestFormat,
        sections: EpisodeDigestSectionOptions,
        generatedAt: Date = Date()
    ) -> EpisodeDigestOutput {
        let bookmarkCount = items.reduce(0) { $0 + $1.bookmarks.count }
        let chapterCount = items.reduce(0) { $0 + $1.chapters.count }
        let noteCount = items.filter { $0.noteText != nil }.count
        let linkCount = items.reduce(0) { $0 + $1.links.count }

        let rendered: String
        switch format {
        case .markdown:
            rendered = renderMarkdown(items: items, sections: sections, generatedAt: generatedAt)
        case .plainText:
            rendered = renderPlainText(items: items, sections: sections, generatedAt: generatedAt)
        case .json:
            rendered = renderJSON(items: items, sections: sections, generatedAt: generatedAt)
        }

        return EpisodeDigestOutput(
            renderedText: rendered,
            includedEpisodeCount: items.count,
            totalBookmarkCount: bookmarkCount,
            totalChapterCount: chapterCount,
            totalNoteCount: noteCount,
            totalLinkCount: linkCount,
            characterCount: rendered.count,
            format: format
        )
    }

    public static func suggestedFileName(
        scope: EpisodeDigestScope,
        format: EpisodeDigestFormat,
        date: Date = Date()
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        let stamp = formatter.string(from: date)
        return "episode-digest-\(scope.rawValue)-\(stamp).\(format.fileExtension)"
    }

    public static func formatTimestamp(_ seconds: TimeInterval) -> String {
        let safe = seconds.isFinite ? max(0, Int(seconds.rounded())) : 0
        let hours = safe / 3600
        let minutes = (safe % 3600) / 60
        let secs = safe % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    private static func renderMarkdown(
        items: [EpisodeDigestItemInput],
        sections: EpisodeDigestSectionOptions,
        generatedAt: Date
    ) -> String {
        var lines: [String] = []
        lines.append("# Podcast Episode Digest")
        lines.append("")
        lines.append("Generated: \(isoTimestamp(generatedAt)) | Episodes: \(items.count)")
        lines.append("")
        if items.isEmpty {
            lines.append("_No episodes matched this digest scope._")
            return lines.joined(separator: "\n")
        }
        for item in items {
            lines.append("## \(item.title)")
            if sections.includeMetadata {
                var metaParts = [
                    "Show: \(item.showName)",
                    "Length: \(formatTimestamp(item.duration))",
                    "Status: \(item.listeningStatus.title)"
                ]
                if let rating = item.rating {
                    metaParts.append("Rating: \(rating)/5")
                }
                lines.append(metaParts.joined(separator: " | "))
            }
            if sections.includeTags && !item.tags.isEmpty {
                lines.append("Tags: " + item.tags.map { "#\($0)" }.joined(separator: " "))
            }
            if sections.includeNotes, let note = item.noteText {
                lines.append("")
                lines.append("### Notes")
                lines.append(note)
            }
            if sections.includeBookmarks && !item.bookmarks.isEmpty {
                lines.append("")
                lines.append("### Bookmarks")
                for bookmark in item.bookmarks.sorted(by: { $0.time < $1.time }) {
                    let prefix = sections.includeTimestamps ? "[\(formatTimestamp(bookmark.time))] " : ""
                    if let note = bookmark.note, !note.isEmpty {
                        lines.append("- \(prefix)**\(bookmark.title)**: \(note)")
                    } else {
                        lines.append("- \(prefix)**\(bookmark.title)**")
                    }
                }
            }
            if sections.includeChapters && !item.chapters.isEmpty {
                lines.append("")
                lines.append("### Chapters")
                for chapter in item.chapters.sorted(by: { $0.startTime < $1.startTime }) {
                    let prefix = sections.includeTimestamps ? "[\(formatTimestamp(chapter.startTime))] " : ""
                    lines.append("- \(prefix)\(chapter.title)")
                }
            }
            if sections.includeLinks && !item.links.isEmpty {
                lines.append("")
                lines.append("### Links")
                for link in item.links {
                    let prefix: String
                    if sections.includeTimestamps, let ts = link.timestamp {
                        prefix = "[\(formatTimestamp(ts))] "
                    } else {
                        prefix = ""
                    }
                    let noteSuffix = link.note.isEmpty ? "" : " — \(link.note)"
                    lines.append("- \(prefix)[\(link.title)](\(link.urlString)) (\(link.category.title))\(noteSuffix)")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func renderPlainText(
        items: [EpisodeDigestItemInput],
        sections: EpisodeDigestSectionOptions,
        generatedAt: Date
    ) -> String {
        var lines: [String] = []
        lines.append("PODCAST EPISODE DIGEST")
        lines.append("Generated: \(isoTimestamp(generatedAt)) | Episodes: \(items.count)")
        lines.append("")
        if items.isEmpty {
            lines.append("No episodes matched this digest scope.")
            return lines.joined(separator: "\n")
        }
        for item in items {
            lines.append("=== \(item.title) ===")
            if sections.includeMetadata {
                var meta = "Show: \(item.showName) | Length: \(formatTimestamp(item.duration)) | Status: \(item.listeningStatus.title)"
                if let rating = item.rating {
                    meta += " | Rating: \(rating)/5"
                }
                lines.append(meta)
            }
            if sections.includeTags && !item.tags.isEmpty {
                lines.append("Tags: " + item.tags.joined(separator: ", "))
            }
            if sections.includeNotes, let note = item.noteText {
                lines.append("Notes: \(note)")
            }
            if sections.includeBookmarks && !item.bookmarks.isEmpty {
                lines.append("Bookmarks:")
                for bookmark in item.bookmarks.sorted(by: { $0.time < $1.time }) {
                    let prefix = sections.includeTimestamps ? "[\(formatTimestamp(bookmark.time))] " : ""
                    let noteSuffix = (bookmark.note?.isEmpty == false) ? " - \(bookmark.note ?? "")" : ""
                    lines.append("  * \(prefix)\(bookmark.title)\(noteSuffix)")
                }
            }
            if sections.includeChapters && !item.chapters.isEmpty {
                lines.append("Chapters:")
                for chapter in item.chapters.sorted(by: { $0.startTime < $1.startTime }) {
                    let prefix = sections.includeTimestamps ? "[\(formatTimestamp(chapter.startTime))] " : ""
                    lines.append("  * \(prefix)\(chapter.title)")
                }
            }
            if sections.includeLinks && !item.links.isEmpty {
                lines.append("Links:")
                for link in item.links {
                    lines.append("  * \(link.title): \(link.urlString)")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func renderJSON(
        items: [EpisodeDigestItemInput],
        sections: EpisodeDigestSectionOptions,
        generatedAt: Date
    ) -> String {
        let entries = items.map { item -> EpisodeDigestJSONDocument.EpisodeEntry in
            let chapters: [EpisodeDigestJSONDocument.ChapterEntry]? = sections.includeChapters
                ? item.chapters.sorted(by: { $0.startTime < $1.startTime }).map {
                    EpisodeDigestJSONDocument.ChapterEntry(
                        title: $0.title,
                        timestamp: sections.includeTimestamps ? formatTimestamp($0.startTime) : nil
                    )
                }
                : nil
            let bookmarks: [EpisodeDigestJSONDocument.BookmarkEntry]? = sections.includeBookmarks
                ? item.bookmarks.sorted(by: { $0.time < $1.time }).map {
                    EpisodeDigestJSONDocument.BookmarkEntry(
                        title: $0.title,
                        timestamp: sections.includeTimestamps ? formatTimestamp($0.time) : nil,
                        note: $0.note
                    )
                }
                : nil
            let links: [EpisodeDigestJSONDocument.LinkEntry]? = sections.includeLinks
                ? item.links.map {
                    EpisodeDigestJSONDocument.LinkEntry(
                        title: $0.title,
                        url: $0.urlString,
                        category: $0.category.rawValue,
                        timestamp: (sections.includeTimestamps ? $0.timestamp.map(formatTimestamp) : nil),
                        note: $0.note.isEmpty ? nil : $0.note
                    )
                }
                : nil
            return EpisodeDigestJSONDocument.EpisodeEntry(
                title: item.title,
                showName: item.showName,
                durationSeconds: sections.includeMetadata ? Int(item.duration.rounded()) : nil,
                listeningStatus: sections.includeMetadata ? item.listeningStatus.rawValue : nil,
                rating: sections.includeMetadata ? item.rating : nil,
                tags: sections.includeTags ? item.tags : nil,
                note: sections.includeNotes ? item.noteText : nil,
                chapters: chapters,
                bookmarks: bookmarks,
                links: links
            )
        }

        let document = EpisodeDigestJSONDocument(
            generatedAtISO8601: isoTimestamp(generatedAt),
            episodeCount: entries.count,
            episodes: entries
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(document),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    private static func isoTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
