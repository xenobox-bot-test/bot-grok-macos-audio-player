import Foundation

public enum ChapterNotebookKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case note
    case highlight
    case question

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .note: return "Note"
        case .highlight: return "Highlight"
        case .question: return "Question"
        }
    }
}

public struct ChapterNotebookNote: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var trackID: UUID
    public var episodeTitle: String
    public var chapterID: UUID?
    public var chapterTitle: String?
    public var position: TimeInterval?
    public var endPosition: TimeInterval?
    public var kind: ChapterNotebookKind
    public var text: String
    public var tags: [String]
    public var pinned: Bool
    public var resolved: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        episodeTitle: String,
        chapterID: UUID? = nil,
        chapterTitle: String? = nil,
        position: TimeInterval? = nil,
        endPosition: TimeInterval? = nil,
        kind: ChapterNotebookKind = .note,
        text: String,
        tags: [String] = [],
        pinned: Bool = false,
        resolved: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.chapterID = chapterID
        self.chapterTitle = chapterTitle
        self.position = position
        self.endPosition = endPosition
        self.kind = kind
        self.text = text
        self.tags = tags
        self.pinned = pinned
        self.resolved = resolved
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    public var timeLabel: String {
        guard let position else { return "Entire Episode" }
        let start = SharedChapterPlaylist.timestamp(position)
        if let endPosition {
            return start + "–" + SharedChapterPlaylist.timestamp(endPosition)
        }
        return start
    }
}

public struct ChapterNotebookDraft: Codable, Equatable, Sendable {
    public var editingID: UUID?
    public var trackID: UUID
    public var episodeTitle: String
    public var wholeEpisode: Bool
    public var startText: String
    public var endText: String
    public var kind: ChapterNotebookKind
    public var text: String
    public var tagsText: String

    public init(
        editingID: UUID? = nil,
        trackID: UUID,
        episodeTitle: String,
        wholeEpisode: Bool = false,
        startText: String = "0:00",
        endText: String = "",
        kind: ChapterNotebookKind = .note,
        text: String = "",
        tagsText: String = ""
    ) {
        self.editingID = editingID
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.wholeEpisode = wholeEpisode
        self.startText = startText
        self.endText = endText
        self.kind = kind
        self.text = text
        self.tagsText = tagsText
    }

    public init(note: ChapterNotebookNote) {
        self.init(
            editingID: note.id,
            trackID: note.trackID,
            episodeTitle: note.episodeTitle,
            wholeEpisode: note.position == nil,
            startText: note.position.map { ChapterNotebook.editableTime($0) } ?? "0:00",
            endText: note.endPosition.map { ChapterNotebook.editableTime($0) } ?? "",
            kind: note.kind,
            text: note.text,
            tagsText: note.tags.joined(separator: ", ")
        )
    }
}

public enum ChapterNotebookSort: String, Codable, CaseIterable, Identifiable, Sendable {
    case timeline
    case newest
    case oldest

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .timeline: return "Episode Timeline"
        case .newest: return "Recently Edited"
        case .oldest: return "Oldest First"
        }
    }
}

public struct ChapterNotebookFilter: Codable, Equatable, Sendable {
    public var query = ""
    public var trackID: UUID?
    public var chapterID: UUID?
    public var kind: ChapterNotebookKind?
    public var tag: String?
    public var pinnedOnly = false
    public var openQuestionsOnly = false
    public var sort: ChapterNotebookSort = .timeline

    public init() {}

    public var isActive: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || trackID != nil || chapterID != nil || kind != nil || tag != nil
            || pinnedOnly || openQuestionsOnly
    }
}

public struct ChapterNotebookState: StudyPersistedState {
    public var notes: [ChapterNotebookNote] = []
    public var draft: ChapterNotebookDraft?
    public var filter = ChapterNotebookFilter()
    public var exportFormat: ChapterNotebookExportFormat = .markdown

    public init() {}

    public func validate() throws {
        guard Set(notes.map { $0.id }).count == notes.count else {
            throw ChapterPlaylistError.invalid("The saved chapter notebook contains duplicate notes")
        }
        for note in notes {
            guard !note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  note.text.count <= ChapterNotebook.maximumTextLength else {
                throw ChapterPlaylistError.invalid("The saved chapter notebook contains an invalid note")
            }
            if let position = note.position {
                guard position.isFinite, position >= 0, position <= 20_000_000 else {
                    throw ChapterPlaylistError.invalid("The saved chapter notebook contains an invalid time")
                }
            }
            if let end = note.endPosition {
                guard let start = note.position, end.isFinite, end > start, end <= 20_000_000 else {
                    throw ChapterPlaylistError.invalid("The saved chapter notebook contains an invalid time range")
                }
            }
        }
    }
}

public enum ChapterNotebookExportFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case markdown
    case plainText

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .markdown: return "Markdown"
        case .plainText: return "Plain Text"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .plainText: return "txt"
        }
    }
}

public enum ChapterNotebook {
    public static let maximumTextLength = 10_000

    public static func editableTime(_ time: TimeInterval) -> String {
        let whole = SharedChapterPlaylist.timestamp(time)
        guard time.isFinite, time >= 0, time <= 20_000_000 else { return whole }
        let fraction = time - floor(time)
        guard fraction >= 0.001 else { return whole }
        let milliseconds = Int((fraction * 1000).rounded())
        if milliseconds >= 1000 {
            return SharedChapterPlaylist.timestamp(floor(time) + 1)
        }
        return whole + String(format: ".%03d", milliseconds)
    }

    public static func parseTags(_ text: String) throws -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for part in text.split(separator: ",") {
            var tag = part.trimmingCharacters(in: .whitespacesAndNewlines)
            while tag.hasPrefix("#") { tag.removeFirst() }
            tag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tag.isEmpty else { continue }
            guard tag.count <= 40 else {
                throw ChapterPlaylistError.invalid("Use tags of 40 characters or fewer")
            }
            if seen.insert(key(tag)).inserted {
                result.append(tag)
            }
        }
        guard result.count <= 12 else {
            throw ChapterPlaylistError.invalid("Use 12 tags or fewer for each note")
        }
        return result
    }

    public static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    public static func filtered(
        _ notes: [ChapterNotebookNote],
        by filter: ChapterNotebookFilter
    ) -> [ChapterNotebookNote] {
        let words = key(filter.query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let matches = notes.filter { note in
            if let trackID = filter.trackID, note.trackID != trackID { return false }
            if let chapterID = filter.chapterID, note.chapterID != chapterID { return false }
            if let kind = filter.kind, note.kind != kind { return false }
            if let tag = filter.tag, !note.tags.contains(where: { key($0) == key(tag) }) { return false }
            if filter.pinnedOnly && !note.pinned { return false }
            if filter.openQuestionsOnly && (note.kind != .question || note.resolved) { return false }
            let haystack = key(
                ([note.text, note.episodeTitle, note.chapterTitle ?? "", note.kind.title, note.timeLabel] + note.tags)
                    .joined(separator: "\n")
            )
            return words.allSatisfy { word in
                if word.hasPrefix("#"), word.count > 1 {
                    let tag = String(word.dropFirst())
                    return note.tags.contains { key($0) == tag }
                }
                return haystack.contains(word)
            }
        }
        return matches.sorted { left, right in
            if left.pinned != right.pinned { return left.pinned }
            switch filter.sort {
            case .timeline:
                if left.trackID != right.trackID {
                    let comparison = left.episodeTitle.localizedCaseInsensitiveCompare(right.episodeTitle)
                    if comparison != .orderedSame { return comparison == .orderedAscending }
                    return left.trackID.uuidString < right.trackID.uuidString
                }
                let a = left.position ?? -1
                let b = right.position ?? -1
                if a != b { return a < b }
            case .newest:
                if left.updatedAt != right.updatedAt { return left.updatedAt > right.updatedAt }
            case .oldest:
                if left.createdAt != right.createdAt { return left.createdAt < right.createdAt }
            }
            if left.createdAt != right.createdAt { return left.createdAt < right.createdAt }
            return left.id.uuidString < right.id.uuidString
        }
    }

    public static func export(_ notes: [ChapterNotebookNote], format: ChapterNotebookExportFormat) throws -> String {
        guard !notes.isEmpty else {
            throw ChapterPlaylistError.invalid("There are no notes to export")
        }
        var lines: [String] = []
        lines.append(format == .markdown ? "# Chapter Notebook" : "Chapter Notebook")
        lines.append("")
        var episodes: [UUID] = []
        for note in notes where !episodes.contains(note.trackID) {
            episodes.append(note.trackID)
        }
        for episode in episodes {
            let group = notes.filter { $0.trackID == episode }
            let title = singleLine(group[0].episodeTitle)
            lines.append(format == .markdown ? "## " + escape(title) : title)
            if format == .plainText {
                lines.append(String(repeating: "=", count: max(1, min(title.count, 80))))
            }
            lines.append("")

            var chapters: [String] = []
            for note in group {
                let chapter = note.chapterTitle.map(singleLine) ?? (note.position == nil ? "Episode Notes" : "No Chapter")
                if !chapters.contains(chapter) { chapters.append(chapter) }
            }
            for chapter in chapters {
                lines.append(format == .markdown ? "### " + escape(chapter) : chapter)
                lines.append("")
                for note in group {
                    let current = note.chapterTitle.map(singleLine) ?? (note.position == nil ? "Episode Notes" : "No Chapter")
                    guard current == chapter else { continue }
                    var metadata = [note.timeLabel, note.kind.title]
                    if note.pinned { metadata.append("Pinned") }
                    if note.kind == .question {
                        metadata.append(note.resolved ? "Resolved" : "Open")
                    }
                    metadata.append(contentsOf: note.tags.map { "#" + $0 })
                    let header = metadata.joined(separator: " | ")
                    let body = note.text.components(separatedBy: "\n")
                    if format == .markdown {
                        lines.append("**" + escape(header) + "**")
                        lines.append("")
                        for line in body {
                            if note.kind == .highlight {
                                lines.append("> " + escape(line))
                            } else {
                                lines.append(escape(line))
                            }
                        }
                    } else {
                        lines.append(header)
                        lines.append(contentsOf: body)
                    }
                    lines.append("")
                }
            }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    private static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
    }

    private static func escape(_ text: String) -> String {
        var result = ""
        for character in text {
            if "\\`*_[]<>#".contains(character) {
                result.append("\\")
            }
            result.append(character)
        }
        return result
    }
}
